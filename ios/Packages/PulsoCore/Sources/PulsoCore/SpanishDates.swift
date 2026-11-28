import Foundation

/// Deterministic es-CO date labels used by lists, sheets and widgets (design spec §4).
///
/// Like `MoneyFormatter` (ADR-0009), this does not depend on Foundation locale data, so the
/// exact strings are unit-tested on Linux and identical on iOS.
public enum SpanishDates {
    static let monthNames = [
        "enero", "febrero", "marzo", "abril", "mayo", "junio",
        "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre",
    ]
    static let shortMonthNames = [
        "ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic",
    ]
    /// Indexed by `Calendar` weekday - 1 (1 = Sunday).
    static let weekdayNames = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]

    /// "noviembre" (lowercase). `month` is 1...12.
    public static func monthName(_ month: Int) -> String {
        monthNames[(month - 1).clamped(to: 0...11)]
    }

    /// "nov" (lowercase, no period).
    public static func shortMonthName(_ month: Int) -> String {
        shortMonthNames[(month - 1).clamped(to: 0...11)]
    }

    /// "Noviembre 2026".
    public static func monthYear(_ month: Month) -> String {
        monthName(month.month).capitalizedFirst + " " + String(month.year)
    }

    /// "lunes" for the day's weekday.
    public static func weekdayName(_ day: CalendarDay, timeZone: TimeZone = .bogota) -> String {
        let weekday = Calendar.gregorian(timeZone).component(.weekday, from: day.start(in: timeZone))
        return weekdayNames[(weekday - 1).clamped(to: 0...6)]
    }

    /// Section header of the list: "Hoy", "Ayer", "Lunes 24 de noviembre",
    /// "Lunes 24 de noviembre de 2025" (other years).
    public static func dayHeader(_ day: CalendarDay, today: CalendarDay, timeZone: TimeZone = .bogota) -> String {
        if day == today { return "Hoy" }
        if day == today.adding(days: -1, timeZone: timeZone) { return "Ayer" }
        return longDay(day, today: today, timeZone: timeZone)
    }

    /// "Lunes 24 de noviembre" (+ " de 2025" when not in `today`'s year).
    public static func longDay(_ day: CalendarDay, today: CalendarDay, timeZone: TimeZone = .bogota) -> String {
        var text = weekdayName(day, timeZone: timeZone).capitalizedFirst + " \(day.day) de " + monthName(day.month)
        if day.year != today.year { text += " de \(day.year)" }
        return text
    }

    /// 12-hour time as written in Colombia: "2:15 p. m.", "9:05 a. m.", "12:00 p. m." (noon).
    public static func time(_ date: Date, timeZone: TimeZone = .bogota) -> String {
        let parts = Calendar.gregorian(timeZone).dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        let minuteText = minute < 10 ? "0\(minute)" : "\(minute)"
        return "\(hour12):\(minuteText) " + (hour < 12 ? "a. m." : "p. m.")
    }

    /// Compact row label: "Hoy, 2:15 p. m.", "Ayer", "24 nov", "24 nov 2025".
    public static func relativeShort(_ date: Date, now: Date, timeZone: TimeZone = .bogota) -> String {
        let day = CalendarDay(containing: date, timeZone: timeZone)
        let today = CalendarDay(containing: now, timeZone: timeZone)
        if day == today { return "Hoy, " + time(date, timeZone: timeZone) }
        if day == today.adding(days: -1, timeZone: timeZone) { return "Ayer" }
        return shortDay(day, today: today)
    }

    /// Entry sheet date caption: "Hoy, 2:15 p. m.", "Ayer, 2:15 p. m.", "24 nov, 2:15 p. m.".
    public static func dateTimeCaption(_ date: Date, now: Date, timeZone: TimeZone = .bogota) -> String {
        let day = CalendarDay(containing: date, timeZone: timeZone)
        let today = CalendarDay(containing: now, timeZone: timeZone)
        let prefix: String
        if day == today {
            prefix = "Hoy"
        } else if day == today.adding(days: -1, timeZone: timeZone) {
            prefix = "Ayer"
        } else {
            prefix = shortDay(day, today: today)
        }
        return prefix + ", " + time(date, timeZone: timeZone)
    }

    /// Detail sheet: "Lunes 24 de noviembre, 2:15 p. m." (year added when not the current one).
    public static func longDateTime(_ date: Date, now: Date, timeZone: TimeZone = .bogota) -> String {
        let day = CalendarDay(containing: date, timeZone: timeZone)
        let today = CalendarDay(containing: now, timeZone: timeZone)
        return longDay(day, today: today, timeZone: timeZone) + ", " + time(date, timeZone: timeZone)
    }

    private static func shortDay(_ day: CalendarDay, today: CalendarDay) -> String {
        var text = "\(day.day) " + shortMonthName(day.month)
        if day.year != today.year { text += " \(day.year)" }
        return text
    }
}

extension CalendarDay {
    /// The day `days` away (negative for the past), in `timeZone`.
    public func adding(days: Int, timeZone: TimeZone = .bogota) -> CalendarDay {
        let calendar = Calendar.gregorian(timeZone)
        // Noon avoids any DST edge; Bogota has none, but other zones may.
        let noon = calendar.date(byAdding: .hour, value: 12, to: start(in: timeZone))!
        let shifted = calendar.date(byAdding: .day, value: days, to: noon)!
        return CalendarDay(containing: shifted, timeZone: timeZone)
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}

extension String {
    /// "noviembre" → "Noviembre".
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
