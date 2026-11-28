import BackgroundTasks
import Foundation
import Observation
import PulsoCore
import SwiftData

/// UI-facing state of the Gmail connection; coordinates sign-in, sync and disconnect.
@MainActor
@Observable
final class GmailController {
    static let shared = GmailController()
    nonisolated static let backgroundTaskID = "com.mauromm.pulso.gmail-refresh"

    enum Status: Equatable {
        case loading
        /// The build has no Google client ID.
        case notConfigured
        case disconnected
        case connected(email: String)
        /// Google no longer accepts the session (7 days in "Testing"): sign in again.
        case expired(email: String)
    }

    enum SyncOutcome {
        case imported(Int)
        /// Nothing ran: throttled, not connected, or cancelled.
        case skipped
        case failed(GmailError)
    }

    private(set) var status: Status = .loading
    private(set) var isConnecting = false
    private(set) var isSyncing = false
    private(set) var lastSyncAt: Date?

    private static let automaticSyncInterval: TimeInterval = 10 * 60
    private static let backgroundInterval: TimeInterval = 60 * 60

    @ObservationIgnored private let session = GmailSession.shared
    @ObservationIgnored private let webSignIn = WebSignIn()
    @ObservationIgnored private var currentSync: (importer: EmailImporter, task: Task<SyncOutcome, Never>)?
    /// Bumped on disconnect so a sign-in that was in progress is dropped.
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var lastAttempt: Date?

    private init() {}

    var isConnected: Bool {
        if case .connected = status { true } else { false }
    }

    // MARK: State

    func load() async {
        guard status == .loading else { return }
        guard GoogleClient.current != nil else {
            status = .notConfigured
            return
        }
        let stored: GmailCredentials?
        do {
            stored = try await session.current()
        } catch {
            return // The Keychain is not readable (before the first unlock): try again next time.
        }
        guard status == .loading else { return }
        guard let credentials = stored else {
            status = .disconnected
            return
        }
        // Keychain items survive deleting the app; the store does not. Tokens without a sync state
        // belong to a previous installation.
        guard let state = try? SyncStateRecord.gmail(in: SharedStore.container.mainContext) else {
            try? await disconnect()
            return
        }
        lastSyncAt = state.lastSyncAt
        status = credentials.refreshToken == nil ? .expired(email: credentials.email) : .connected(email: credentials.email)
    }

    private func refreshStatus() async {
        guard let credentials = (try? await session.current()) ?? nil else { return }
        if credentials.refreshToken == nil, isConnected { status = .expired(email: credentials.email) }
    }

    // MARK: Connect

    /// Signs in with Google. Throws `GmailError`; `.cancelled` needs no message.
    func connect() async throws {
        guard let client = GoogleClient.current else { throw GmailError.notConfigured }
        guard !isConnecting else { throw GmailError.cancelled }
        isConnecting = true
        defer { isConnecting = false }
        let startEpoch = epoch
        var previousEmail: String?
        switch status {
        case .connected(let email), .expired(let email): previousEmail = email
        case .loading, .notConfigured, .disconnected: break
        }

        let challenge = try OAuthChallenge()
        let callback = try await webSignIn.authenticate(
            url: GoogleOAuth.authorizationURL(client: client, challenge: challenge, loginHint: previousEmail),
            callbackScheme: client.callbackScheme
        )
        let code = try GoogleOAuth.authorizationCode(from: callback, client: client, challenge: challenge)
        let tokens: TokenResponse
        do {
            tokens = try await GoogleOAuth.exchange(code: code, client: client, challenge: challenge)
        } catch GmailError.sessionExpired {
            throw GmailError.signInFailed // the authorization code was rejected
        }
        do {
            let email = try await GmailClient.emailAddress(accessToken: tokens.accessToken)
            guard startEpoch == epoch else { throw GmailError.cancelled }
            try prepareSyncState(resetCursor: previousEmail != nil && previousEmail != email)
            try await session.store(tokens, email: email)
            guard startEpoch == epoch else {
                _ = try await session.clear()
                throw GmailError.cancelled
            }
            status = .connected(email: email)
        } catch {
            await GoogleOAuth.revoke(tokens.refreshToken ?? tokens.accessToken)
            throw error as? GmailError ?? GmailError.signInFailed
        }
    }

    private func prepareSyncState(resetCursor: Bool) throws {
        let context = SharedStore.container.mainContext
        do {
            let state = try SyncStateRecord.gmail(in: context) ?? SyncStateRecord.insertGmail(in: context)
            if resetCursor {
                state.cursor = nil
                state.lastSyncAt = nil
            }
            try context.save()
            lastSyncAt = state.lastSyncAt
        } catch {
            context.rollback()
            throw GmailError.storage
        }
    }

    // MARK: Disconnect

    /// Stops any sync, deletes the tokens from this iPhone and asks Google to revoke them (best
    /// effort; works offline for everything local).
    func disconnect() async throws {
        epoch += 1
        currentSync?.importer.invalidate()
        currentSync?.task.cancel()
        currentSync = nil
        isSyncing = false
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundTaskID)
        let token: String?
        do {
            token = try await session.clear()
        } catch {
            throw GmailError.keychain
        }
        let context = SharedStore.container.mainContext
        if let state = try? SyncStateRecord.gmail(in: context) {
            context.delete(state)
            try? context.save()
        }
        lastSyncAt = nil
        lastAttempt = nil
        status = GoogleClient.current == nil ? .notConfigured : .disconnected
        if let token {
            Task { await GoogleOAuth.revoke(token) }
        }
    }

    // MARK: Sync

    /// On launch and when the app comes to the foreground; at most every 10 minutes.
    func syncAutomatically() async -> SyncOutcome {
        await load()
        guard isConnected else { return .skipped }
        let latest = [lastAttempt, lastSyncAt].compactMap { $0 }.max()
        // A last attempt in the future means the clock changed; don't let it block syncing.
        if let latest, (0..<Self.automaticSyncInterval).contains(Date.now.timeIntervalSince(latest)) { return .skipped }
        return await sync()
    }

    /// Runs a sync, or joins the one in progress.
    func sync() async -> SyncOutcome {
        await load()
        switch status {
        case .connected: break
        case .expired: return .failed(.sessionExpired)
        case .loading, .notConfigured, .disconnected: return .skipped
        }
        if let currentSync { return await currentSync.task.value }
        lastAttempt = .now
        isSyncing = true
        let importer = EmailImporter(container: SharedStore.container)
        let task = Task { await self.perform(importer) }
        currentSync = (importer, task)
        return await task.value
    }

    private func perform(_ importer: EmailImporter) async -> SyncOutcome {
        defer {
            if currentSync?.importer === importer {
                currentSync = nil
                isSyncing = false
            }
        }
        do {
            let count = try await GmailSync().run(into: importer)
            if let state = try? SyncStateRecord.gmail(in: SharedStore.container.mainContext) {
                lastSyncAt = state.lastSyncAt
            }
            return .imported(count)
        } catch is CancellationError {
            return .skipped
        } catch {
            await refreshStatus()
            return .failed(error as? GmailError ?? .storage)
        }
    }

    // MARK: Background refresh

    /// Asks iOS for an opportunistic refresh no sooner than in 1 hour.
    func scheduleBackgroundRefresh() {
        guard isConnected else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundTaskID)
        request.earliestBeginDate = Date.now.addingTimeInterval(Self.backgroundInterval)
        try? BGTaskScheduler.shared.submit(request)
    }

    func backgroundRefresh() async {
        await load()
        scheduleBackgroundRefresh()
        await withTaskCancellationHandler {
            _ = await sync()
        } onCancel: {
            Task { @MainActor in self.currentSync?.task.cancel() }
        }
    }
}
