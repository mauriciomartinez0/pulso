import Foundation
import Testing
@testable import PulsoCore

@Suite("Models and default categories")
struct ModelsTests {
    @Test func defaultCategoriesAreComplete() {
        let names = DefaultCategories.all.map(\.name)
        #expect(names == [
            "Mercado", "Restaurantes", "Transporte", "Hogar", "Servicios", "Salud",
            "Entretenimiento", "Compras", "Educación", "Transferencias", "Otros",
        ])
    }

    @Test func defaultIDsAreStableAndUnique() {
        let ids = DefaultCategories.all.map(\.id.rawValue)
        #expect(Set(ids).count == ids.count)
        // Changing these breaks seeding and sync: this test is intentionally strict.
        #expect(ids == [
            "default.mercado", "default.restaurantes", "default.transporte", "default.hogar",
            "default.servicios", "default.salud", "default.entretenimiento", "default.compras",
            "default.educacion", "default.transferencias", "default.otros",
        ])
        #expect(DefaultCategories.all.allSatisfy { $0.id.rawValue.allSatisfy(\.isASCII) })
    }

    @Test func defaultCategoryProperties() {
        for (index, category) in DefaultCategories.all.enumerated() {
            #expect(category.isDefault)
            #expect(!category.isHidden)
            #expect(category.sortOrder == index)
            #expect(!category.symbolName.isEmpty)
            #expect(Self.isHexColor(category.colorHex))
        }
        #expect(DefaultCategories.category(for: DefaultCategories.otherID)?.name == "Otros")
        #expect(DefaultCategories.category(for: "nope") == nil)
    }

    @Test func defaultCategoryStyleMatchesDesignSpec() {
        #expect(DefaultCategories.all.map(\.colorHex) == [
            "#2E8540", "#D9480F", "#1C6DD0", "#8B5E34", "#B7791F", "#D6336C",
            "#7048E8", "#9C36B5", "#0B7285", "#7A828A", "#6C757D",
        ])
        #expect(DefaultCategories.all.map(\.symbolName) == [
            "cart.fill", "fork.knife", "bus.fill", "house.fill", "bolt.fill", "cross.case.fill",
            "popcorn.fill", "bag.fill", "book.fill", "arrow.left.arrow.right", "square.grid.2x2.fill",
        ])
    }

    @Test func customCategoryIDsDoNotCollideWithDefaults() {
        let id = CategoryID.newCustom()
        #expect(!id.rawValue.hasPrefix("default."))
        #expect(id.rawValue == id.rawValue.lowercased())
    }

    @Test func categoryIDEncodesAsPlainString() throws {
        let data = try JSONEncoder().encode(DefaultCategories.groceriesID)
        #expect(String(decoding: data, as: UTF8.self) == "\"default.mercado\"")
        #expect(try JSONDecoder().decode(CategoryID.self, from: data) == DefaultCategories.groceriesID)
    }

    @Test func transactionDefaultsAndCodable() throws {
        let date = bogota(2026, 11, 28)
        let t = Transaction(amount: cop(45_900), date: date)
        #expect(t.kind == .expense)
        #expect(t.source == .manual)
        #expect(t.status == .confirmed)
        #expect(t.categoryID == DefaultCategories.otherID)
        #expect(t.createdAt == date && t.updatedAt == date)
        #expect(t.rawTextEncrypted == nil && t.cardLast4 == nil)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let full = Transaction(
            amount: cop(1), kind: .income, date: date, merchant: "Éxito", note: "n",
            categoryID: DefaultCategories.groceriesID, source: .message, status: .needsReview,
            cardLast4: "1234", rawTextEncrypted: Data([1, 2, 3]), createdAt: date, updatedAt: date.addingTimeInterval(5)
        )
        #expect(try decoder.decode(Transaction.self, from: encoder.encode(full)) == full)
    }

    @Test func enumRawValuesAreStable() {
        #expect(TransactionKind.allCases.map(\.rawValue) == ["expense", "income"])
        #expect(TransactionSource.allCases.map(\.rawValue) == ["manual", "message", "wallet", "share", "email", "statement"])
        #expect(TransactionStatus.allCases.map(\.rawValue) == ["confirmed", "needsReview"])
    }

    @Test func budgetCodable() throws {
        let budget = Budget(categoryID: DefaultCategories.groceriesID, monthlyLimit: cop(800_000), startMonth: month(2026, 11))
        #expect(try JSONDecoder().decode(Budget.self, from: JSONEncoder().encode(budget)) == budget)
    }

    static func isHexColor(_ s: String) -> Bool {
        s.count == 7 && s.first == "#" && s.dropFirst().allSatisfy(\.isHexDigit)
    }
}
