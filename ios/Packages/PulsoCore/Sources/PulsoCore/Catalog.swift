import Foundation

// MARK: - Category style options (design spec §1.5, §4.5)

/// A color the category editor offers, with its VoiceOver name.
public struct CategorySwatch: Sendable, Hashable, Identifiable {
    public let hex: String
    public let name: String
    public var id: String { hex }
}

/// An SF Symbol the category editor offers, with its VoiceOver name.
public struct CategorySymbolOption: Sendable, Hashable, Identifiable {
    public let symbolName: String
    public let name: String
    public var id: String { symbolName }
}

public enum CategoryStyleOptions {
    /// The 11 default fills plus mint. Pure red is excluded: it means "over budget".
    public static let swatches: [CategorySwatch] = [
        .init(hex: DefaultCategories.Palette.groceries, name: "Verde"),
        .init(hex: DefaultCategories.Palette.restaurants, name: "Naranja"),
        .init(hex: DefaultCategories.Palette.transport, name: "Azul"),
        .init(hex: DefaultCategories.Palette.home, name: "Café"),
        .init(hex: DefaultCategories.Palette.utilities, name: "Mostaza"),
        .init(hex: DefaultCategories.Palette.health, name: "Rosado"),
        .init(hex: DefaultCategories.Palette.entertainment, name: "Violeta"),
        .init(hex: DefaultCategories.Palette.shopping, name: "Morado"),
        .init(hex: DefaultCategories.Palette.education, name: "Azul petróleo"),
        .init(hex: DefaultCategories.Palette.transfers, name: "Gris"),
        .init(hex: DefaultCategories.Palette.other, name: "Gris oscuro"),
        .init(hex: DefaultCategories.Palette.mint, name: "Verde menta"),
    ]

    public static let symbols: [CategorySymbolOption] = [
        .init(symbolName: "cart.fill", name: "Carrito"),
        .init(symbolName: "fork.knife", name: "Cubiertos"),
        .init(symbolName: "bus.fill", name: "Bus"),
        .init(symbolName: "house.fill", name: "Casa"),
        .init(symbolName: "bolt.fill", name: "Rayo"),
        .init(symbolName: "cross.case.fill", name: "Botiquín"),
        .init(symbolName: "popcorn.fill", name: "Crispetas"),
        .init(symbolName: "bag.fill", name: "Bolsa"),
        .init(symbolName: "book.fill", name: "Libro"),
        .init(symbolName: "arrow.left.arrow.right", name: "Flechas"),
        .init(symbolName: "square.grid.2x2.fill", name: "Cuadrícula"),
        .init(symbolName: "car.fill", name: "Carro"),
        .init(symbolName: "fuelpump.fill", name: "Gasolina"),
        .init(symbolName: "airplane", name: "Avión"),
        .init(symbolName: "gift.fill", name: "Regalo"),
        .init(symbolName: "pawprint.fill", name: "Huella"),
        .init(symbolName: "figure.run", name: "Persona corriendo"),
        .init(symbolName: "tshirt.fill", name: "Camiseta"),
        .init(symbolName: "wifi", name: "Wifi"),
        .init(symbolName: "phone.fill", name: "Teléfono"),
        .init(symbolName: "creditcard.fill", name: "Tarjeta"),
        .init(symbolName: "banknote.fill", name: "Billete"),
        .init(symbolName: "heart.fill", name: "Corazón"),
        .init(symbolName: "gamecontroller.fill", name: "Control de videojuegos"),
        .init(symbolName: "cup.and.saucer.fill", name: "Taza"),
        .init(symbolName: "wrench.and.screwdriver.fill", name: "Herramientas"),
        .init(symbolName: "graduationcap.fill", name: "Birrete"),
        .init(symbolName: "stethoscope", name: "Estetoscopio"),
        .init(symbolName: "building.columns.fill", name: "Banco"),
    ]

    public static func swatchName(forHex hex: String) -> String? {
        swatches.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }?.name
    }

    public static func symbolName(for symbol: String) -> String? {
        symbols.first { $0.symbolName == symbol }?.name
    }
}

// MARK: - Category ordering and validation

public enum CategoryOrdering {
    /// User order: `sortOrder`, then ID.
    public static func sorted(_ categories: some Sequence<SpendingCategory>) -> [SpendingCategory] {
        categories.sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.id < $1.id }
    }

    /// Entry sheet chip order (design spec §4.3): last used first, then by number of uses in the
    /// last `windowDays` days, then user order. Hidden categories are excluded.
    public static func chipOrder(
        _ categories: some Sequence<SpendingCategory>,
        transactions: some Sequence<Transaction>,
        lastUsed: CategoryID?,
        now: Date,
        windowDays: Int = 90
    ) -> [SpendingCategory] {
        let since = now.addingTimeInterval(-Double(windowDays) * 86_400)
        var uses: [CategoryID: Int] = [:]
        for t in transactions where t.date >= since && t.date <= now.addingTimeInterval(86_400) {
            uses[t.categoryID, default: 0] += 1
        }
        let visible = sorted(categories.filter { !$0.isHidden })
        let position = Dictionary(uniqueKeysWithValues: visible.enumerated().map { ($1.id, $0) })
        return visible.sorted { a, b in
            if (a.id == lastUsed) != (b.id == lastUsed) { return a.id == lastUsed }
            let ua = uses[a.id] ?? 0
            let ub = uses[b.id] ?? 0
            if ua != ub { return ua > ub }
            return position[a.id]! < position[b.id]!
        }
    }

    /// The category to preselect: `lastUsed` if it is still visible, else the first visible in user order
    /// ("Mercado" on first launch), else Otros.
    public static func preselected(_ categories: some Sequence<SpendingCategory>, lastUsed: CategoryID?) -> CategoryID {
        let visible = sorted(categories.filter { !$0.isHidden })
        if let lastUsed, visible.contains(where: { $0.id == lastUsed }) { return lastUsed }
        return visible.first?.id ?? DefaultCategories.otherID
    }
}

public enum CategoryNameIssue: String, Sendable, Hashable, CaseIterable {
    case empty
    case tooLong
    case duplicate
}

public enum CategoryNameValidation {
    public static let maxLength = 24

    /// Checks a category name after trimming. Duplicates compare case-, accent- and punctuation-insensitively
    /// against every other category (hidden ones included).
    public static func validate(
        _ name: String,
        among categories: some Sequence<SpendingCategory>,
        excluding id: CategoryID?
    ) -> CategoryNameIssue? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard trimmed.count <= maxLength else { return .tooLong }
        let key = Dedupe.normalizeMerchant(trimmed) ?? trimmed.lowercased()
        for other in categories where other.id != id {
            if (Dedupe.normalizeMerchant(other.name) ?? other.name.lowercased()) == key { return .duplicate }
        }
        return nil
    }
}

// MARK: - Filtering, search and suggestions

/// Movimientos filters (design spec §4.2.1).
public struct TransactionFilter: Sendable, Hashable {
    public enum KindFilter: String, Sendable, Hashable, CaseIterable {
        case all, expense, income
    }

    /// `nil` = all months.
    public var month: Month?
    /// `nil` = all categories.
    public var categoryID: CategoryID?
    public var kind: KindFilter
    public var searchText: String

    public init(month: Month?, categoryID: CategoryID? = nil, kind: KindFilter = .all, searchText: String = "") {
        self.month = month
        self.categoryID = categoryID
        self.kind = kind
        self.searchText = searchText
    }

    /// The default filter: current month, all categories, all kinds, no search.
    public static func `default`(currentMonth: Month) -> TransactionFilter {
        TransactionFilter(month: currentMonth)
    }

    /// True when month, category or kind differ from the default (search is not a filter).
    public func hasActiveFilters(currentMonth: Month) -> Bool {
        month != currentMonth || categoryID != nil || kind != .all
    }

    public func matches(_ t: Transaction, timeZone: TimeZone = .bogota) -> Bool {
        if let month, !month.contains(t.date, timeZone: timeZone) { return false }
        if let categoryID, t.categoryID != categoryID { return false }
        switch kind {
        case .all: break
        case .expense: if t.kind != .expense { return false }
        case .income: if t.kind != .income { return false }
        }
        return TransactionSearch.matches(t, query: searchText)
    }

    public func apply(_ transactions: some Sequence<Transaction>, timeZone: TimeZone = .bogota) -> [Transaction] {
        transactions.filter { matches($0, timeZone: timeZone) }
    }
}

public enum TransactionSearch {
    /// Case-, accent- and punctuation-insensitive substring match on merchant and note
    /// ("exito" finds "Éxito"). An empty query matches everything.
    public static func matches(_ t: Transaction, query: String) -> Bool {
        guard let q = Dedupe.normalizeMerchant(query) else { return true }
        if let merchant = t.merchant.flatMap(Dedupe.normalizeMerchant), merchant.contains(q) { return true }
        if let note = t.note.flatMap(Dedupe.normalizeMerchant), note.contains(q) { return true }
        return false
    }
}

public struct MerchantSuggestion: Sendable, Hashable {
    /// As the user last wrote it.
    public let merchant: String
    /// Category of the most recent transaction with this merchant.
    public let categoryID: CategoryID
}

public enum MerchantSuggestions {
    /// Up to `limit` previously used merchants whose normalized name, or one of its words, starts with
    /// the query; most recently used first. Exact matches of the query are left out.
    public static func suggestions(
        for query: String,
        from transactions: some Sequence<Transaction>,
        limit: Int = 3
    ) -> [MerchantSuggestion] {
        guard limit > 0, let q = Dedupe.normalizeMerchant(query) else { return [] }
        let ordered = transactions.sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
        var seen = Set<String>()
        var result: [MerchantSuggestion] = []
        for t in ordered {
            guard let merchant = t.merchant, let key = Dedupe.normalizeMerchant(merchant) else { continue }
            guard seen.insert(key).inserted else { continue }
            guard key != q, key.hasPrefix(q) || key.contains(" " + q) else { continue }
            result.append(MerchantSuggestion(merchant: merchant, categoryID: t.categoryID))
            if result.count == limit { break }
        }
        return result
    }
}
