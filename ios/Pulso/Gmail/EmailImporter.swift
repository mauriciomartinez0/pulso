import Foundation
import PulsoCore
import SwiftData

/// Writes one sync run's movements to the store it was created for. `invalidate()` (disconnect,
/// "Borrar todos los datos") makes every later call throw, so a late response can't write anything.
@MainActor
final class EmailImporter {
    private let context: ModelContext
    private var isValid = true

    private static let minimumConfidence = 0.8

    init(container: ModelContainer) {
        context = container.mainContext
    }

    func invalidate() { isValid = false }

    private func check() throws {
        guard isValid else { throw CancellationError() }
    }

    func cursor() throws -> Date? {
        try check()
        return try SyncStateRecord.gmail(in: context)?.cursor
    }

    /// Includes soft-deleted movements: an email the user deleted must not come back.
    func knownExternalIDs() throws -> Set<String> {
        try check()
        let records = try context.fetch(FetchDescriptor<TransactionRecord>(
            predicate: #Predicate { $0.externalID != nil }
        ))
        return Set(records.compactMap(\.externalID))
    }

    /// Stores the movements that are new and returns how many rows were added.
    func insert(_ candidates: [ImportCandidate], now: Date) throws -> Int {
        try check()
        guard !candidates.isEmpty else { return 0 }
        var known = try knownExternalIDs()
        let learned = try learnedCategories()
        let categoryIDs = Set(try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.id))

        var added = 0
        for candidate in candidates where known.insert(candidate.movement.externalID).inserted {
            guard var transaction = makeTransaction(candidate, learned: learned, categoryIDs: categoryIDs, now: now) else { continue }
            let duplicates = try likelyDuplicates(of: transaction)
            if let existing = duplicates.first(where: { $0.externalID == nil }) {
                // Already registered (by hand, or from a bank message): remember the email and keep
                // the user's version.
                existing.externalID = transaction.externalID
                existing.updatedAt = now
                continue
            }
            // Another email describes a very similar movement. It may be a real second payment, so
            // it is kept for the user to decide.
            if !duplicates.isEmpty { transaction.status = .needsReview }
            context.insert(TransactionRecord(transaction))
            added += 1
        }
        guard !context.hasChanges || StoreActions.save(context, app: nil) else { throw GmailError.storage }
        return added
    }

    func finish(cursor: Date?, at now: Date) throws {
        try check()
        let state = try SyncStateRecord.gmail(in: context) ?? SyncStateRecord.insertGmail(in: context)
        state.cursor = cursor
        state.lastSyncAt = now
        do {
            try context.save()
        } catch {
            context.rollback()
            throw GmailError.storage
        }
    }

    private func makeTransaction(
        _ candidate: ImportCandidate,
        learned: [LearnedKey: CategoryID],
        categoryIDs: Set<String>,
        now: Date
    ) -> CoreTransaction? {
        let movement = candidate.movement
        var status: TransactionStatus = movement.confidence >= Self.minimumConfidence ? .confirmed : .needsReview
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
