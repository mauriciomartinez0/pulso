import Foundation
import Testing
@testable import PulsoCore

@Suite("Month and CalendarDay")
struct MonthTests {
    @Test func validation() {
        #expect(Month(year: 2026, month: 0) == nil)
        #expect(Month(year: 2026, month: 13) == nil)
        #expect(Month(year: 0, month: 1) == nil)
        #expect(Month(year: 2026, month: 12) != nil)
    }

    @Test func previousAndNext() {
        #expect(month(2026, 1).previous == month(2025, 12))
        #expect(month(2026, 3).previous == month(2026, 2))
        #expect(month(2025, 12).next == month(2026, 1))
        #expect(month(2026, 11).next == month(2026, 12))
    }

    @Test("days in month", arguments: [
        (2026, 1, 31), (2026, 2, 28), (2024, 2, 29), (2000, 2, 29), (1900, 2, 28),
        (2026, 4, 30), (2026, 6, 30), (2026, 9, 30), (2026, 11, 30), (2026, 12, 31),
    ])
    func days(year: Int, month m: Int, expected: Int) {
        #expect(month(year, m).daysInMonth == expected)
    }

    @Test func rangeIsHalfOpenInBogota() {
        let range = month(2026, 11).range()
        #expect(range.lowerBound == bogota(2026, 11, 1, 0, 0))
        #expect(range.upperBound == bogota(2026, 12, 1, 0, 0))
        // Bogota is UTC-5: local midnight is 05:00 UTC.
        #expect(range.lowerBound == Date(timeIntervalSince1970: 1_793_509_200))
        #expect(range.contains(bogota(2026, 11, 30, 23, 59, 59)))
        #expect(!range.contains(bogota(2026, 12, 1, 0, 0)))
        #expect(range.upperBound.timeIntervalSince(range.lowerBound) == 30 * 86_400)
    }

    @Test func containingDependsOnTimeZone() {
        // 2026-12-01 02:00 UTC is still November 30 in Bogota.
        let instant = Date(timeIntervalSince1970: 1_796_090_400)
        #expect(Month(containing: instant) == month(2026, 11))
        #expect(Month(containing: instant, timeZone: TimeZone(identifier: "UTC")!) == month(2026, 12))
        #expect(month(2026, 11).contains(instant))
    }

    @Test func ordering() {
        #expect(month(2025, 12) < month(2026, 1))
        #expect(month(2026, 2) < month(2026, 10))
        #expect(!(month(2026, 2) < month(2026, 2)))
    }

    @Test func codable() throws {
        let data = try JSONEncoder().encode(month(2026, 11))
        #expect(try JSONDecoder().decode(Month.self, from: data) == month(2026, 11))
    }

    @Test func calendarDay() {
        let day = CalendarDay(containing: bogota(2026, 11, 28, 23, 30))
        #expect(day.year == 2026 && day.month == 11 && day.day == 28)
        #expect(day.start() == bogota(2026, 11, 28, 0, 0))
        #expect(CalendarDay(containing: bogota(2026, 11, 27)) < day)
    }

    @Test func bogotaTimeZone() {
        #expect(TimeZone.bogota.secondsFromGMT(for: bogota(2026, 6, 1)) == -18_000)
    }
}
