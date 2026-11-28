import Foundation
import PulsoCore
import SwiftData

/// PulsoCore's transaction. SwiftUI also has a `Transaction` type, so app code uses this alias.
typealias CoreTransaction = PulsoCore.Transaction

// SwiftData mirrors of PulsoCore's value types. Enums and money are stored as plain raw values
// (Int64 minor units + ISO code) so the schema never depends on Swift enum encoding.
// Records are mapped to PulsoCore values with `value`, and all logic runs on those values.

@Model
final class TransactionRecord {
    @Attribute(.unique) var id: UUID
    var amountMinor: Int64
    var currencyCode: String
    var kindRaw: String
    /// When the purchase/income happened.
    var date: Date
    var merchant: String?
    var note: String?
    var categoryID: String
    var sourceRaw: String
    var statusRaw: String
    var cardLast4: String?
    var rawTextEncrypted: Data?
    /// ID of the email (or statement row) it came from; never imported twice.
    var externalID: String?
    var createdAt: Date
    var updatedAt: Date
    /// Soft delete (undo toast, future sync tombstones). Deleted records are hidden from every query.
    var deletedAt: Date?

    init(_ t: CoreTransaction) {
        id = t.id
        amountMinor = t.amount.minorUnits
        currencyCode = t.amount.currency.rawValue
        kindRaw = t.kind.rawValue
        date = t.date
        merchant = t.merchant
        note = t.note
        categoryID = t.categoryID.rawValue
        sourceRaw = t.source.rawValue
        statusRaw = t.status.rawValue
        cardLast4 = t.cardLast4
        rawTextEncrypted = t.rawTextEncrypted
        externalID = t.externalID
        createdAt = t.createdAt
        updatedAt = t.updatedAt
        deletedAt = nil
    }

    var value: CoreTransaction {
        CoreTransaction(
            id: id,
            amount: Money(minorUnits: amountMinor, currency: Currency(rawValue: currencyCode) ?? .cop),
            kind: TransactionKind(rawValue: kindRaw) ?? .expense,
            date: date,
            merchant: merchant,
            note: note,
            categoryID: CategoryID(rawValue: categoryID),
            source: TransactionSource(rawValue: sourceRaw) ?? .manual,
            status: TransactionStatus(rawValue: statusRaw) ?? .confirmed,
            cardLast4: cardLast4,
            rawTextEncrypted: rawTextEncrypted,
            externalID: externalID,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    /// Copies the editable fields of `t` (not `id`, `createdAt` or `deletedAt`).
    func apply(_ t: CoreTransaction, now: Date) {
        amountMinor = t.amount.minorUnits
        currencyCode = t.amount.currency.rawValue
        kindRaw = t.kind.rawValue
        date = t.date
        merchant = t.merchant
        note = t.note
        categoryID = t.categoryID.rawValue
        sourceRaw = t.source.rawValue
        statusRaw = t.status.rawValue
        cardLast4 = t.cardLast4
        updatedAt = now
    }
}

@Model
final class CategoryRecord {
    /// `default.*` for seeded categories, a lowercase UUID for custom ones.
    @Attribute(.unique) var id: String
    var name: String
    var symbolName: String
    var colorHex: String
    var isDefault: Bool
    var isHidden: Bool
    var sortOrder: Int
    var updatedAt: Date

    init(_ c: SpendingCategory, now: Date = .now) {
        id = c.id.rawValue
        name = c.name
        symbolName = c.symbolName
        colorHex = c.colorHex
        isDefault = c.isDefault
        isHidden = c.isHidden
        sortOrder = c.sortOrder
        updatedAt = now
    }

    var value: SpendingCategory {
        SpendingCategory(
            id: CategoryID(rawValue: id),
            name: name,
            symbolName: symbolName,
            colorHex: colorHex,
            isDefault: isDefault,
            isHidden: isHidden,
            sortOrder: sortOrder
        )
    }
}

@Model
final class BudgetRecord {
    @Attribute(.unique) var id: UUID
    var categoryID: String
    var limitMinor: Int64
    var currencyCode: String
    var startYear: Int
    var startMonth: Int
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?

    init(_ b: Budget, now: Date = .now) {
        id = b.id
        categoryID = b.categoryID.rawValue
        limitMinor = b.monthlyLimit.minorUnits
        currencyCode = b.monthlyLimit.currency.rawValue
        startYear = b.startMonth.year
        startMonth = b.startMonth.month
        createdAt = now
        updatedAt = now
        deletedAt = nil
    }

    /// `nil` only if the stored month is corrupt.
    var value: Budget? {
        guard let month = Month(year: startYear, month: startMonth) else { return nil }
        return Budget(
            id: id,
            categoryID: CategoryID(rawValue: categoryID),
            monthlyLimit: Money(minorUnits: limitMinor, currency: Currency(rawValue: currencyCode) ?? .cop),
            startMonth: month
        )
    }
}

/// A bank message received through the Shortcuts automation, waiting for the Phase 2 parser.
/// The message text is deliberately NOT stored (the raw-text setting is off and not yet available).
@Model
final class PendingMessage {
    @Attribute(.unique) var id: UUID
    var receivedAt: Date
    /// Sender as given by the automation (e.g. a bank short code); optional.
    var sender: String?

    init(id: UUID = UUID(), receivedAt: Date, sender: String?) {
        self.id = id
        self.receivedAt = receivedAt
        self.sender = sender
    }
}

/// Progress of an import source. It exists only while that source is connected.
@Model
final class SyncStateRecord {
    @Attribute(.unique) var id: String
    /// Emails received before this instant were already read.
    var cursor: Date?
    var lastSyncAt: Date?

    init(id: String) {
        self.id = id
    }

    private static let gmailID = "gmail"

    static func gmail(in context: ModelContext) throws -> SyncStateRecord? {
        let id = gmailID
        return try context.fetch(FetchDescriptor<SyncStateRecord>(predicate: #Predicate { $0.id == id })).first
    }

    static func insertGmail(in context: ModelContext) -> SyncStateRecord {
        let record = SyncStateRecord(id: gmailID)
        context.insert(record)
        return record
    }
}

// MARK: - Fetch helpers

enum RecordQueries {
    static var activeTransactions: Predicate<TransactionRecord> {
        #Predicate<TransactionRecord> { $0.deletedAt == nil }
    }

    static var activeBudgets: Predicate<BudgetRecord> {
        #Predicate<BudgetRecord> { $0.deletedAt == nil }
    }
}

/// Resolves category IDs to categories, falling back to the default (or "Otros") for unknown IDs.
struct CategoryLookup {
    let byID: [CategoryID: SpendingCategory]

    init(_ categories: some Sequence<SpendingCategory>) {
        var map: [CategoryID: SpendingCategory] = [:]
        for category in categories { map[category.id] = category }
        byID = map
    }

    subscript(id: CategoryID) -> SpendingCategory {
        byID[id]
            ?? DefaultCategories.category(for: id)
            ?? byID[DefaultCategories.otherID]
            ?? DefaultCategories.category(for: DefaultCategories.otherID)!
    }
}
