import Foundation

/// Totals of one month.
public struct MonthTotals: Sendable, Hashable {
    public let month: Month
    public let spent: Money
    public let income: Money
}

/// Spend of one category.
public struct CategorySpend: Sendable, Hashable {
    public let categoryID: CategoryID
    public let spent: Money
}

/// Change between two amounts (typically this month's spend vs last month's).
public struct MonthDelta: Sendable, Hashable {
    public let current: Money
    public let previous: Money
    /// `current - previous` (saturating).
    public let difference: Money
    /// `difference / previous`, e.g. 0.25 = 25% more. `nil` when `previous` is zero.
    public let fraction: Double?
}

/// Budget usage for one category in one month.
public struct BudgetStatus: Sendable, Hashable {
    public let budget: Budget
    public let spent: Money
    /// `limit - spent`; negative when over budget.
    public let remaining: Money
    /// `spent / limit` (0 = nothing spent, 1 = exactly at the limit). With a zero limit:
    /// 0 if nothing was spent, otherwise `.infinity`.
    public let fraction: Double
    public let isOver: Bool
}

/// Transactions of one local day, newest first, with day totals.
public struct DayGroup: Sendable, Hashable {
    public let day: CalendarDay
    public let transactions: [Transaction]
    public let spent: Money
    public let income: Money
}

/// Pure aggregate functions over transactions.
///
/// Conventions:
/// - Callers pass the transactions to consider (e.g. non-deleted ones). Both `confirmed` and
///   `needsReview` transactions count; filter beforehand to change that.
/// - Only transactions in `currency` are counted; others are ignored.
/// - Sums saturate instead of trapping (unreachable with validated amounts).
public enum Analytics {
    public static func totals(
        _ transactions: some Sequence<Transaction>,
        in month: Month,
        timeZone: TimeZone = .bogota,
        currency: Currency = .cop
    ) -> MonthTotals {
        let range = month.range(in: timeZone)
        var spent = Money.zero(currency)
        var income = Money.zero(currency)
        for t in transactions where t.amount.currency == currency && range.contains(t.date) {
            switch t.kind {
            case .expense: spent = spent.saturatingAdding(t.amount)
            case .income: income = income.saturatingAdding(t.amount)
            }
        }
        return MonthTotals(month: month, spent: spent, income: income)
    }

    /// Expense total per category in `month`. Categories without spend are absent.
    public static func spendByCategory(
        _ transactions: some Sequence<Transaction>,
        in month: Month,
        timeZone: TimeZone = .bogota,
        currency: Currency = .cop
    ) -> [CategoryID: Money] {
        let range = month.range(in: timeZone)
        var result: [CategoryID: Money] = [:]
        for t in transactions
        where t.kind == .expense && t.amount.currency == currency && range.contains(t.date) {
            result[t.categoryID] = (result[t.categoryID] ?? .zero(currency)).saturatingAdding(t.amount)
        }
        return result
    }

    /// Top `count` categories by spend in `month`, largest first; ties ordered by category ID.
    public static func topCategories(
        _ transactions: some Sequence<Transaction>,
        in month: Month,
        count: Int,
        timeZone: TimeZone = .bogota,
        currency: Currency = .cop
    ) -> [CategorySpend] {
        guard count > 0 else { return [] }
        return spendByCategory(transactions, in: month, timeZone: timeZone, currency: currency)
            .map { CategorySpend(categoryID: $0.key, spent: $0.value) }
            .sorted { $0.spent != $1.spent ? $0.spent > $1.spent : $0.categoryID < $1.categoryID }
            .prefix(count)
            .map { $0 }
    }

    public static func delta(current: Money, previous: Money) -> MonthDelta {
        let difference = current.saturatingSubtracting(previous)
        let fraction = previous.isZero ? nil : Double(difference.minorUnits) / Double(previous.minorUnits)
        return MonthDelta(current: current, previous: previous, difference: difference, fraction: fraction)
    }

    /// Month-over-month change in total spend: `month` vs `month.previous`.
    public static func spendDelta(
        _ transactions: some Collection<Transaction>,
        in month: Month,
        timeZone: TimeZone = .bogota,
        currency: Currency = .cop
    ) -> MonthDelta {
        let current = totals(transactions, in: month, timeZone: timeZone, currency: currency).spent
        let previous = totals(transactions, in: month.previous, timeZone: timeZone, currency: currency).spent
        return delta(current: current, previous: previous)
    }

    /// The budget in effect for each category in `month`: the one with the latest
    /// `startMonth <= month`. Budgets starting after `month` are ignored.
    public static func effectiveBudgets(_ budgets: some Sequence<Budget>, in month: Month) -> [Budget] {
        var byCategory: [CategoryID: Budget] = [:]
        for budget in budgets where budget.startMonth <= month {
            if let existing = byCategory[budget.categoryID], existing.startMonth >= budget.startMonth { continue }
            byCategory[budget.categoryID] = budget
        }
        return byCategory.values.sorted { $0.categoryID < $1.categoryID }
    }

    /// Status of each effective budget in `month`, ordered by category ID.
    public static func budgetStatuses(
        budgets: some Sequence<Budget>,
        transactions: some Sequence<Transaction>,
        in month: Month,
        timeZone: TimeZone = .bogota
    ) -> [BudgetStatus] {
        let effective = effectiveBudgets(budgets, in: month)
        let all = Array(transactions)
        var spendCache: [Currency: [CategoryID: Money]] = [:]
        return effective.map { budget in
            let limit = budget.monthlyLimit
            if spendCache[limit.currency] == nil {
                spendCache[limit.currency] = spendByCategory(all, in: month, timeZone: timeZone, currency: limit.currency)
            }
            let spent = spendCache[limit.currency]?[budget.categoryID] ?? .zero(limit.currency)
            let remaining = limit.saturatingSubtracting(spent)
            let fraction: Double
            if limit.minorUnits > 0 {
                fraction = Double(spent.minorUnits) / Double(limit.minorUnits)
            } else {
                fraction = spent.isZero ? 0 : .infinity
            }
            return BudgetStatus(budget: budget, spent: spent, remaining: remaining, fraction: fraction, isOver: spent > limit)
        }
    }

    /// Groups transactions by local day, newest day first; within a day newest first
    /// (ties broken by `createdAt`, then `id`, so order is deterministic).
    public static func dayGroups(
        _ transactions: some Sequence<Transaction>,
        timeZone: TimeZone = .bogota,
        currency: Currency = .cop
    ) -> [DayGroup] {
        let grouped = Dictionary(grouping: transactions) { CalendarDay(containing: $0.date, timeZone: timeZone) }
        return grouped.keys.sorted(by: >).map { day in
            let items = grouped[day]!.sorted { a, b in
                if a.date != b.date { return a.date > b.date }
                if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
                return a.id.uuidString < b.id.uuidString
            }
            var spent = Money.zero(currency)
            var income = Money.zero(currency)
            for t in items where t.amount.currency == currency {
                switch t.kind {
                case .expense: spent = spent.saturatingAdding(t.amount)
                case .income: income = income.saturatingAdding(t.amount)
                }
            }
            return DayGroup(day: day, transactions: items, spent: spent, income: income)
        }
    }
}
