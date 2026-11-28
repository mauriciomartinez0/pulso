/// ISO 4217 currency. Only COP in v1; the type exists so amounts are never untyped integers.
public enum Currency: String, Sendable, Hashable, Codable, CaseIterable {
    case cop = "COP"

    /// Number of minor-unit digits (ISO 4217). COP has 2 even though banks show whole pesos.
    public var minorUnitDigits: Int {
        switch self {
        case .cop: 2
        }
    }

    /// 10^minorUnitDigits.
    public var minorUnitsPerMajor: Int64 {
        switch self {
        case .cop: 100
        }
    }
}

/// Errors from `Money` arithmetic.
public enum MoneyError: Error, Sendable, Equatable {
    case currencyMismatch
    case overflow
}

/// An amount of money stored as integer minor units (ADR-0006). Never uses floating point.
///
/// `Money` deliberately does not conform to `CustomStringConvertible`, so it is not
/// accidentally interpolated into logs. Use `MoneyFormatter` for display.
public struct Money: Sendable, Hashable, Codable {
    public let minorUnits: Int64
    public let currency: Currency

    public init(minorUnits: Int64, currency: Currency = .cop) {
        self.minorUnits = minorUnits
        self.currency = currency
    }

    /// Creates an amount from whole major units (e.g. pesos). Returns `nil` on overflow.
    public init?(major: Int64, currency: Currency = .cop) {
        let (value, overflow) = major.multipliedReportingOverflow(by: currency.minorUnitsPerMajor)
        guard !overflow else { return nil }
        self.init(minorUnits: value, currency: currency)
    }

    public static func zero(_ currency: Currency = .cop) -> Money {
        Money(minorUnits: 0, currency: currency)
    }

    public var isZero: Bool { minorUnits == 0 }
    public var isPositive: Bool { minorUnits > 0 }
    public var isNegative: Bool { minorUnits < 0 }

    public func adding(_ other: Money) throws(MoneyError) -> Money {
        guard currency == other.currency else { throw .currencyMismatch }
        let (value, overflow) = minorUnits.addingReportingOverflow(other.minorUnits)
        guard !overflow else { throw .overflow }
        return Money(minorUnits: value, currency: currency)
    }

    public func subtracting(_ other: Money) throws(MoneyError) -> Money {
        guard currency == other.currency else { throw .currencyMismatch }
        let (value, overflow) = minorUnits.subtractingReportingOverflow(other.minorUnits)
        guard !overflow else { throw .overflow }
        return Money(minorUnits: value, currency: currency)
    }

    public func multiplied(by factor: Int64) throws(MoneyError) -> Money {
        let (value, overflow) = minorUnits.multipliedReportingOverflow(by: factor)
        guard !overflow else { throw .overflow }
        return Money(minorUnits: value, currency: currency)
    }

    public func negated() throws(MoneyError) -> Money {
        guard minorUnits != .min else { throw .overflow }
        return Money(minorUnits: -minorUnits, currency: currency)
    }

    /// Absolute value; `nil` only for `Int64.min`.
    public var absolute: Money? {
        minorUnits == .min ? nil : Money(minorUnits: minorUnits < 0 ? -minorUnits : minorUnits, currency: currency)
    }

    /// Saturating addition for aggregates. Clamps at `Int64.min/max` instead of trapping.
    /// Unreachable with amounts that passed `ManualEntryDraft.validate`; used by `Analytics`.
    func saturatingAdding(_ other: Money) -> Money {
        precondition(currency == other.currency, "saturatingAdding requires the same currency")
        let (value, overflow) = minorUnits.addingReportingOverflow(other.minorUnits)
        if !overflow { return Money(minorUnits: value, currency: currency) }
        return Money(minorUnits: other.minorUnits > 0 ? .max : .min, currency: currency)
    }

    /// Saturating subtraction; see `saturatingAdding`.
    func saturatingSubtracting(_ other: Money) -> Money {
        precondition(currency == other.currency, "saturatingSubtracting requires the same currency")
        let (value, overflow) = minorUnits.subtractingReportingOverflow(other.minorUnits)
        if !overflow { return Money(minorUnits: value, currency: currency) }
        return Money(minorUnits: other.minorUnits < 0 ? .max : .min, currency: currency)
    }
}

extension Money: Comparable {
    /// Orders by currency code first, then amount. With a single currency this is plain amount order.
    public static func < (lhs: Money, rhs: Money) -> Bool {
        if lhs.currency != rhs.currency { return lhs.currency.rawValue < rhs.currency.rawValue }
        return lhs.minorUnits < rhs.minorUnits
    }
}

extension Sequence where Element == Money {
    /// Sum of all amounts. Throws on overflow or if any element has a different currency.
    /// An empty sequence sums to zero in `currency`.
    public func sum(currency: Currency = .cop) throws(MoneyError) -> Money {
        var total = Money.zero(currency)
        for money in self {
            total = try total.adding(money)
        }
        return total
    }
}
