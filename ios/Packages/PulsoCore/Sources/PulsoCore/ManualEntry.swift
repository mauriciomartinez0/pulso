import Foundation

/// Validation errors for manual entry. `rawValue` is the String Catalog key the app localizes;
/// `defaultMessage` is the es-CO fallback text.
public enum ManualEntryError: String, Error, Sendable, CaseIterable {
    case amountMissing = "validation.amount.missing"
    case amountInvalid = "validation.amount.invalid"
    case amountNotPositive = "validation.amount.notPositive"
    case amountTooLarge = "validation.amount.tooLarge"
    case merchantTooLong = "validation.merchant.tooLong"
    case noteTooLong = "validation.note.tooLong"
    case dateInFuture = "validation.date.inFuture"

    public var messageKey: String { rawValue }

    public var defaultMessage: String {
        switch self {
        case .amountMissing: "Ingresa un monto."
        case .amountInvalid: "El monto no es válido."
        case .amountNotPositive: "El monto debe ser mayor que cero."
        case .amountTooLarge: "El monto es demasiado alto."
        case .merchantTooLong: "El comercio puede tener máximo \(ManualEntryDraft.maxMerchantLength) caracteres."
        case .noteTooLong: "La nota puede tener máximo \(ManualEntryDraft.maxNoteLength) caracteres."
        case .dateInFuture: "La fecha no puede estar en el futuro."
        }
    }

    /// Maps a keypad parse error to the error shown to the user.
    public init(_ parseError: MoneyParseError) {
        switch parseError {
        case .empty: self = .amountMissing
        case .overflow: self = .amountTooLarge
        case .invalidCharacter, .invalidFormat, .invalidGrouping, .tooManyFractionDigits: self = .amountInvalid
        }
    }
}

/// What the manual entry sheet collects, before it becomes a `Transaction`.
public struct ManualEntryDraft: Sendable, Hashable {
    /// 10.000.000.000 COP. Keeps aggregates far from `Int64` overflow.
    public static let maxAmount = Money(minorUnits: 10_000_000_000 * 100, currency: .cop)
    public static let maxMerchantLength = 80
    public static let maxNoteLength = 500
    /// Tolerance for clock/time-zone skew when checking for future dates.
    public static let maxFutureInterval: TimeInterval = 24 * 60 * 60

    public var amount: Money
    public var kind: TransactionKind
    public var date: Date
    public var merchant: String?
    public var note: String?
    public var categoryID: CategoryID

    public init(
        amount: Money,
        kind: TransactionKind = .expense,
        date: Date,
        merchant: String? = nil,
        note: String? = nil,
        categoryID: CategoryID = DefaultCategories.otherID
    ) {
        self.amount = amount
        self.kind = kind
        self.date = date
        self.merchant = merchant
        self.note = note
        self.categoryID = categoryID
    }

    /// Merchant trimmed; `nil` if blank.
    public var normalizedMerchant: String? { Self.trimmedOrNil(merchant) }
    /// Note trimmed; `nil` if blank.
    public var normalizedNote: String? { Self.trimmedOrNil(note) }

    /// All problems, in field order (amount, merchant, note, date). Empty means valid.
    /// Lengths are counted in characters after trimming.
    public func validate(now: Date) -> [ManualEntryError] {
        var errors: [ManualEntryError] = []
        if !amount.isPositive {
            errors.append(.amountNotPositive)
        } else if amount.currency == Self.maxAmount.currency && amount > Self.maxAmount {
            errors.append(.amountTooLarge)
        }
        if let merchant = normalizedMerchant, merchant.count > Self.maxMerchantLength {
            errors.append(.merchantTooLong)
        }
        if let note = normalizedNote, note.count > Self.maxNoteLength {
            errors.append(.noteTooLong)
        }
        if date.timeIntervalSince(now) > Self.maxFutureInterval {
            errors.append(.dateInFuture)
        }
        return errors
    }

    /// A confirmed manual `Transaction`, or `nil` if `validate(now:)` reports errors.
    public func makeTransaction(id: UUID = UUID(), now: Date) -> Transaction? {
        guard validate(now: now).isEmpty else { return nil }
        return Transaction(
            id: id,
            amount: amount,
            kind: kind,
            date: date,
            merchant: normalizedMerchant,
            note: normalizedNote,
            categoryID: categoryID,
            source: .manual,
            status: .confirmed,
            createdAt: now,
            updatedAt: now
        )
    }

    private static func trimmedOrNil(_ text: String?) -> String? {
        guard let text else { return nil }
        var value = Substring(text)
        while let c = value.first, c.isWhitespace { value.removeFirst() }
        while let c = value.last, c.isWhitespace { value.removeLast() }
        return value.isEmpty ? nil : String(value)
    }
}
