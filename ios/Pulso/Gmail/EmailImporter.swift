import Foundation
import PulsoCore
import SwiftData

/// Where a sync run starts and what it skips.
struct SyncPlan: Sendable {
    let after: Date
    /// Already stored (also if deleted by the user) or already known to be unreadable.
    let knownExternalIDs: Set<String>
    /// Gmail IDs whose download failed in earlier runs.
    let retryIDs: [String]
    /// The resume point the run started with.
    let resumePoint: Date?
}

/// Writes one sync run's movements to the store it was created for, in its own context.
/// `invalidate()` (disconnect, "Borrar todos los datos", another account) makes every later call
/// throw, so a late response can't write anything.
@MainActor
final class EmailImporter {
    static let firstSyncInterval: TimeInterval = 60 * 24 * 60 * 60
    static let overlap: TimeInterval = 2 * 24 * 60 * 60
    private static let minimumConfidence = 0.8
    private static let maxRetriesPerRun = 50
    private static let maxFailing = 600
    private static let maxUnreadable = 500
    private static let maxAttempts = 3
    private static let giveUpInterval: TimeInterval = 24 * 60 * 60

    private let context: ModelContext
    private var isValid = true

    init(container: ModelContainer) {
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    func invalidate() { isValid = false }

    private func check() throws {
        guard isValid else { throw CancellationError() }
    }

    // MARK: Run

    func begin(account: String, now: Date) throws -> SyncPlan {
        try check()
        // Deleted while the run was being prepared: not connected any more.
        guard let state = try SyncStateRecord.gmail(in: context) else { throw CancellationError() }
        state.prepare(account: account, parserVersion: NequiEmailParser.version)
        try save()

        let after: Date
        if let resume = state.resumePoint {
            // Draining a backlog: no overlap, or a busy window could repeat forever.
            after = resume > now ? now.addingTimeInterval(-Self.overlap) : resume.addingTimeInterval(-1)
        } else if let cursor = state.cursor {
            after = min(cursor, now).addingTimeInterval(-Self.overlap)
        } else {
            after = now.addingTimeInterval(-Self.firstSyncInterval)
        }
        let issues = state.issues
        let stored = try storedExternalIDs()
        let retries = issues.failing.keys.filter { !stored.contains(GmailSync.externalIDPrefix + $0) }.sorted()
        return SyncPlan(
            after: after,
            knownExternalIDs: stored.union(issues.unreadable),
            retryIDs: Array(retries.prefix(Self.maxRetriesPerRun)),
            resumePoint: state.resumePoint
        )
    }

    /// Stores a batch, its problems and the resume point in one save.
    func record(_ batch: SyncBatch, advancesResumePoint: Bool, now: Date) throws -> SyncResult {
        try check()
        guard let state = try SyncStateRecord.gmail(in: context) else { throw CancellationError() }
        var result = SyncResult()
        do {
            var issues = state.issues
            var unreadable = batch.unreadable
            let inserted = try insert(batch.candidates, now: now)
            result.imported = inserted.added
            unreadable += inserted.invalid

            for id in batch.processed { issues.failing[id] = nil }
            for id in batch.failed {
                var failure = issues.failing[id] ?? SyncIssues.Failure(attempts: 0, since: now)
                failure.attempts += 1
                let isOld = now.timeIntervalSince(failure.since) >= Self.giveUpInterval
                if failure.attempts >= Self.maxAttempts && isOld {
                    issues.failing[id] = nil
                    unreadable.append(GmailSync.externalIDPrefix + id)
                } else if issues.failing[id] != nil || issues.failing.count < Self.maxFailing {
                    issues.failing[id] = failure
                }
            }
            for externalID in unreadable where !issues.unreadable.contains(externalID) {
                issues.unreadable.append(externalID)
                result.unreadable += 1
            }
            issues.unreadable = Array(issues.unreadable.suffix(Self.maxUnreadable))
            state.issues = issues
            if advancesResumePoint, let newest = batch.newest {
                state.resumePoint = max(state.resumePoint ?? newest, newest)
            }
        } catch {
            context.rollback()
            throw error
        }
        try save()
        return result
    }

    func finish(isComplete: Bool, plan: SyncPlan, now: Date) throws {
        try check()
        guard let state = try SyncStateRecord.gmail(in: context) else { throw CancellationError() }
        if isComplete {
            // Google's dates only, never the device clock, and never backwards.
            if let resume = state.resumePoint { state.cursor = max(state.cursor ?? resume, resume) }
            state.resumePoint = nil
        } else if state.resumePoint == plan.resumePoint {
            // A full run without progress: step past it rather than repeating it forever.
            state.resumePoint = (plan.resumePoint ?? plan.after).addingTimeInterval(2)
        }
        state.lastSyncAt = now
        try save()
    }

    private func save() throws {
        guard context.hasChanges else { return }
        guard StoreActions.save(context, app: nil) else { throw GmailError.storage }
    }

    /// Includes soft-deleted movements: an email the user deleted must not come back.
    private func storedExternalIDs() throws -> Set<String> {
        let records = try context.fetch(FetchDescriptor<TransactionRecord>(
            predicate: #Predicate { $0.externalID != nil }
        ))
        return Set(records.compactMap(\.externalID))
    }

    // MARK: Movements

    /// Adds the movements that are new. `invalid` are the external IDs that can't be stored.
    private func insert(_ candidates: [ImportCandidate], now: Date) throws -> (added: Int, invalid: [String]) {
        guard !candidates.isEmpty else { return (0, []) }
        var known = try storedExternalIDs()
        let learned = try learnedCategories()
        let categoryIDs = Set(try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.id))

        var added = 0
        var invalid: [String] = []
        for candidate in candidates where known.insert(candidate.movement.externalID).inserted {
            guard var transaction = makeTransaction(candidate, learned: learned, categoryIDs: categoryIDs, now: now) else {
                invalid.append(candidate.movement.externalID)
                continue
            }
            let duplicates = try likelyDuplicates(of: transaction)
            if candidate.isAddressedToAccount, let existing = duplicates.first(where: { $0.externalID == nil }) {
                // Already registered (by hand, or from a bank message): remember the email and keep
                // the user's version.
                existing.externalID = transaction.externalID
                // Notifications carry no name; the email does.
                if existing.sourceRaw == TransactionSource.message.rawValue, existing.merchant == nil {
                    existing.merchant = transaction.merchant
                }
                existing.updatedAt = now
                continue
            }
            // Another email describes a very similar movement. It may be a real second payment, so
            // it is kept for the user to decide.
            if !duplicates.isEmpty { transaction.status = .needsReview }
            context.insert(TransactionRecord(transaction))
            added += 1
        }
        return (added, invalid)
    }

    private func makeTransaction(
        _ candidate: ImportCandidate,
        learned: [LearnedKey: CategoryID],
        categoryIDs: Set<String>,
        now: Date
    ) -> CoreTransaction? {
        let movement = candidate.movement
        var status: TransactionStatus = .confirmed
        if movement.confidence < Self.minimumConfidence || !candidate.isAddressedToAccount {
            status = .needsReview
        }
        var date = movement.occurredAt
        if date.timeIntervalSince(now) > ManualEntryDraft.maxFutureInterval {
            date = min(candidate.receivedAt, now)
            status = .needsReview
        }

        let name = movement.merchant ?? movement.counterparty
        // What the user chose for this merchant wins over the parser's generic suggestion.
        let key = LearnedKey(merchant: name, kind: movement.kind)
        let options = [key.flatMap { learned[$0] }, movement.suggestedCategoryID].compactMap { $0 }
        let categoryID: CategoryID
        if let known = options.first(where: { categoryIDs.contains($0.rawValue) }) {
            categoryID = known
        } else {
            categoryID = DefaultCategories.otherID
            status = .needsReview
        }

        let draft = ManualEntryDraft(
            amount: movement.amount,
            kind: movement.kind,
            date: date,
            merchant: name.map { String($0.prefix(ManualEntryDraft.maxMerchantLength)) },
            categoryID: categoryID
        )
        guard var transaction = draft.makeTransaction(now: now) else { return nil }
        transaction.source = .email
        transaction.status = status
        transaction.externalID = movement.externalID
        return transaction
    }

    private func likelyDuplicates(of transaction: CoreTransaction) throws -> [TransactionRecord] {
        let range = Dedupe.searchRange(around: transaction.date)
        let (from, to) = (range.lowerBound, range.upperBound)
        let amount = transaction.amount.minorUnits
        let nearby = try context.fetch(FetchDescriptor<TransactionRecord>(
            predicate: #Predicate {
                $0.deletedAt == nil && $0.amountMinor == amount && $0.date >= from && $0.date <= to
            }
        ))
        let fingerprint = DedupeFingerprint(transaction)
        return nearby.filter { Dedupe.isLikelyDuplicate(fingerprint, of: DedupeFingerprint($0.value)) }
    }

    // MARK: Learned categories

    private struct LearnedKey: Hashable {
        let merchant: String
        let kind: TransactionKind

        init?(merchant: String?, kind: TransactionKind) {
            guard let normalized = merchant.flatMap(Dedupe.normalizeMerchant) else { return nil }
            self.merchant = normalized
            self.kind = kind
        }
    }

    /// The category of the latest edited confirmed movement of each merchant.
    private func learnedCategories() throws -> [LearnedKey: CategoryID] {
        let confirmed = TransactionStatus.confirmed.rawValue
        let records = try context.fetch(FetchDescriptor<TransactionRecord>(
            predicate: #Predicate { $0.deletedAt == nil && $0.merchant != nil && $0.statusRaw == confirmed },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        ))
        var learned: [LearnedKey: CategoryID] = [:]
        for t in records.lazy.map(\.value) where t.categoryID != DefaultCategories.otherID {
            guard let key = LearnedKey(merchant: t.merchant, kind: t.kind), learned[key] == nil else { continue }
            learned[key] = t.categoryID
        }
        return learned
    }
}
