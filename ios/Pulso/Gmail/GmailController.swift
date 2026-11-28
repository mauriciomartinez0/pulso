import BackgroundTasks
import Foundation
import Observation
import PulsoCore
import SwiftData
import UIKit

/// Keeps the app running briefly after it leaves the foreground.
@MainActor
private final class BackgroundAssertion {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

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

    enum SyncOutcome: Sendable {
        case finished(SyncResult)
        /// Nothing ran: throttled, not connected, or cancelled.
        case skipped
        case failed(GmailError)
    }

    /// Tokens removed from this iPhone, and what is left to do with them.
    struct RemovedTokens {
        fileprivate let token: String?
        /// False when the Keychain refused to delete them.
        let isDeleted: Bool
    }

    private(set) var status: Status = .loading
    private(set) var isConnecting = false
    private(set) var isSyncing = false
    private(set) var lastSyncAt: Date?
    /// Verified movement emails that could not be read.
    private(set) var unreadableCount = 0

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
        let stored: GmailCredentials?
        do {
            stored = try await session.current()
        } catch {
            return // The Keychain is not readable (before the first unlock): try again next time.
        }
        guard status == .loading else { return }
        if let credentials = stored {
            let hasState: Bool
            do {
                hasState = try syncState(in: ModelContext(SharedStore.container())) != nil
            } catch {
                return // The store can't be opened now; keep the tokens.
            }
            // Keychain items survive deleting the app; the store does not. Tokens without a sync
            // state belong to a previous installation.
            guard hasState else {
                await disconnect()
                return
            }
            guard GoogleClient.current != nil else {
                status = .notConfigured
                return
            }
            refreshSyncInfo()
            status = credentials.refreshToken == nil ? .expired(email: credentials.email) : .connected(email: credentials.email)
        } else {
            status = GoogleClient.current == nil ? .notConfigured : .disconnected
        }
    }

    private func refreshStatus() async {
        guard let credentials = (try? await session.current()) ?? nil else { return }
        if credentials.refreshToken == nil, isConnected { status = .expired(email: credentials.email) }
    }

    private func syncState(in context: ModelContext) throws -> SyncStateRecord? {
        try SyncStateRecord.gmail(in: context)
    }

    private func refreshSyncInfo() {
        guard let container = try? SharedStore.container(),
              let state = try? syncState(in: ModelContext(container)) else {
            lastSyncAt = nil
            unreadableCount = 0
            return
        }
        lastSyncAt = state.lastSyncAt
        unreadableCount = state.issues.unreadable.count
    }

    // MARK: Connect

    /// Signs in with Google. Throws `GmailError`; `.cancelled` needs no message.
    func connect() async throws {
        guard let client = GoogleClient.current else { throw GmailError.notConfigured }
        guard !isConnecting else { throw GmailError.cancelled }
        isConnecting = true
        defer { isConnecting = false }
        let startEpoch = epoch
        var loginHint: String?
        switch status {
        case .connected(let email), .expired(let email): loginHint = email
        case .loading, .notConfigured, .disconnected: break
        }

        let challenge = try OAuthChallenge()
        let callback = try await webSignIn.authenticate(
            url: GoogleOAuth.authorizationURL(client: client, challenge: challenge, loginHint: loginHint),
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
            // A run of the previous session must not write or use the new account's tokens.
            stopSync()
            try prepareSyncState(account: email)
            try await session.store(tokens, email: email)
            guard startEpoch == epoch else {
                _ = await session.clear()
                throw GmailError.cancelled
            }
            status = .connected(email: email)
        } catch {
            await GoogleOAuth.revoke(tokens.refreshToken ?? tokens.accessToken)
            await refreshStatus()
            // Nothing was connected before: don't keep the address that was about to be.
            if status == .disconnected { deleteSyncState() }
            throw error as? GmailError ?? GmailError.signInFailed
        }
    }

    private func prepareSyncState(account: String) throws {
        do {
            let context = ModelContext(try SharedStore.container())
            let state = try syncState(in: context) ?? SyncStateRecord.insertGmail(in: context)
            state.prepare(account: account, parserVersion: NequiEmailParser.version)
            try context.save()
        } catch {
            throw GmailError.storage
        }
        refreshSyncInfo()
    }

    private func deleteSyncState() {
        guard let container = try? SharedStore.container() else { return }
        let context = ModelContext(container)
        guard let state = try? syncState(in: context) else { return }
        context.delete(state)
        try? context.save()
    }

    // MARK: Disconnect

    private func stopSync() {
        currentSync?.importer.invalidate()
        currentSync?.task.cancel()
        currentSync = nil
        isSyncing = false
        lastAttempt = nil
    }

    /// Stops everything that could still write to the store or the Keychain. Immediate.
    func invalidate() {
        epoch += 1
        stopSync()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundTaskID)
    }

    /// Deletes the tokens from this iPhone. Call `revoke` with the result.
    func removeTokens() async -> RemovedTokens {
        invalidate()
        let (token, isDeleted) = await session.clear()
        lastSyncAt = nil
        unreadableCount = 0
        status = GoogleClient.current == nil ? .notConfigured : .disconnected
        return RemovedTokens(token: token, isDeleted: isDeleted)
    }

    /// Asks Google to revoke, with time to finish if the app goes to the background. False when
    /// Google did not confirm.
    func revoke(_ removed: RemovedTokens) async -> Bool {
        guard let token = removed.token else { return true }
        let assertion = BackgroundAssertion(name: "gmail-revoke")
        defer { assertion.end() }
        return await GoogleOAuth.revoke(token)
    }

    /// Returns what the user should know, or `nil` when everything went well.
    @discardableResult
    func disconnect() async -> GmailError? {
        let removed = await removeTokens()
        deleteSyncState()
        let isRevoked = await revoke(removed)
        if !removed.isDeleted { return .tokenNotDeleted }
        return isRevoked ? nil : .notRevoked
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
        if case .expired = status { return .failed(.sessionExpired) }
        guard isConnected else { return .skipped }
        if let running = currentSync {
            let outcome = await running.task.value
            // The joined run was a background one that iOS cut short: run again here.
            guard case .skipped = outcome, running.task.isCancelled, isConnected, !Task.isCancelled else { return outcome }
            if let restarted = currentSync { return await restarted.task.value }
        }
        return await startSync()?.value ?? .failed(.storage)
    }

    /// `nil` if the store can't be opened.
    private func startSync() -> Task<SyncOutcome, Never>? {
        guard let container = try? SharedStore.container() else { return nil }
        lastAttempt = .now
        isSyncing = true
        let importer = EmailImporter(container: container)
        let task = Task { await self.perform(importer) }
        currentSync = (importer, task)
        return task
    }

    private func perform(_ importer: EmailImporter) async -> SyncOutcome {
        let outcome = await run(importer)
        // A run stopped by disconnect or erase must not touch the new state.
        guard currentSync?.importer === importer else { return .skipped }
        if case .skipped = outcome { lastAttempt = nil }
        refreshSyncInfo()
        await refreshStatus()
        if currentSync?.importer === importer {
            currentSync = nil
            isSyncing = false
        }
        return outcome
    }

    private func run(_ importer: EmailImporter) async -> SyncOutcome {
        do {
            guard let account = try await session.current()?.email else { return .skipped }
            return .finished(try await GmailSync().run(account: account, into: importer))
        } catch is CancellationError {
            return .skipped
        } catch {
            return Task.isCancelled ? .skipped : .failed(error as? GmailError ?? .storage)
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
        // A run started by the foreground is not this task's to cancel.
        guard isConnected, currentSync == nil, let task = startSync() else { return }
        await withTaskCancellationHandler {
            _ = await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
