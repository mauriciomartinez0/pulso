import Foundation
import Testing
@testable import PulsoCore

@Suite("Money arithmetic")
struct MoneyTests {
    @Test func majorInit() {
        #expect(cop(45_900).minorUnits == 4_590_000)
        #expect(Money(major: Int64.max) == nil)
        #expect(Money(major: Int64.min) == nil)
        #expect(Money(major: Int64.max / 100)?.minorUnits == Int64.max / 100 * 100)
    }

    @Test func addSubtract() throws {
        #expect(try cop(100).adding(cop(50)) == cop(150))
        #expect(try cop(100).subtracting(cop(150)) == cop(-50))
        #expect(try Money.zero().adding(.zero()) == .zero())
    }

    @Test func overflowThrows() {
        let max = Money(minorUnits: .max)
        let min = Money(minorUnits: .min)
        #expect(throws: MoneyError.overflow) { try max.adding(Money(minorUnits: 1)) }
        #expect(throws: MoneyError.overflow) { try min.subtracting(Money(minorUnits: 1)) }
        #expect(throws: MoneyError.overflow) { try max.multiplied(by: 2) }
        #expect(throws: MoneyError.overflow) { try min.negated() }
        #expect(min.absolute == nil)
        #expect(cop(-5).absolute == cop(5))
    }

    @Test func multiplyNegate() throws {
        #expect(try cop(1_500).multiplied(by: 3) == cop(4_500))
        #expect(try cop(7).negated() == cop(-7))
        #expect(try Money(minorUnits: .max).negated().minorUnits == -Int64.max)
    }

    @Test func predicates() {
        #expect(Money.zero().isZero)
        #expect(cop(1).isPositive && !cop(1).isNegative)
        #expect(cop(-1).isNegative && !cop(-1).isPositive)
    }

    @Test func comparisons() {
        #expect(cop(1) < cop(2))
        #expect(cop(-2) < cop(1))
        #expect(cop(3) == Money(minorUnits: 300, currency: .cop))
        #expect([cop(5), cop(-1), cop(3)].max() == cop(5))
    }

    @Test func sumOfSequence() throws {
        #expect(try [cop(1), cop(2), cop(3)].sum() == cop(6))
        #expect(try [Money]().sum() == .zero())
        #expect(throws: MoneyError.overflow) {
            try [Money(minorUnits: .max), Money(minorUnits: 1)].sum()
        }
    }

    @Test func saturating() {
        #expect(Money(minorUnits: .max).saturatingAdding(Money(minorUnits: 5)).minorUnits == .max)
        #expect(Money(minorUnits: .min).saturatingAdding(Money(minorUnits: -5)).minorUnits == .min)
        #expect(Money(minorUnits: .min).saturatingSubtracting(Money(minorUnits: 5)).minorUnits == .min)
        #expect(Money(minorUnits: .max).saturatingSubtracting(Money(minorUnits: -5)).minorUnits == .max)
        #expect(cop(10).saturatingSubtracting(cop(3)) == cop(7))
    }

    @Test func codableRoundTrip() throws {
        let data = try JSONEncoder().encode(cop(45_900))
        #expect(String(decoding: data, as: UTF8.self).contains("\"COP\""))
        #expect(try JSONDecoder().decode(Money.self, from: data) == cop(45_900))
    }

    @Test func currencyMetadata() {
        #expect(Currency.cop.minorUnitDigits == 2)
        #expect(Currency.cop.minorUnitsPerMajor == 100)
    }
}
