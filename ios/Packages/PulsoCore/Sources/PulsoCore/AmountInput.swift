/// State of the amount keypad (design spec §2.4): whole pesos by default, a "," key switches to
/// cents (up to the currency's minor digits), leading zeros are ignored and the integer part is
/// capped both by digit count and by `maxAmount`.
public struct AmountInput: Sendable, Hashable {
    public enum KeyOutcome: Sendable, Hashable {
        /// The key changed the value.
        case accepted
        /// The key had no effect (leading zero, second separator, third decimal…).
        case ignored
        /// The key would exceed the digit limit or `maxAmount`; nothing changed.
        case maxReached
    }

    public static let defaultMaxIntegerDigits = 12

    public let currency: Currency
    public let allowsCents: Bool
    public let maxIntegerDigits: Int
    /// Upper bound for the value; `nil` for no bound besides `maxIntegerDigits`.
    public let maxAmount: Money?

    /// Typed integer digits without leading zeros ("" means zero).
    public private(set) var integerDigits: String = ""
    public private(set) var hasDecimalSeparator = false
    /// Typed decimal digits (0...minorUnitDigits), not padded.
    public private(set) var fractionDigits: String = ""

    public init(
        currency: Currency = .cop,
        allowsCents: Bool = true,
        maxIntegerDigits: Int = AmountInput.defaultMaxIntegerDigits,
        maxAmount: Money? = ManualEntryDraft.maxAmount
    ) {
        self.currency = currency
        self.allowsCents = allowsCents
        self.maxIntegerDigits = max(1, maxIntegerDigits)
        self.maxAmount = maxAmount
    }

    /// Prefills the keypad with an existing amount (e.g. when editing). Negative amounts use their magnitude.
    public init(
        _ money: Money,
        allowsCents: Bool = true,
        maxIntegerDigits: Int = AmountInput.defaultMaxIntegerDigits,
        maxAmount: Money? = ManualEntryDraft.maxAmount
    ) {
        self.init(currency: money.currency, allowsCents: allowsCents, maxIntegerDigits: maxIntegerDigits, maxAmount: maxAmount)
        let per = UInt64(money.currency.minorUnitsPerMajor)
        let magnitude = money.minorUnits.magnitude
        let major = magnitude / per
        let minor = magnitude % per
        integerDigits = major == 0 ? "" : String(major)
        if minor != 0 && allowsCents {
            hasDecimalSeparator = true
            let text = String(minor)
            fractionDigits = String(repeating: "0", count: max(0, money.currency.minorUnitDigits - text.count)) + text
        }
    }

    /// True when nothing has been typed.
    public var isEmpty: Bool { integerDigits.isEmpty && !hasDecimalSeparator && fractionDigits.isEmpty }

    public var money: Money {
        var minor: Int64 = 0
        for c in integerDigits + fractionDigits.padding(to: currency.minorUnitDigits) {
            minor = minor &* 10 &+ Int64(c.asciiValue! - 48)
        }
        return Money(minorUnits: minor, currency: currency)
    }

    /// What the amount display shows while typing: "$0", "$4.590", "$45.900,", "$45.900,5".
    public var displayString: String {
        var text = "$" + MoneyFormatter.grouped(UInt64(integerDigits) ?? 0)
        if hasDecimalSeparator { text += "," + fractionDigits }
        return text
    }

    @discardableResult
    public mutating func append(digit: Int) -> KeyOutcome {
        guard (0...9).contains(digit) else { return .ignored }
        let character = Character(String(digit))
        var next = self
        if hasDecimalSeparator {
            guard fractionDigits.count < currency.minorUnitDigits else { return .ignored }
            next.fractionDigits.append(character)
        } else {
            if integerDigits.isEmpty && digit == 0 { return .ignored }
            guard integerDigits.count < maxIntegerDigits else { return .maxReached }
            next.integerDigits.append(character)
        }
        if let maxAmount, maxAmount.currency == currency, next.money > maxAmount { return .maxReached }
        self = next
        return .accepted
    }

    @discardableResult
    public mutating func appendDecimalSeparator() -> KeyOutcome {
        guard allowsCents, currency.minorUnitDigits > 0, !hasDecimalSeparator else { return .ignored }
        hasDecimalSeparator = true
        return .accepted
    }

    /// Removes the last typed digit, or the "," when no decimals were typed after it.
    public mutating func deleteBackward() {
        if !fractionDigits.isEmpty {
            fractionDigits.removeLast()
        } else if hasDecimalSeparator {
            hasDecimalSeparator = false
        } else if !integerDigits.isEmpty {
            integerDigits.removeLast()
        }
    }

    public mutating func clear() {
        integerDigits = ""
        hasDecimalSeparator = false
        fractionDigits = ""
    }
}

private extension String {
    func padding(to digits: Int) -> String {
        self + String(repeating: "0", count: Swift.max(0, digits - count))
    }
}

extension MoneyFormatter {
    /// The VoiceOver form of an amount (design spec §2.1). Never contains "$", which VoiceOver reads
    /// as "dólar": "45.900 pesos", "45.900 pesos con 50 centavos", "1 peso", "menos 12.000 pesos".
    public static func spokenString(_ money: Money) -> String {
        let per = UInt64(money.currency.minorUnitsPerMajor)
        let magnitude = money.minorUnits.magnitude
        let major = magnitude / per
        let minor = magnitude % per
        var text = money.minorUnits < 0 ? "menos " : ""
        text += grouped(major) + (major == 1 ? " peso" : " pesos")
        if minor != 0 {
            text += " con \(minor) " + (minor == 1 ? "centavo" : "centavos")
        }
        return text
    }

    /// The display string for a widget: the standard format when it has at most `maxCharacters`
    /// characters, otherwise `compactString` (design spec §7: "$1.234.567" → "$1,2 M").
    public static func widgetString(_ money: Money, maxCharacters: Int) -> String {
        let standard = string(money)
        return standard.count <= maxCharacters ? standard : compactString(money)
    }
}
