import CryptoKit
import Foundation
import PulsoCore
import Security

/// The "iOS" OAuth client created by the user in their own Google Cloud project (docs/GMAIL-SETUP.md).
/// It has no client secret.
struct GoogleClient: Sendable {
    let clientID: String

    private static let suffix = ".apps.googleusercontent.com"

    /// `nil` when the build has no client ID ("No configurado").
    static let current: GoogleClient? = {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String else { return nil }
        return GoogleClient(clientID: id)
    }()

    init?(clientID: String) {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.hasSuffix(Self.suffix), id.count > Self.suffix.count else { return nil }
        self.clientID = id
    }

    /// The reversed client ID; also registered in Info.plist.
    var callbackScheme: String {
        "com.googleusercontent.apps." + clientID.dropLast(Self.suffix.count)
    }

    var redirectURI: String { callbackScheme + ":/oauth2redirect" }
}

/// PKCE (RFC 7636, S256) and `state` for one sign-in attempt.
struct OAuthChallenge: Sendable {
    let state: String
    let verifier: String

    init() throws {
        state = try Self.randomToken()
        verifier = try Self.randomToken()
    }

    var codeChallenge: String {
        Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// 32 random bytes as 43 base64url characters.
    private static func randomToken() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw GmailError.signInFailed
        }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

struct TokenResponse: Decodable, Sendable {
    let accessToken: String
    let expiresIn: Int
    /// Present on the code exchange; usually absent on refresh.
    let refreshToken: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
    }
}

/// OAuth 2.0 for installed apps against Google's public endpoints.
enum GoogleOAuth {
    static let scope = "https://www.googleapis.com/auth/gmail.readonly"
    private static let authorizeEndpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    private static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!
    private static let revokeEndpoint = URL(string: "https://oauth2.googleapis.com/revoke")!

    static func authorizationURL(client: GoogleClient, challenge: OAuthChallenge, loginHint: String?) -> URL {
        var items = [
            URLQueryItem(name: "client_id", value: client.clientID),
            URLQueryItem(name: "redirect_uri", value: client.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "state", value: challenge.state),
            URLQueryItem(name: "code_challenge", value: challenge.codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        if let loginHint { items.append(URLQueryItem(name: "login_hint", value: loginHint)) }
        return authorizeEndpoint.appending(queryItems: items)
    }

    /// The authorization code in the redirect, after checking scheme and `state`.
    static func authorizationCode(from callback: URL, client: GoogleClient, challenge: OAuthChallenge) throws -> String {
        guard callback.scheme?.lowercased() == client.callbackScheme.lowercased(),
              let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems
        else { throw GmailError.signInFailed }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == challenge.state else { throw GmailError.signInFailed }
        if let error = value("error") {
            throw error == "access_denied" ? GmailError.cancelled : GmailError.signInFailed
        }
        guard let code = value("code"), !code.isEmpty else { throw GmailError.signInFailed }
        return code
    }

    static func exchange(code: String, client: GoogleClient, challenge: OAuthChallenge) async throws -> TokenResponse {
        let response = try await token([
            "client_id": client.clientID,
            "code": code,
            "code_verifier": challenge.verifier,
            "grant_type": "authorization_code",
            "redirect_uri": client.redirectURI,
        ])
        guard response.refreshToken != nil else { throw GmailError.signInFailed }
        guard response.scope?.split(separator: " ").contains(Substring(scope)) == true else {
            await revoke(response.refreshToken ?? response.accessToken)
            throw GmailError.missingScope
        }
        return response
    }

    /// Throws `.sessionExpired` when Google no longer accepts the refresh token.
    static func refresh(_ refreshToken: String, client: GoogleClient) async throws -> TokenResponse {
        try await token([
            "client_id": client.clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ])
    }

    /// True when Google confirms the token no longer works.
    @discardableResult
    static func revoke(_ token: String) async -> Bool {
        guard let (data, response) = try? await GmailHTTP.send(formRequest(revokeEndpoint, ["token": token])) else {
            return false
        }
        if response.statusCode == 200 { return true }
        // Already expired or revoked.
        struct Failure: Decodable { let error: String }
        return (try? JSONDecoder().decode(Failure.self, from: data))?.error == "invalid_token"
    }

    private static func token(_ fields: [String: String]) async throws -> TokenResponse {
        let (data, response) = try await GmailHTTP.send(formRequest(tokenEndpoint, fields))
        switch response.statusCode {
        case 200:
            guard let decoded = try? JSONDecoder().decode(TokenResponse.self, from: data) else {
                throw GmailError.invalidResponse
            }
            return decoded
        case 429:
            throw GmailError.rateLimited
        case 400..<500:
            struct Failure: Decodable { let error: String }
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            throw failure?.error == "invalid_grant" ? GmailError.sessionExpired : GmailError.signInFailed
        default:
            throw GmailError.server
        }
    }

    private static func formRequest(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // Unreserved characters only (RFC 3986), so "+", "/" and "=" in tokens are always escaped.
        var allowed = CharacterSet(charactersIn: "a"..."z")
        allowed.insert(charactersIn: "A"..."Z")
        allowed.insert(charactersIn: "0"..."9")
        allowed.insert(charactersIn: "-._~")
        let body = fields.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&")
        request.httpBody = Data(body.utf8)
        return request
    }
}

/// HTTP for Google's endpoints. Ephemeral: no cache, cookies or credentials reach the disk.
enum GmailHTTP {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    /// Throws `.tooLarge` as soon as a response exceeds `GmailAPI.maxResponseBytes`.
    static func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let limit = GmailAPI.maxResponseBytes
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                bytes.task.cancel()
                throw GmailError.invalidResponse
            }
            guard http.expectedContentLength <= Int64(limit) else {
                bytes.task.cancel()
                throw GmailError.tooLarge
            }
            // The announced length can be missing or wrong (compression), so count what arrives.
            var buffer: [UInt8] = []
            buffer.reserveCapacity(max(0, Int(http.expectedContentLength)))
            for try await byte in bytes {
                guard buffer.count < limit else {
                    bytes.task.cancel()
                    throw GmailError.tooLarge
                }
                buffer.append(byte)
            }
            return (Data(buffer), http)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
                throw GmailError.offline
            default: throw GmailError.server
            }
        }
    }
}
