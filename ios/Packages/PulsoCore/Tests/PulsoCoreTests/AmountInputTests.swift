import Testing
@testable import PulsoCore

@Suite("AmountInput and spoken money")
struct AmountInputTests {
    private func typed(_ keys: String, allowsCents: Bool = true) -> AmountInput {
        var input = AmountInput(allowsCents: allowsCents)
        for key in keys {
            if key == "," { input.appendDecimalSeparator() } else { input.append(digit: Int(String(key))!) }
        }
        return input
    }

    @Test func liveDisplay() {
        #expect(AmountInput().displayString == "$0")
        #expect(AmountInput().isEmpty)
        #expect(typed("4").displayString == "$4")
        #expect(typed("45").displayString == "$45")
        #expect(typed("4590").displayString == "$4.590")
        #expect(typed("45900").displayString == "$45.900")
        #expect(typed("45900,").displayString == "$45.900,")
        #expect(typed("45900,5").displayString == "$45.900,5")
        #expect(typed(",5").displayString == "$0,5")
    }

    @Test func valueInMinorUnits() {
        #expect(typed("45900").money == cop(45_900))
        #expect(typed("45900,5").money.minorUnits == 4_590_050)
        #expect(typed("45900,05").money.minorUnits == 4_590_005)
        #expect(typed("").money == .zero())
    }

    @Test func leadingZerosAndLimits() {
        var input = AmountInput()
        #expect(input.append(digit: 0) == .ignored)
        #expect(input.isEmpty)
        #expect(typed("007").displayString == "$7")
        var cents = typed("1,23")
        #expect(cents.money.minorUnits == 123)
        #expect(cents.append(digit: 4) == .ignored)
        #expect(cents.appendDecimalSeparator() == .ignored)
        #expect(typed("5,", allowsCents: false).displayString == "$5")
    }

    @Test func maxDigitsAndMaxAmount() {
        var input = AmountInput(maxAmount: nil)
        for _ in 0..<12 { #expect(input.append(digit: 9) == .accepted) }
        #expect(input.append(digit: 9) == .maxReached)
        #expect(input.integerDigits.count == 12)

        var bounded = AmountInput()
        for _ in 0..<11 { bounded.append(digit: 9) }
        // 99.999.999.999 > 10.000.000.000: the 11th nine is refused.
        #expect(bounded.integerDigits.count == 10)
        #expect(bounded.money <= ManualEntryDraft.maxAmount)
    }

    @Test func deleteAndClear() {
        var input = typed("45,5")
        input.deleteBackward()
        #expect(input.displayString == "$45,")
        input.deleteBackward()
        #expect(input.displayString == "$45")
        input.deleteBackward()
        #expect(input.displayString == "$4")
        input.clear()
        #expect(input.isEmpty)
        input.deleteBackward()
        #expect(input.isEmpty)
    }

    @Test func prefillFromMoney() {
        #expect(AmountInput(cop(45_900)).displayString == "$45.900")
        #expect(AmountInput(Money(minorUnits: 4_590_050)).displayString == "$45.900,50")
        #expect(AmountInput(Money(minorUnits: 4_590_005)).money.minorUnits == 4_590_005)
        #expect(AmountInput(.zero()).isEmpty)
    }

    @Test("spoken form", arguments: [
        (Int64(4_590_000), "45.900 pesos"),
        (4_590_050, "45.900 pesos con 50 centavos"),
        (4_590_001, "45.900 pesos con 1 centavo"),
        (0, "0 pesos"),
        (100, "1 peso"),
        (123_456_789_00, "123.456.789 pesos"),
        (-1_200_000, "menos 12.000 pesos"),
    ])
    func spoken(minor: Int64, expected: String) {
        #expect(MoneyFormatter.spokenString(Money(minorUnits: minor)) == expected)
        #expect(!MoneyFormatter.spokenString(Money(minorUnits: minor)).contains("$"))
    }

    @Test func widgetString() {
        #expect(MoneyFormatter.widgetString(cop(845_900), maxCharacters: 9) == "$845.900")
        #expect(MoneyFormatter.widgetString(cop(1_234_567), maxCharacters: 9) == "$1,2 M")
        #expect(MoneyFormatter.widgetString(cop(1_234_567), maxCharacters: 12) == "$1.234.567")
    }
}
