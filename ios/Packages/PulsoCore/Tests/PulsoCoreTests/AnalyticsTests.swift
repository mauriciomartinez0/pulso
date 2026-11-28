import Foundation
import Testing
@testable import PulsoCore

@Suite("Analytics")
struct AnalyticsTests {
    let groceries = DefaultCategories.groceriesID
    let food = DefaultCategories.restaurantsID
    let transport = DefaultCategories.transportID

    var sample: [Transaction] {
        [
            tx(100_000, .expense, bogota(2026, 11, 1, 0, 0), category: groceries),   // first instant of Nov
            tx(50_000, .expense, bogota(2026, 11, 15), category: food),
            tx(20_000, .expense, bogota(2026, 11, 30, 23, 59), category: groceries),
            tx(3_000_000, .income, bogota(2026, 11, 5)),
            tx(70_000, .expense, bogota(2026, 10, 31, 23, 59), category: groceries),  // October
            tx(10_000, .expense, bogota(2026, 12, 1, 0, 0), category: transport),      // December
        ]
    }

    @Test func monthTotals() {
        let totals = Analytics.totals(sample, in: month(2026, 11))
        #expect(totals.spent == cop(170_000))
        #expect(totals.income == cop(3_000_000))
        #expect(Analytics.totals(sample, in: month(2026, 10)).spent == cop(70_000))
        #expect(Analytics.totals([], in: month(2026, 10)) == MonthTotals(month: month(2026, 10), spent: .zero(), income: .zero()))
    }

    @Test func totalsRespectTimeZone() {
        // 2026-12-01 02:00 UTC = Nov 30 21:00 in Bogota.
        let t = tx(5_000, .expense, Date(timeIntervalSince1970: 1_796_090_400))
        #expect(Analytics.totals([t], in: month(2026, 11)).spent == cop(5_000))
        #expect(Analytics.totals([t], in: month(2026, 12), timeZone: TimeZone(identifier: "UTC")!).spent == cop(5_000))
    }

    @Test func needsReviewCounts() {
        var t = tx(5_000, .expense, bogota(2026, 11, 2))
        t.status = .needsReview
        #expect(Analytics.totals([t], in: month(2026, 11)).spent == cop(5_000))
    }

    @Test func spendPerCategory() {
        let spend = Analytics.spendByCategory(sample, in: month(2026, 11))
        #expect(spend == [groceries: cop(120_000), food: cop(50_000)])
    }

    @Test func topN() {
        let top = Analytics.topCategories(sample, in: month(2026, 11), count: 1)
        #expect(top == [CategorySpend(categoryID: groceries, spent: cop(120_000))])
        #expect(Analytics.topCategories(sample, in: month(2026, 11), count: 10).count == 2)
        #expect(Analytics.topCategories(sample, in: month(2026, 11), count: 0).isEmpty)
        #expect(Analytics.topCategories(sample, in: month(2026, 11), count: -1).isEmpty)
    }

    @Test func topNTiesAreDeterministic() {
        let ties = [
            tx(10, .expense, bogota(2026, 11, 2), category: transport),
            tx(10, .expense, bogota(2026, 11, 2), category: food),
            tx(10, .expense, bogota(2026, 11, 2), category: groceries),
        ]
        let ids = Analytics.topCategories(ties, in: month(2026, 11), count: 3).map(\.categoryID.rawValue)
        #expect(ids == ids.sorted())
    }

    @Test func monthOverMonth() {
        let d = Analytics.spendDelta(sample, in: month(2026, 11))
        #expect(d.current == cop(170_000))
        #expect(d.previous == cop(70_000))
        #expect(d.difference == cop(100_000))
        #expect(abs(d.fraction! - 100.0 / 70.0) < 1e-12)

        let decrease = Analytics.delta(current: cop(50), previous: cop(100))
        #expect(decrease.difference == cop(-50))
        #expect(decrease.fraction == -0.5)

        let fromZero = Analytics.delta(current: cop(50), previous: .zero())
        #expect(fromZero.fraction == nil)
        #expect(fromZero.difference == cop(50))
    }

    @Test func budgets() {
        let budgets = [
            Budget(categoryID: groceries, monthlyLimit: cop(100_000), startMonth: month(2026, 1)),
            Budget(categoryID: food, monthlyLimit: cop(80_000), startMonth: month(2026, 11)),
            Budget(categoryID: transport, monthlyLimit: cop(0), startMonth: month(2026, 11)),
        ]
        let statuses = Analytics.budgetStatuses(budgets: budgets, transactions: sample, in: month(2026, 11))
        #expect(statuses.map(\.budget.categoryID) == [groceries, food, transport].sorted())

        let g = statuses.first { $0.budget.categoryID == groceries }!
        #expect(g.spent == cop(120_000))
        #expect(g.remaining == cop(-20_000))
        #expect(g.fraction == 1.2)
        #expect(g.isOver)

        let f = statuses.first { $0.budget.categoryID == food }!
        #expect(f.spent == cop(50_000))
        #expect(f.remaining == cop(30_000))
        #expect(f.fraction == 0.625)
        #expect(!f.isOver)

        let t = statuses.first { $0.budget.categoryID == transport }!
        #expect(t.spent == .zero())
        #expect(t.fraction == 0)
        #expect(!t.isOver)
    }

    @Test func budgetExactlyAtLimitIsNotOver() {
        let budget = Budget(categoryID: food, monthlyLimit: cop(50_000), startMonth: month(2026, 11))
        let status = Analytics.budgetStatuses(budgets: [budget], transactions: sample, in: month(2026, 11)).first!
        #expect(status.fraction == 1)
        #expect(!status.isOver)
        #expect(status.remaining == .zero())
    }

    @Test func zeroLimitWithSpendIsInfinite() {
        let budget = Budget(categoryID: food, monthlyLimit: .zero(), startMonth: month(2026, 11))
        let status = Analytics.budgetStatuses(budgets: [budget], transactions: sample, in: month(2026, 11)).first!
        #expect(status.fraction == .infinity)
        #expect(status.isOver)
    }

    @Test func effectiveBudgetPicksLatestStartedOne() {
        let old = Budget(categoryID: groceries, monthlyLimit: cop(100), startMonth: month(2026, 1))
        let current = Budget(categoryID: groceries, monthlyLimit: cop(200), startMonth: month(2026, 6))
        let future = Budget(categoryID: groceries, monthlyLimit: cop(300), startMonth: month(2027, 1))
        #expect(Analytics.effectiveBudgets([future, old, current], in: month(2026, 11)) == [current])
        #expect(Analytics.effectiveBudgets([future, old, current], in: month(2026, 3)) == [old])
        #expect(Analytics.effectiveBudgets([future], in: month(2026, 11)).isEmpty)
    }

    @Test func dayGrouping() {
        let a = tx(10_000, .expense, bogota(2026, 11, 28, 9))
        let b = tx(20_000, .expense, bogota(2026, 11, 28, 18))
        let c = tx(500_000, .income, bogota(2026, 11, 28, 8))
        let d = tx(5_000, .expense, bogota(2026, 11, 27, 23, 59))
        let groups = Analytics.dayGroups([a, d, c, b])
        #expect(groups.count == 2)
        #expect(groups[0].day == CalendarDay(containing: bogota(2026, 11, 28)))
        #expect(groups[0].transactions.map(\.id) == [b.id, a.id, c.id])
        #expect(groups[0].spent == cop(30_000))
        #expect(groups[0].income == cop(500_000))
        #expect(groups[1].transactions.map(\.id) == [d.id])
        #expect(groups[1].spent == cop(5_000))
        #expect(Analytics.dayGroups([]).isEmpty)
    }

    @Test func dayGroupingTieBreakIsDeterministic() {
        let date = bogota(2026, 11, 28)
        let early = Transaction(amount: cop(1), date: date, createdAt: date)
        let late = Transaction(amount: cop(2), date: date, createdAt: date.addingTimeInterval(60))
        #expect(Analytics.dayGroups([early, late])[0].transactions.map(\.id) == [late.id, early.id])
        #expect(Analytics.dayGroups([late, early])[0].transactions.map(\.id) == [late.id, early.id])
    }

    @Test func sumsSaturateInsteadOfTrapping() {
        let huge = Transaction(amount: Money(minorUnits: .max), date: bogota(2026, 11, 2))
        let more = Transaction(amount: Money(minorUnits: 1_000), date: bogota(2026, 11, 3))
        #expect(Analytics.totals([huge, more], in: month(2026, 11)).spent.minorUnits == .max)
    }
}
