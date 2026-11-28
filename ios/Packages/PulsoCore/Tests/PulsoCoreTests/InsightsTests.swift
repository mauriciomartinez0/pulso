import Foundation
import Testing
@testable import PulsoCore

@Suite("Insights")
struct InsightsTests {
    @Test func monthToDateComparesSameDayRange() {
        let now = bogota(2026, 11, 28, 10)
        let txs = [
            tx(100_000, .expense, bogota(2026, 11, 2)),
            tx(50_000, .expense, bogota(2026, 11, 28, 20)), // later today counts
            tx(900_000, .income, bogota(2026, 11, 3)),
            tx(80_000, .expense, bogota(2026, 10, 28, 23, 59)), // Oct 28 counts
            tx(70_000, .expense, bogota(2026, 10, 29)), // Oct 29 does not
        ]
        let c = Analytics.monthToDate(txs, now: now)
        #expect(c.month == month(2026, 11))
        #expect(c.current == cop(150_000))
        #expect(c.previous == cop(80_000))
        #expect(c.direction == .more)
        #expect(c.difference == cop(70_000))
        #expect(c.hasPreviousMonthData)
    }

    @Test func monthToDateClampsShortPreviousMonth() {
        // March 31 vs February (28 days): all of February counts.
        let txs = [tx(10_000, .expense, bogota(2026, 2, 28, 20)), tx(30_000, .expense, bogota(2026, 3, 1))]
        let c = Analytics.monthToDate(txs, now: bogota(2026, 3, 31))
        #expect(c.previous == cop(10_000))
        #expect(c.direction == .more)
        #expect(c.difference == cop(20_000))
    }

    @Test func monthToDateWithoutPreviousData() {
        let c = Analytics.monthToDate([tx(1_000, .expense, bogota(2026, 11, 1))], now: bogota(2026, 11, 5))
        #expect(!c.hasPreviousMonthData)
        let same = Analytics.monthToDate([Transaction](), now: bogota(2026, 11, 5))
        #expect(same.direction == .same)
        let less = Analytics.monthToDate([tx(5_000, .expense, bogota(2026, 10, 1))], now: bogota(2026, 11, 5))
        #expect(less.direction == .less && less.difference == cop(5_000))
    }

    @Test func budgetProgressLevels() {
        let limit = cop(300_000)
        #expect(BudgetProgress(spent: cop(0), limit: limit).level == .normal)
        #expect(BudgetProgress(spent: cop(239_999), limit: limit).level == .normal)
        #expect(BudgetProgress(spent: cop(240_000), limit: limit).level == .warning)
        let p82 = BudgetProgress(spent: cop(245_900), limit: limit)
        #expect(p82.level == .warning && p82.percent == 81)
        #expect(p82.remaining == cop(54_100))
        #expect(!p82.isOver && p82.overBy == .zero())
        let exact = BudgetProgress(spent: limit, limit: limit)
        #expect(exact.level == .over && !exact.isOver && exact.percent == 100)
        let over = BudgetProgress(spent: cop(324_000), limit: limit)
        #expect(over.level == .over && over.isOver && over.percent == 108)
        #expect(over.overBy == cop(24_000))
        #expect(over.barFraction == 1)
        #expect(BudgetProgress(spent: cop(1), limit: .zero()).level == .over)
        #expect(BudgetProgress(spent: .zero(), limit: .zero()).percent == 0)
    }

    @Test func percentUsesIntegerMath() {
        // 82 % exactly must not become 81 through floating point.
        #expect(BudgetProgress(spent: cop(246_000), limit: cop(300_000)).percent == 82)
        #expect(BudgetProgress(spent: Money(minorUnits: .max), limit: cop(1)).percent == 999)
    }

    @Test func budgetChangeAppliesFromCurrentMonth() {
        let nov = month(2026, 11)
        let old = Budget(categoryID: DefaultCategories.groceriesID, monthlyLimit: cop(300_000), startMonth: month(2026, 9))
        let id = UUID()
        let change = BudgetPlanning.change(categoryID: DefaultCategories.groceriesID, monthlyLimit: cop(400_000), existing: [old], currentMonth: nov, newID: id)
        #expect(change == .insert(Budget(id: id, categoryID: DefaultCategories.groceriesID, monthlyLimit: cop(400_000), startMonth: nov)))

        let thisMonth = Budget(categoryID: DefaultCategories.groceriesID, monthlyLimit: cop(400_000), startMonth: nov)
        let again = BudgetPlanning.change(categoryID: DefaultCategories.groceriesID, monthlyLimit: cop(450_000), existing: [old, thisMonth], currentMonth: nov)
        #expect(again == .update(id: thisMonth.id, monthlyLimit: cop(450_000)))
    }

    @Test func suggestedLimitRoundsUpToTenThousand() {
        #expect(BudgetPlanning.suggestedLimit(lastMonthSpent: cop(268_300)) == cop(270_000))
        #expect(BudgetPlanning.suggestedLimit(lastMonthSpent: cop(270_000)) == cop(270_000))
        #expect(BudgetPlanning.suggestedLimit(lastMonthSpent: Money(minorUnits: 1)) == cop(10_000))
        #expect(BudgetPlanning.suggestedLimit(lastMonthSpent: .zero()) == nil)
    }

    @Test func budgetTotalAndCrossing() {
        let nov = month(2026, 11)
        let budgets = [
            Budget(categoryID: DefaultCategories.groceriesID, monthlyLimit: cop(100_000), startMonth: nov),
            Budget(categoryID: DefaultCategories.transportID, monthlyLimit: cop(50_000), startMonth: nov),
        ]
        let existing = [tx(90_000, .expense, bogota(2026, 11, 5), category: DefaultCategories.groceriesID)]
        let statuses = Analytics.budgetStatuses(budgets: budgets, transactions: existing, in: nov)
        let total = Analytics.budgetTotal(statuses)
        #expect(total.limit == cop(150_000) && total.spent == cop(90_000))

        let small = tx(5_000, .expense, bogota(2026, 11, 6), category: DefaultCategories.groceriesID)
        let big = tx(20_000, .expense, bogota(2026, 11, 6), category: DefaultCategories.groceriesID)
        let income = tx(20_000, .income, bogota(2026, 11, 6), category: DefaultCategories.groceriesID)
        let noBudget = tx(999_000, .expense, bogota(2026, 11, 6), category: DefaultCategories.homeID)
        #expect(!Analytics.crossesBudget(adding: small, to: existing, budgets: budgets))
        #expect(Analytics.crossesBudget(adding: big, to: existing, budgets: budgets))
        #expect(!Analytics.crossesBudget(adding: income, to: existing, budgets: budgets))
        #expect(!Analytics.crossesBudget(adding: noBudget, to: existing, budgets: budgets))
        // Already over: not "crossing" again.
        #expect(!Analytics.crossesBudget(adding: small, to: existing + [big], budgets: budgets))
    }

    @Test func monthsWithData() {
        let txs = [tx(1, .expense, bogota(2026, 9, 1)), tx(1, .expense, bogota(2026, 11, 1)), tx(1, .income, bogota(2026, 9, 30))]
        #expect(Analytics.monthsWithData(txs) == [month(2026, 11), month(2026, 9)])
    }
}
