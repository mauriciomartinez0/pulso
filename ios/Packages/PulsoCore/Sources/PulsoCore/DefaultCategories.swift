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

    /// PLACEHOLDER colors. The UI design spec owns the final values: change them only here.
    public enum Palette {
        public static let groceries = "#2E9E5B"
        public static let restaurants = "#E8743B"
        public static let transport = "#3B7DD8"
        public static let home = "#8E6C4A"
        public static let utilities = "#F2B632"
        public static let health = "#D64550"
        public static let entertainment = "#9B59B6"
        public static let shopping = "#E05297"
        public static let education = "#1F8A99"
        public static let transfers = "#5D6D7E"
        public static let other = "#95A5A6"
    }

    /// All defaults in display order.
    public static let all: [SpendingCategory] = [
        make(groceriesID, "Mercado", "cart.fill", Palette.groceries, 0),
        make(restaurantsID, "Restaurantes", "fork.knife", Palette.restaurants, 1),
        make(transportID, "Transporte", "car.fill", Palette.transport, 2),
        make(homeID, "Hogar", "house.fill", Palette.home, 3),
        make(utilitiesID, "Servicios", "bolt.fill", Palette.utilities, 4),
        make(healthID, "Salud", "cross.case.fill", Palette.health, 5),
        make(entertainmentID, "Entretenimiento", "theatermasks.fill", Palette.entertainment, 6),
        make(shoppingID, "Compras", "bag.fill", Palette.shopping, 7),
        make(educationID, "Educación", "graduationcap.fill", Palette.education, 8),
        make(transfersID, "Transferencias", "arrow.left.arrow.right", Palette.transfers, 9),
        make(otherID, "Otros", "ellipsis.circle.fill", Palette.other, 10),
    ]

    public static func category(for id: CategoryID) -> SpendingCategory? {
        all.first { $0.id == id }
    }

    private static func make(_ id: CategoryID, _ name: String, _ symbol: String, _ color: String, _ order: Int) -> SpendingCategory {
        SpendingCategory(id: id, name: name, symbolName: symbol, colorHex: color, isDefault: true, isHidden: false, sortOrder: order)
    }
}
