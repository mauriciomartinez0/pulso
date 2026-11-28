import Foundation
import Testing
@testable import PulsoCore

@Suite("Catalog, ordering, filters")
struct CatalogTests {
    @Test func styleOptions() {
        #expect(CategoryStyleOptions.swatches.count == 12)
        #expect(Set(CategoryStyleOptions.swatches.map(\.hex)).count == 12)
        #expect(CategoryStyleOptions.symbols.count == 29)
        #expect(Set(CategoryStyleOptions.symbols.map(\.symbolName)).count == 29)
        // Every default style is offered by the editor.
        for category in DefaultCategories.all {
            #expect(CategoryStyleOptions.swatchName(forHex: category.colorHex) != nil)
            #expect(CategoryStyleOptions.symbolName(for: category.symbolName) != nil)
        }
        #expect(CategoryStyleOptions.swatchName(forHex: "#2e8540") == "Verde")
    }

    @Test func chipOrder() {
        let now = bogota(2026, 11, 28)
        var categories = DefaultCategories.all
        categories[1].isHidden = true // Restaurantes
        let txs = [
            tx(1, .expense, bogota(2026, 11, 20), category: DefaultCategories.homeID),
            tx(1, .expense, bogota(2026, 11, 21), category: DefaultCategories.homeID),
            tx(1, .expense, bogota(2026, 11, 22), category: DefaultCategories.transportID),
            tx(1, .expense, bogota(2026, 1, 22), category: DefaultCategories.healthID), // outside 90 days
            tx(1, .expense, bogota(2026, 11, 22), category: DefaultCategories.restaurantsID),
        ]
        let order = CategoryOrdering.chipOrder(categories, transactions: txs, lastUsed: DefaultCategories.shoppingID, now: now).map(\.id)
        #expect(order.prefix(4) == [DefaultCategories.shoppingID, DefaultCategories.homeID, DefaultCategories.transportID, DefaultCategories.groceriesID])
        #expect(!order.contains(DefaultCategories.restaurantsID))
        #expect(order.count == 10)
    }

    @Test func preselection() {
        var categories = DefaultCategories.all
        #expect(CategoryOrdering.preselected(categories, lastUsed: nil) == DefaultCategories.groceriesID)
        #expect(CategoryOrdering.preselected(categories, lastUsed: DefaultCategories.homeID) == DefaultCategories.homeID)
        categories[3].isHidden = true
        #expect(CategoryOrdering.preselected(categories, lastUsed: DefaultCategories.homeID) == DefaultCategories.groceriesID)
        #expect(CategoryOrdering.preselected([SpendingCategory](), lastUsed: nil) == DefaultCategories.otherID)
    }

    @Test func nameValidation() {
        let all = DefaultCategories.all
        #expect(CategoryNameValidation.validate("  ", among: all, excluding: nil) == .empty)
        #expect(CategoryNameValidation.validate(String(repeating: "a", count: 25), among: all, excluding: nil) == .tooLong)
        #expect(CategoryNameValidation.validate(String(repeating: "a", count: 24), among: all, excluding: nil) == nil)
        #expect(CategoryNameValidation.validate("educacion", among: all, excluding: nil) == .duplicate)
        #expect(CategoryNameValidation.validate("Educación", among: all, excluding: DefaultCategories.educationID) == nil)
        #expect(CategoryNameValidation.validate("Mascotas", among: all, excluding: nil) == nil)
    }

    @Test func filterAndSearch() {
        let nov = month(2026, 11)
        let a = tx(10_000, .expense, bogota(2026, 11, 5), category: DefaultCategories.groceriesID, merchant: "Éxito Calle 80")
        var b = tx(20_000, .income, bogota(2026, 11, 6), category: DefaultCategories.transfersID, merchant: nil)
        b.note = "Nómina"
        let c = tx(30_000, .expense, bogota(2026, 10, 6), category: DefaultCategories.groceriesID, merchant: "D1")
        let all = [a, b, c]

        #expect(TransactionFilter.default(currentMonth: nov).apply(all) == [a, b])
        #expect(!TransactionFilter.default(currentMonth: nov).hasActiveFilters(currentMonth: nov))
        #expect(TransactionFilter(month: nil).apply(all).count == 3)
        #expect(TransactionFilter(month: nil).hasActiveFilters(currentMonth: nov))
        #expect(TransactionFilter(month: nil, categoryID: DefaultCategories.groceriesID).apply(all) == [a, c])
        #expect(TransactionFilter(month: nov, kind: .income).apply(all) == [b])
        #expect(TransactionFilter(month: nov, kind: .expense).apply(all) == [a])
        #expect(TransactionFilter(month: nil, searchText: "exito").apply(all) == [a])
        #expect(TransactionFilter(month: nil, searchText: "NOMINA").apply(all) == [b])
        #expect(TransactionFilter(month: nil, searchText: "calle-80").apply(all) == [a])
        #expect(TransactionFilter(month: nil, searchText: "zz").apply(all).isEmpty)
        #expect(TransactionSearch.matches(a, query: "  "))
    }

    @Test func merchantSuggestions() {
        let txs = [
            tx(1, .expense, bogota(2026, 11, 1), category: DefaultCategories.groceriesID, merchant: "Éxito"),
            tx(1, .expense, bogota(2026, 11, 3), category: DefaultCategories.homeID, merchant: "éxito"),
            tx(1, .expense, bogota(2026, 11, 2), category: DefaultCategories.groceriesID, merchant: "Almacenes Éxito"),
            tx(1, .expense, bogota(2026, 11, 2), category: DefaultCategories.restaurantsID, merchant: "Exótico Bar"),
            tx(1, .expense, bogota(2026, 11, 2), category: DefaultCategories.transportID, merchant: "Uber"),
        ]
        let s = MerchantSuggestions.suggestions(for: "ex", from: txs)
        #expect(s == [
            MerchantSuggestion(merchant: "éxito", categoryID: DefaultCategories.homeID),
            MerchantSuggestion(merchant: "Almacenes Éxito", categoryID: DefaultCategories.groceriesID),
            MerchantSuggestion(merchant: "Exótico Bar", categoryID: DefaultCategories.restaurantsID),
        ])
        #expect(MerchantSuggestions.suggestions(for: "exito", from: txs).map(\.merchant) == ["Almacenes Éxito"])
        #expect(MerchantSuggestions.suggestions(for: "", from: txs).isEmpty)
        #expect(MerchantSuggestions.suggestions(for: "e", from: txs, limit: 1).count == 1)
    }
}
