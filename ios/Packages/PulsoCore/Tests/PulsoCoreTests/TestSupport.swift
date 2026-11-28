import Foundation
@testable import PulsoCore

/// A wall-clock instant in Bogota.
func bogota(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .bogota
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
}

func cop(_ pesos: Int64) -> Money { Money(major: pesos)! }

func month(_ year: Int, _ month: Int) -> Month { Month(year: year, month: month)! }

func tx(
    _ pesos: Int64,
    _ kind: TransactionKind = .expense,
    _ date: Date,
    category: CategoryID = DefaultCategories.otherID,
    merchant: String? = nil
) -> Transaction {
    Transaction(amount: cop(pesos), kind: kind, date: date, merchant: merchant, categoryID: category)
}
