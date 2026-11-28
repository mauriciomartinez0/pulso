import Foundation

/// Identifier of a category. Default categories use stable strings ("default.mercado");
/// user-created categories use a lowercase UUID string. Stable IDs keep seeding and sync deterministic.
public struct CategoryID: RawRepresentable, Sendable, Hashable, Codable, Comparable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    /// A fresh ID for a user-created category.
    public static func newCustom() -> CategoryID {
        CategoryID(rawValue: UUID().uuidString.lowercased())
    }

    public static func < (lhs: CategoryID, rhs: CategoryID) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum TransactionKind: String, Sendable, Hashable, Codable, CaseIterable {
    case expense
    case income
}

public enum TransactionSource: String, Sendable, Hashable, Codable, CaseIterable {
    case manual
    case message
    case wallet
    case share
    case email
    case statement
}

public enum TransactionStatus: String, Sendable, Hashable, Codable, CaseIterable {
    case confirmed
    case needsReview
}

/// Canonical transaction shape; the SwiftData model in PulsoStore mirrors it.
///
/// `amount` is always a positive magnitude; `kind` carries the direction.
public struct Transaction: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var amount: Money
    public var kind: TransactionKind
    /// The instant the purchase/income happened (not when it was recorded).
    public var date: Date
    public var merchant: String?
    public var note: String?
    public var categoryID: CategoryID
    public var source: TransactionSource
    public var status: TransactionStatus
    /// Last four digits of the card/account when known (from a bank message). Used by dedupe.
    public var cardLast4: String?
    /// Placeholder for the opt-in encrypted raw message (ADR assumptions #11). Encryption lives in the app.
    public var rawTextEncrypted: Data?
    /// Stable ID in the source system (for example "gmail:<id>"), so nothing is imported twice.
    public var externalID: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        amount: Money,
        kind: TransactionKind = .expense,
        date: Date,
        merchant: String? = nil,
        note: String? = nil,
        categoryID: CategoryID = DefaultCategories.otherID,
        source: TransactionSource = .manual,
        status: TransactionStatus = .confirmed,
        cardLast4: String? = nil,
        rawTextEncrypted: Data? = nil,
        externalID: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.amount = amount
        self.kind = kind
        self.date = date
        self.merchant = merchant
        self.note = note
        self.categoryID = categoryID
        self.source = source
        self.status = status
        self.cardLast4 = cardLast4
        self.rawTextEncrypted = rawTextEncrypted
        self.externalID = externalID
        self.createdAt = createdAt ?? date
        self.updatedAt = updatedAt ?? createdAt ?? date
    }
}

public struct SpendingCategory: Sendable, Hashable, Codable, Identifiable {
    public var id: CategoryID
    public var name: String
    /// SF Symbol name, stored as a plain string.
    public var symbolName: String
    /// "#RRGGBB".
    public var colorHex: String
    public var isDefault: Bool
    public var isHidden: Bool
    public var sortOrder: Int

    public init(
        id: CategoryID,
        name: String,
        symbolName: String,
        colorHex: String,
        isDefault: Bool = false,
        isHidden: Bool = false,
        sortOrder: Int
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.isDefault = isDefault
        self.isHidden = isHidden
        self.sortOrder = sortOrder
    }
}

/// A monthly spending limit for a category, effective from `startMonth` until a budget
/// for the same category with a later `startMonth` replaces it.
public struct Budget: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var categoryID: CategoryID
    public var monthlyLimit: Money
    public var startMonth: Month

    public init(id: UUID = UUID(), categoryID: CategoryID, monthlyLimit: Money, startMonth: Month) {
        self.id = id
        self.categoryID = categoryID
        self.monthlyLimit = monthlyLimit
        self.startMonth = startMonth
    }
}
