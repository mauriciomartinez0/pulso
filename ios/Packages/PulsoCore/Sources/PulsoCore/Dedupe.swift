import Foundation

/// The fields dedupe compares (ADR-0006, ADR-0009). Merchant and last4 are normalized on init.
public struct DedupeFingerprint: Sendable, Hashable {
    public let amount: Money
    public let kind: TransactionKind
    /// Digits only; `nil` when unknown.
    public let cardLast4: String?
    /// See `Dedupe.normalizeMerchant`; `nil` when unknown.
    public let merchant: String?
    public let date: Date

    public init(amount: Money, kind: TransactionKind, cardLast4: String?, merchant: String?, date: Date) {
        self.amount = amount
        self.kind = kind
        let digits = cardLast4.map { String($0.filter { $0.isASCII && $0.isNumber }) }
        self.cardLast4 = (digits?.isEmpty ?? true) ? nil : digits
        self.merchant = merchant.flatMap(Dedupe.normalizeMerchant)
        self.date = date
    }

    public init(_ transaction: Transaction) {
        self.init(
            amount: transaction.amount,
            kind: transaction.kind,
            cardLast4: transaction.cardLast4,
            merchant: transaction.merchant,
            date: transaction.date
        )
    }
}

/// Detects the same purchase arriving twice (e.g. by SMS and by the Wallet trigger).
public enum Dedupe {
    /// ±10 minutes (assumption #10).
    public static let window: TimeInterval = 10 * 60

    /// Lowercases, strips diacritics, turns punctuation into spaces and collapses whitespace:
    /// "  ÉXITO  Calle-80 " → "exito calle 80". Returns `nil` if nothing alphanumeric remains.
    public static func normalizeMerchant(_ raw: String) -> String? {
        var out = ""
        var pendingSpace = false
        for scalar in raw.decomposedStringWithCanonicalMapping.unicodeScalars {
            let properties = scalar.properties
            if properties.generalCategory == .nonspacingMark { continue }
            if properties.isAlphabetic || properties.numericType != nil {
                if pendingSpace && !out.isEmpty { out.append(" ") }
                pendingSpace = false
                out.append(contentsOf: String(scalar).lowercased())
            } else {
                pendingSpace = true
            }
        }
        return out.isEmpty ? nil : out
    }

    /// The date range a store should fetch candidates from (same amount) before calling
    /// `isLikelyDuplicate`.
    public static func searchRange(around date: Date) -> ClosedRange<Date> {
        date.addingTimeInterval(-window)...date.addingTimeInterval(window)
    }

    /// `true` when both have the same amount and kind, dates within `window`, and their
    /// last4 and merchant do not contradict each other. A missing value never contradicts;
    /// merchants also match when one is a whole-word prefix of the other ("exito" / "exito calle 80").
    ///
    /// This only answers likelihood; the caller decides policy (drop vs. mark `needsReview`).
    public static func isLikelyDuplicate(_ candidate: DedupeFingerprint, of existing: DedupeFingerprint) -> Bool {
        guard candidate.amount == existing.amount,
              candidate.kind == existing.kind,
              abs(candidate.date.timeIntervalSince(existing.date)) <= window else { return false }
        if let a = candidate.cardLast4, let b = existing.cardLast4, a != b { return false }
        if let a = candidate.merchant, let b = existing.merchant, !merchantsMatch(a, b) { return false }
        return true
    }

    private static func merchantsMatch(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        return long.hasPrefix(short + " ")
    }
}
