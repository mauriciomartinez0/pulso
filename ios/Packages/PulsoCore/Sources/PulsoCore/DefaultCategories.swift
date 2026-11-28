/// Default categories (es-CO) seeded on first launch.
///
/// IDs are stable strings and must never change: they are referenced by transactions,
/// budgets and sync. Names, symbols and colors may be restyled freely.
public enum DefaultCategories {
    public static let groceriesID: CategoryID = "default.mercado"
    public static let restaurantsID: CategoryID = "default.restaurantes"
    public static let transportID: CategoryID = "default.transporte"
    public static let homeID: CategoryID = "default.hogar"
    public static let utilitiesID: CategoryID = "default.servicios"
    public static let healthID: CategoryID = "default.salud"
    public static let entertainmentID: CategoryID = "default.entretenimiento"
    public static let shoppingID: CategoryID = "default.compras"
    public static let educationID: CategoryID = "default.educacion"
    public static let transfersID: CategoryID = "default.transferencias"
    /// Fallback for uncategorized transactions.
    public static let otherID: CategoryID = "default.otros"

    /// Category fills from the Phase 1 design spec (docs/design/SPEC.md §1.5). White glyphs sit on
    /// them in both appearances. Change colors only here.
    public enum Palette {
        public static let groceries = "#2E8540"
        public static let restaurants = "#D9480F"
        public static let transport = "#1C6DD0"
        public static let home = "#8B5E34"
        public static let utilities = "#B7791F"
        public static let health = "#D6336C"
        public static let entertainment = "#7048E8"
        public static let shopping = "#9C36B5"
        public static let education = "#0B7285"
        public static let transfers = "#7A828A"
        public static let other = "#6C757D"
        /// Extra swatch for custom categories only.
        public static let mint = "#099268"
    }

    /// All defaults in display order.
    public static let all: [SpendingCategory] = [
        make(groceriesID, "Mercado", "cart.fill", Palette.groceries, 0),
        make(restaurantsID, "Restaurantes", "fork.knife", Palette.restaurants, 1),
        make(transportID, "Transporte", "bus.fill", Palette.transport, 2),
        make(homeID, "Hogar", "house.fill", Palette.home, 3),
        make(utilitiesID, "Servicios", "bolt.fill", Palette.utilities, 4),
        make(healthID, "Salud", "cross.case.fill", Palette.health, 5),
        make(entertainmentID, "Entretenimiento", "popcorn.fill", Palette.entertainment, 6),
        make(shoppingID, "Compras", "bag.fill", Palette.shopping, 7),
        make(educationID, "Educación", "book.fill", Palette.education, 8),
        make(transfersID, "Transferencias", "arrow.left.arrow.right", Palette.transfers, 9),
        make(otherID, "Otros", "square.grid.2x2.fill", Palette.other, 10),
    ]

    public static func category(for id: CategoryID) -> SpendingCategory? {
        all.first { $0.id == id }
    }

    private static func make(_ id: CategoryID, _ name: String, _ symbol: String, _ color: String, _ order: Int) -> SpendingCategory {
        SpendingCategory(id: id, name: name, symbolName: symbol, colorHex: color, isDefault: true, isHidden: false, sortOrder: order)
    }
}
