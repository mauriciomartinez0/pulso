/// Deterministic es-CO money formatting and keypad parsing (ADR-0009).
///
/// Does not use Foundation locale data, so output is identical on iOS, macOS and Linux.
/// es-CO conventions: "." groups thousands, "," separates decimals, symbol "$" before the number,
/// minus sign before the symbol ("-$12.000").
public enum MoneyFormatter {
    /// Full format. Whole amounts omit decimals ("$45.900"); otherwise two decimals ("$45.900,50").
    /// Set `alwaysShowFraction` to force them ("$45.900,00").
    public static func string(_ money: Money, alwaysShowFraction: Bool = false) -> String {
        let per = UInt64(money.currency.minorUnitsPerMajor)
        let magnitude = money.minorUnits.magnitude
        let major = magnitude / per
        let minor = magnitude % per
        var result = money.minorUnits < 0 ? "-$" : "$"
        result += grouped(major)
        if minor != 0 || alwaysShowFraction {
            result += "," + padded(minor, digits: money.currency.minorUnitDigits)
        }
        return result
    }

    /// Compact format for widgets and charts: "$950", "$4,5 mil", "$950 mil", "$1,2 M", "$1.250 M".
    ///
    /// Rules: below 1.000 the whole amount is shown; from 1.000 "mil" is used and from 1.000.000 "M".
    /// The scaled value shows one decimal when it is below 10 (a trailing ",0" is dropped),
    /// otherwise it is an integer. Rounding is half away from zero. Uses a regular space before the unit.
    public static func compactString(_ money: Money) -> String {
        let per = UInt64(money.currency.minorUnitsPerMajor)
        let magnitude = money.minorUnits.magnitude
        let pesos = magnitude / per + (magnitude % per >= per / 2 ? 1 : 0)
        let prefix = money.minorUnits < 0 && pesos > 0 ? "-$" : "$"

        if pesos < 1_000 {
            return prefix + grouped(pesos)
        }
        if pesos < 1_000_000 {
            let thousands = scaled(pesos, unit: 1_000)
            // 999.600 rounds to "1.000 mil"; fall through and show it as millions instead.
            if thousands.integer < 1_000 { return prefix + thousands.text + " mil" }
        }
        return prefix + scaled(pesos, unit: 1_000_000).text + " M"
    }

    /// `value / unit` with one decimal when below 10, else an integer; rounding half up.
    private static func scaled(_ value: UInt64, unit: UInt64) -> (integer: UInt64, text: String) {
        let tenth = unit / 10
        let tenths = value / tenth + (value % tenth >= tenth / 2 ? 1 : 0)
        if tenths < 100 {
            let integer = tenths / 10
            let decimal = tenths % 10
            return (integer, decimal == 0 ? grouped(integer) : grouped(integer) + "," + String(decimal))
        }
        let integer = value / unit + (value % unit >= unit / 2 ? 1 : 0)
        return (integer, grouped(integer))
    }

    // MARK: - Keypad parsing

    /// Parses what the user typed on the amount keypad, in es-CO notation.
    ///
    /// Accepts digits, optional "." thousands grouping (must be valid groups of three),
    /// and an optional "," followed by 0–2 decimal digits. Surrounding whitespace and a
    /// leading "$" are tolerated. Examples: "45900", "45.900", "45900,5", "45.900,50", "45900,".
    /// Negative amounts are rejected: the transaction kind carries the sign.
    public static func parseKeypadInput(_ input: String, currency: Currency = .cop) throws(MoneyParseError) -> Money {
        var text = Substring(input)
        while let c = text.first, c.isWhitespace { text.removeFirst() }
        while let c = text.last, c.isWhitespace { text.removeLast() }
        if text.first == "$" {
            text.removeFirst()
            while let c = text.first, c.isWhitespace { text.removeFirst() }
        }
        guard !text.isEmpty else { throw .empty }

        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { throw .invalidFormat }
        let integerPart = parts[0]
        let fractionPart = parts.count == 2 ? parts[1] : ""

        guard !integerPart.isEmpty else { throw .invalidFormat }
        for c in integerPart where !(c.isASCII && (c.isNumber || c == ".")) { throw .invalidCharacter }
        for c in fractionPart where !(c.isASCII && c.isNumber) { throw .invalidCharacter }

        let groups = integerPart.split(separator: ".", omittingEmptySubsequences: false)
        if groups.count > 1 {
            guard let first = groups.first, (1...3).contains(first.count),
                  groups.dropFirst().allSatisfy({ $0.count == 3 }) else { throw .invalidGrouping }
        }
        guard fractionPart.count <= currency.minorUnitDigits else { throw .tooManyFractionDigits }

        var minor: Int64 = 0
        for c in groups.joined() + fractionPart.padding(toDigits: currency.minorUnitDigits) {
            let digit = Int64(c.asciiValue! - 48)
            let (shifted, o1) = minor.multipliedReportingOverflow(by: 10)
            let (next, o2) = shifted.addingReportingOverflow(digit)
            guard !o1, !o2 else { throw .overflow }
            minor = next
        }
        return Money(minorUnits: minor, currency: currency)
    }

    // MARK: - Helpers

    static func grouped(_ value: UInt64) -> String {
        let digits = Array(String(value))
        var out = ""
        out.reserveCapacity(digits.count + digits.count / 3)
        for (index, digit) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 { out.append(".") }
            out.append(digit)
        }
        return out
    }

    private static func padded(_ value: UInt64, digits: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, digits - text.count)) + text
    }
}

/// Errors from `MoneyFormatter.parseKeypadInput`.
public enum MoneyParseError: Error, Sendable, Equatable {
    case empty
    case invalidCharacter
    case invalidFormat
    case invalidGrouping
    case tooManyFractionDigits
    case overflow
}

private extension Substring {
    func padding(toDigits digits: Int) -> String {
        String(self) + String(repeating: "0", count: Swift.max(0, digits - count))
    }
}
