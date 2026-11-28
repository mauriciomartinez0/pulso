import Foundation
import Testing
@testable import PulsoCore

@Suite("SpanishDates")
struct SpanishDatesTests {
    // 2026-11-23 is a Monday.
    private let now = bogota(2026, 11, 28, 18, 30)

    @Test func monthNames() {
        #expect(SpanishDates.monthName(11) == "noviembre")
        #expect(SpanishDates.shortMonthName(10) == "oct")
        #expect(SpanishDates.monthYear(month(2026, 11)) == "Noviembre 2026")
        #expect(SpanishDates.monthYear(month(2027, 1)) == "Enero 2027")
    }

    @Test func dayHeaders() {
        let today = CalendarDay(containing: now)
        #expect(SpanishDates.dayHeader(today, today: today) == "Hoy")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 11, 27)), today: today) == "Ayer")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 11, 23)), today: today) == "Lunes 23 de noviembre")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2025, 11, 24)), today: today) == "Lunes 24 de noviembre de 2025")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 11, 25)), today: today) == "Miércoles 25 de noviembre")
        let jan1 = CalendarDay(containing: bogota(2027, 1, 1))
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 12, 31)), today: jan1) == "Ayer")
    }

    @Test func times() {
        #expect(SpanishDates.time(bogota(2026, 11, 28, 14, 15)) == "2:15 p. m.")
        #expect(SpanishDates.time(bogota(2026, 11, 28, 9, 5)) == "9:05 a. m.")
        #expect(SpanishDates.time(bogota(2026, 11, 28, 12, 0)) == "12:00 p. m.")
        #expect(SpanishDates.time(bogota(2026, 11, 28, 0, 7)) == "12:07 a. m.")
    }

    @Test func relativeLabels() {
        #expect(SpanishDates.relativeShort(bogota(2026, 11, 28, 14, 15), now: now) == "Hoy, 2:15 p. m.")
        #expect(SpanishDates.relativeShort(bogota(2026, 11, 27, 14, 15), now: now) == "Ayer")
        #expect(SpanishDates.relativeShort(bogota(2026, 11, 24, 14, 15), now: now) == "24 nov")
        #expect(SpanishDates.relativeShort(bogota(2025, 11, 24, 14, 15), now: now) == "24 nov 2025")
        #expect(SpanishDates.dateTimeCaption(bogota(2026, 11, 28, 14, 15), now: now) == "Hoy, 2:15 p. m.")
        #expect(SpanishDates.dateTimeCaption(bogota(2026, 11, 27, 14, 15), now: now) == "Ayer, 2:15 p. m.")
        #expect(SpanishDates.dateTimeCaption(bogota(2026, 11, 24, 14, 15), now: now) == "24 nov, 2:15 p. m.")
        #expect(SpanishDates.longDateTime(bogota(2026, 11, 23, 14, 15), now: now) == "Lunes 23 de noviembre, 2:15 p. m.")
    }

    @Test func midnightBoundaryUsesBogota() {
        // 04:30 UTC on the 28th is still the 27th in Bogota.
        let utc = Date(timeIntervalSince1970: bogota(2026, 11, 27, 23, 30).timeIntervalSince1970)
        #expect(CalendarDay(containing: utc).day == 27)
        #expect(CalendarDay(containing: bogota(2026, 11, 30)).adding(days: 1) == CalendarDay(containing: bogota(2026, 12, 1)))
    }
}
