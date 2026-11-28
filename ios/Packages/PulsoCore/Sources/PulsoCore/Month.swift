import Foundation

extension TimeZone {
    /// America/Bogota (UTC-5, no DST). Falls back to a fixed UTC-5 offset if tz data is missing.
    public static let bogota: TimeZone = TimeZone(identifier: "America/Bogota") ?? TimeZone(secondsFromGMT: -5 * 3600)!
}

/// A Gregorian calendar month. Stores only year and month; time-zone dependent questions
/// (which instants belong to it) take a `TimeZone`, defaulting to `.bogota`.
public struct Month: Sendable, Hashable, Codable, Comparable {
    public let year: Int
    /// 1...12
    public let month: Int

    /// Returns `nil` if `month` is outside 1...12 or `year` outside 1...9999.
    public init?(year: Int, month: Int) {
        guard (1...12).contains(month), (1...9999).contains(year) else { return nil }
        self.year = year
        self.month = month
    }

    /// The month that contains `date` as seen in `timeZone`.
    public init(containing date: Date, timeZone: TimeZone = .bogota) {
        let parts = Calendar.gregorian(timeZone).dateComponents([.year, .month], from: date)
        self.year = parts.year!
        self.month = parts.month!
    }

    public var previous: Month {
        month == 1 ? Month(uncheckedYear: year - 1, month: 12) : Month(uncheckedYear: year, month: month - 1)
    }

    public var next: Month {
        month == 12 ? Month(uncheckedYear: year + 1, month: 1) : Month(uncheckedYear: year, month: month + 1)
    }

    public var daysInMonth: Int {
        switch month {
        case 2: Month.isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Half-open instant range [first midnight, next month's first midnight) in `timeZone`.
    public func range(in timeZone: TimeZone = .bogota) -> Range<Date> {
        start(in: timeZone)..<next.start(in: timeZone)
    }

    public func contains(_ date: Date, timeZone: TimeZone = .bogota) -> Bool {
        range(in: timeZone).contains(date)
    }

    public static func < (lhs: Month, rhs: Month) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    private init(uncheckedYear year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    private func start(in timeZone: TimeZone) -> Date {
        Calendar.gregorian(timeZone).date(from: DateComponents(year: year, month: month, day: 1))!
    }
}

/// A local calendar day, used to group transactions in the list.
public struct CalendarDay: Sendable, Hashable, Codable, Comparable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(containing date: Date, timeZone: TimeZone = .bogota) {
        let parts = Calendar.gregorian(timeZone).dateComponents([.year, .month, .day], from: date)
        self.year = parts.year!
        self.month = parts.month!
        self.day = parts.day!
    }

    /// Local midnight that starts this day in `timeZone`.
    public func start(in timeZone: TimeZone = .bogota) -> Date {
        Calendar.gregorian(timeZone).date(from: DateComponents(year: year, month: month, day: day))!
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

extension Calendar {
    static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
