import Foundation
import Testing
@testable import PulsoCore

@Suite("Manual entry validation")
struct ManualEntryTests {
    let now = bogota(2026, 11, 28, 12)

    func draft(_ amount: Money = cop(45_900), merchant: String? = nil, note: String? = nil, date: Date? = nil) -> ManualEntryDraft {
        ManualEntryDraft(amount: amount, date: date ?? now, merchant: merchant, note: note, categoryID: DefaultCategories.groceriesID)
    }

    @Test func validDraft() {
        #expect(draft(merchant: "Éxito", note: "mercado").validate(now: now).isEmpty)
    }

    @Test func amount() {
        #expect(draft(.zero()).validate(now: now) == [.amountNotPositive])
        #expect(draft(cop(-1)).validate(now: now) == [.amountNotPositive])
        #expect(draft(Money(minorUnits: 1)).validate(now: now).isEmpty)
        #expect(draft(ManualEntryDraft.maxAmount).validate(now: now).isEmpty)
        #expect(draft(Money(minorUnits: ManualEntryDraft.maxAmount.minorUnits + 1)).validate(now: now) == [.amountTooLarge])
        #expect(draft(Money(minorUnits: .max)).validate(now: now) == [.amountTooLarge])
    }

    @Test func merchantLength() {
        let limit = ManualEntryDraft.maxMerchantLength
        #expect(draft(merchant: String(repeating: "a", count: limit)).validate(now: now).isEmpty)
        #expect(draft(merchant: String(repeating: "é", count: limit)).validate(now: now).isEmpty)
        #expect(draft(merchant: "  " + String(repeating: "a", count: limit) + "  ").validate(now: now).isEmpty)
        #expect(draft(merchant: String(repeating: "a", count: limit + 1)).validate(now: now) == [.merchantTooLong])
    }

    @Test func noteLength() {
        let limit = ManualEntryDraft.maxNoteLength
        #expect(draft(note: String(repeating: "x", count: limit)).validate(now: now).isEmpty)
        #expect(draft(note: String(repeating: "x", count: limit + 1)).validate(now: now) == [.noteTooLong])
    }

    @Test func futureDate() {
        #expect(draft(date: now.addingTimeInterval(24 * 3600)).validate(now: now).isEmpty)
        #expect(draft(date: now.addingTimeInterval(24 * 3600 + 1)).validate(now: now) == [.dateInFuture])
        #expect(draft(date: bogota(2001, 1, 1)).validate(now: now).isEmpty)
    }

    @Test func reportsAllErrorsInFieldOrder() {
        let bad = draft(
            .zero(),
            merchant: String(repeating: "a", count: 81),
            note: String(repeating: "b", count: 501),
            date: now.addingTimeInterval(7 * 86_400)
        )
        #expect(bad.validate(now: now) == [.amountNotPositive, .merchantTooLong, .noteTooLong, .dateInFuture])
    }

    @Test func makeTransaction() throws {
        let id = UUID()
        let t = try #require(draft(merchant: "  Éxito ", note: "   ").makeTransaction(id: id, now: now))
        #expect(t.id == id)
        #expect(t.merchant == "Éxito")
        #expect(t.note == nil)
        #expect(t.source == .manual && t.status == .confirmed)
        #expect(t.categoryID == DefaultCategories.groceriesID)
        #expect(t.createdAt == now && t.updatedAt == now)
        #expect(draft(.zero()).makeTransaction(now: now) == nil)
    }

    @Test func messages() {
        for error in ManualEntryError.allCases {
            #expect(error.messageKey.hasPrefix("validation."))
            #expect(!error.defaultMessage.isEmpty)
        }
        #expect(Set(ManualEntryError.allCases.map(\.messageKey)).count == ManualEntryError.allCases.count)
        #expect(ManualEntryError.merchantTooLong.defaultMessage.contains("80"))
    }

    @Test func parseErrorMapping() {
        #expect(ManualEntryError(.empty) == .amountMissing)
        #expect(ManualEntryError(.overflow) == .amountTooLarge)
        #expect(ManualEntryError(.invalidGrouping) == .amountInvalid)
        #expect(ManualEntryError(.tooManyFractionDigits) == .amountInvalid)
    }
}
