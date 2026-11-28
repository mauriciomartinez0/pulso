import Foundation
import Security

/// What the Keychain holds for the Gmail connection.
struct GmailCredentials: Codable, Sendable {
    var email: String
    var accessToken: String
    var expiresAt: Date
    /// `nil` once Google rejected it; `email` is kept so the app can ask to reconnect.
    var refreshToken: String?
}

/// One generic-password item, readable after the first unlock, never synced nor backed up elsewhere.
enum GmailKeychain {
    private static var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.mauromm.pulso.gmail",
            kSecAttrAccount: "credentials",
            kSecAttrSynchronizable: false,
        ]
    }

    static func read() throws -> GmailCredentials? {
        var search = query
        search[kSecReturnData] = true
        search[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(search as CFDictionary, &result) {
        case errSecSuccess:
            guard let data = result as? Data else { throw GmailError.keychain }
            guard let credentials = try? JSONDecoder().decode(GmailCredentials.self, from: data) else {
                // An unreadable item is useless and must not stay behind.
                try delete()
                return nil
            }
            return credentials
        case errSecItemNotFound:
            return nil
        default:
            throw GmailError.keychain
        }
    }

    static func write(_ credentials: GmailCredentials) throws {
        guard let data = try? JSONEncoder().encode(credentials) else { throw GmailError.keychain }
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw GmailError.keychain }
    }

    static func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw GmailError.keychain }
    }
}

/// Owns the tokens. The only code that reads or writes them.
actor GmailSession {
    static let shared = GmailSession()

    private var credentials: GmailCredentials?
    private var isLoaded = false
    /// Bumped by `store` and `clear` so a refresh that was in flight cannot bring old tokens back.
    private var generation = 0
    private var refreshTask: (generation: Int, task: Task<String, any Error>)?

    func current() throws -> GmailCredentials? {
        if !isLoaded {
            credentials = try GmailKeychain.read()
            isLoaded = true
        }
        return credentials
    }

    func store(_ response: TokenResponse, email: String) throws {
        let new = GmailCredentials(
            email: email,
            accessToken: response.accessToken,
            expiresAt: Self.expiry(response),
            refreshToken: response.refreshToken
        )
        try GmailKeychain.write(new)
        generation += 1
        refreshTask = nil
        credentials = new
        isLoaded = true
    }

    /// Forgets the tokens and deletes them from the Keychain. Returns the one to revoke at Google, if
    /// any, and whether the Keychain deleted its copy.
    func clear() -> (token: String?, isDeleted: Bool) {
        generation += 1
        refreshTask?.task.cancel()
        refreshTask = nil
        let stored = (try? current()) ?? nil
        let isDeleted = (try? GmailKeychain.delete()) != nil
        credentials = nil
        isLoaded = true
        guard let token = stored?.refreshToken ?? stored?.accessToken, !token.isEmpty else {
            return (nil, isDeleted)
        }
        return (token, isDeleted)
    }

    /// Google keeps rejecting this token even after refreshing it: the user must sign in again.
    func expire(rejected accessToken: String) throws {
        guard var expired = try current(), expired.accessToken == accessToken else { return }
        generation += 1
        refreshTask = nil
        expired.accessToken = ""
        expired.refreshToken = nil
        credentials = expired
        try GmailKeychain.write(expired)
    }

    /// A valid access token, refreshed when it is about to expire or is `rejected` (401).
    func accessToken(rejecting rejected: String? = nil) async throws -> String {
        guard let credentials = try current(), let refreshToken = credentials.refreshToken else {
            throw GmailError.sessionExpired
        }
        if credentials.accessToken != rejected, credentials.expiresAt.timeIntervalSinceNow > 60 {
            return credentials.accessToken
        }
        if let running = refreshTask, running.generation == generation {
            return try await running.task.value
        }
        guard let client = GoogleClient.current else { throw GmailError.notConfigured }
        let startGeneration = generation
        let task = Task { try await self.refresh(refreshToken, client: client, generation: startGeneration) }
        refreshTask = (startGeneration, task)
        return try await task.value
    }

    private func refresh(_ refreshToken: String, client: GoogleClient, generation started: Int) async throws -> String {
        let result: Result<TokenResponse, any Error>
        do {
            result = .success(try await GoogleOAuth.refresh(refreshToken, client: client))
        } catch {
            result = .failure(error)
        }
        // Disconnected or reconnected meanwhile.
        guard started == generation, var updated = credentials else { throw CancellationError() }
        refreshTask = nil
        switch result {
        case .success(let response):
            updated.accessToken = response.accessToken
            updated.expiresAt = Self.expiry(response)
            if let rotated = response.refreshToken { updated.refreshToken = rotated }
            credentials = updated
            try GmailKeychain.write(updated)
            return updated.accessToken
        case .failure(let error):
            if error as? GmailError == .sessionExpired {
                updated.accessToken = ""
                updated.refreshToken = nil
                credentials = updated
                try GmailKeychain.write(updated)
            }
            throw error
        }
    }

    private static func expiry(_ response: TokenResponse) -> Date {
        Date.now.addingTimeInterval(TimeInterval(max(0, response.expiresIn)))
    }
}
