import Foundation

/// The three Gmail REST calls Pulso makes (ADR-0010): profile, list of Nequi messages, one message.
struct GmailClient: Sendable {
    private static let base = URL(string: "https://gmail.googleapis.com/gmail/v1/users/me")!
    private static let maxAttempts = 3
    private static let maxRetryDelay: TimeInterval = 20

    private let session: GmailSession

    init(session: GmailSession = .shared) {
        self.session = session
    }

    /// The account's address. Takes the token directly: it runs before the session is stored.
    static func emailAddress(accessToken: String) async throws -> String {
        struct Profile: Decodable { let emailAddress: String }
        let data = try await get(base.appending(path: "profile"), token: { _ in accessToken }, expire: { _ in })
        guard let profile = try? JSONDecoder().decode(Profile.self, from: data) else {
            throw GmailError.invalidResponse
        }
        return profile.emailAddress
    }

    struct MessagePage: Sendable {
        let ids: [String]
        let nextPageToken: String?
    }

    /// Message IDs matching `query`, newest first.
    func list(query: String, pageToken: String?) async throws -> MessagePage {
        struct Response: Decodable {
            struct Message: Decodable { let id: String }
            let messages: [Message]?
            let nextPageToken: String?
        }
        var items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: "500"),
            URLQueryItem(name: "fields", value: "messages/id,nextPageToken"),
        ]
        if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        let data = try await get(Self.base.appending(path: "messages").appending(queryItems: items))
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw GmailError.invalidResponse
        }
        return MessagePage(ids: (response.messages ?? []).map(\.id), nextPageToken: response.nextPageToken)
    }

    enum MessageFormat {
        /// Only the headers Pulso checks; no body.
        case metadata
        case full

        fileprivate var queryItems: [URLQueryItem] {
            switch self {
            case .metadata:
                [URLQueryItem(name: "format", value: "metadata")]
                    + ["From", "To", "Subject", "Authentication-Results"].map {
                        URLQueryItem(name: "metadataHeaders", value: $0)
                    }
            case .full:
                [URLQueryItem(name: "format", value: "full")]
            }
        }
    }

    /// The raw message JSON; read by PulsoCore and never stored. `nil` if it no longer exists.
    func message(id: String, format: MessageFormat) async throws -> Data? {
        let url = Self.base.appending(path: "messages").appending(path: id).appending(queryItems: format.queryItems)
        do {
            return try await get(url)
        } catch GmailError.notFound {
            return nil
        }
    }

    private func get(_ url: URL) async throws -> Data {
        try await Self.get(
            url,
            token: { try await session.accessToken(rejecting: $0) },
            expire: { try await session.expire(rejected: $0) }
        )
    }

    /// GET with one token refresh on 401 and backoff on 429/5xx. The provider receives the token
    /// Google just rejected, if any; `expire` runs when the refreshed token is rejected too.
    private static func get(
        _ url: URL,
        token: @Sendable (String?) async throws -> String,
        expire: @Sendable (String) async throws -> Void
    ) async throws -> Data {
        var rejected: String?
        var attempt = 1
        while true {
            try Task.checkCancellation()
            let accessToken = try await token(rejected)
            var request = URLRequest(url: url)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await GmailHTTP.send(request)

            let failure: GmailError
            switch response.statusCode {
            case 200: return data
            case 401:
                guard rejected == nil else {
                    try await expire(accessToken)
                    throw GmailError.sessionExpired
                }
                rejected = accessToken
                continue
            case 403:
                failure = forbiddenReason(data)
                guard failure == .rateLimited else { throw failure }
            case 404: throw GmailError.notFound
            case 429: failure = .rateLimited
            case 500..<600: failure = .server
            default: throw GmailError.invalidResponse
            }

            guard attempt < maxAttempts else { throw failure }
            try await Task.sleep(for: .seconds(retryDelay(attempt: attempt, response: response)))
            attempt += 1
        }
    }

    /// 1, 2, 4… seconds plus jitter, or the server's `Retry-After`.
    private static func retryDelay(attempt: Int, response: HTTPURLResponse) -> TimeInterval {
        if let header = response.value(forHTTPHeaderField: "Retry-After"), let seconds = TimeInterval(header), seconds > 0 {
            return min(seconds, maxRetryDelay)
        }
        return min(pow(2, Double(attempt - 1)) + Double.random(in: 0...0.5), maxRetryDelay)
    }

    private static func forbiddenReason(_ data: Data) -> GmailError {
        struct Body: Decodable {
            struct Details: Decodable {
                struct Item: Decodable { let reason: String? }
                let errors: [Item]?
            }
            let error: Details
        }
        let reasons = (try? JSONDecoder().decode(Body.self, from: data))?.error.errors?.compactMap(\.reason) ?? []
        if reasons.contains("rateLimitExceeded") || reasons.contains("userRateLimitExceeded") { return .rateLimited }
        if reasons.contains("accessNotConfigured") { return .apiDisabled }
        if reasons.contains("insufficientPermissions") { return .missingScope }
        return .server
    }
}
