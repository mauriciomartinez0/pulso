import AuthenticationServices
import UIKit

/// Resumes a continuation exactly once: a session that fails to start may or may not also call its
/// completion handler.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, any Error>?

    init(_ continuation: CheckedContinuation<URL, any Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<URL, any Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

/// Shows Google's sign-in page in the system web authentication sheet.
@MainActor
final class WebSignIn: NSObject, @preconcurrency ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    /// Returns the redirect URL. Throws `.cancelled` if the user closes the sheet.
    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
            // The system may call this on any queue, so it must not inherit the main actor.
            let once = ResumeOnce(continuation)
            let completion: @Sendable (URL?, (any Error)?) -> Void = { callback, error in
                if let callback {
                    once.resume(.success(callback))
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    once.resume(.failure(GmailError.cancelled))
                } else {
                    once.resume(.failure(GmailError.signInFailed))
                }
            }
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme, completionHandler: completion)
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() { once.resume(.failure(GmailError.signInFailed)) }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow ?? ASPresentationAnchor()
    }
}
