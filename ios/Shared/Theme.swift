import PulsoCore
import SwiftUI

/// Design tokens (docs/design/SPEC.md §1). Views never hardcode colors, fonts or spacing.
enum Theme {
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    enum Radius {
        static let card: CGFloat = 12
        static let sheetControl: CGFloat = 10
        static let bar: CGFloat = 4
    }

    enum Size {
        static let iconRow: CGFloat = 32
        static let iconChip: CGFloat = 22
        static let iconEditor: CGFloat = 44
        static let minTarget: CGFloat = 44
        static let fab: CGFloat = 56
        static let barHeight: CGFloat = 8
        /// Bottom inset that keeps the last row clear of the floating "+" button.
        static let fabClearance: CGFloat = 72
    }

    // MARK: Colors (asset catalog Theme.xcassets: Any / Dark / High Contrast)

    static let accent = Color.accentColor
    static let onAccent = Color("OnAccent")
    static let income = Color("Income")
    static let overBudget = Color("OverBudget")
    static let needsReview = Color("NeedsReview")
    static let warning = Color("NeedsReview")
    static let screenBackground = Color(uiColor: .systemGroupedBackground)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)

    /// A category fill from "#RRGGBB" (same in light and dark; the white glyph carries the meaning).
    static func categoryColor(hex: String) -> Color {
        var text = hex
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return Color.gray }
        return Color(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }

    // MARK: Typography

    enum Fonts {
        static let moneyHero = Font.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit()
        static let moneyLarge = Font.system(.title2, design: .rounded, weight: .semibold).monospacedDigit()
        static let moneyRow = Font.body.weight(.semibold).monospacedDigit()
        static let moneyCaption = Font.subheadline.monospacedDigit()
    }
}

/// An amount with its sign, color and spoken VoiceOver label (design spec §2, §6).
struct MoneyText: View {
    enum Kind {
        case expense, income, neutral, overBudget
    }

    enum Style {
        case hero, large, row, caption

        var font: Font {
            switch self {
            case .hero: Theme.Fonts.moneyHero
            case .large: Theme.Fonts.moneyLarge
            case .row: Theme.Fonts.moneyRow
            case .caption: Theme.Fonts.moneyCaption
            }
        }
    }

    let amount: Money
    var kind: Kind = .neutral
    var style: Style = .row
    /// Widgets only (§2.3).
    var compact = false

    var body: some View {
        Text(verbatim: Self.text(amount, kind: kind, compact: compact))
            .font(style.font)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel(Text(verbatim: Self.spoken(amount, kind: kind)))
    }

    private var color: Color {
        switch kind {
        case .expense, .neutral: Color.primary
        case .income: Theme.income
        case .overBudget: Theme.overBudget
        }
    }

    /// "$45.900", "+$1.200.000" (income), "−$12.000" (negative totals use U+2212).
    static func text(_ amount: Money, kind: Kind = .neutral, compact: Bool = false) -> String {
        var text = compact ? MoneyFormatter.compactString(amount) : MoneyFormatter.string(amount)
        if text.hasPrefix("-") { text = "\u{2212}" + text.dropFirst() }
        return kind == .income ? "+" + text : text
    }

    /// "45.900 pesos"; income: "Ingreso, 1.200.000 pesos".
    static func spoken(_ amount: Money, kind: Kind = .neutral) -> String {
        let spoken = MoneyFormatter.spokenString(amount)
        return kind == .income ? String(localized: "Ingreso, \(spoken)") : spoken
    }
}

/// A white SF Symbol on a filled circle. Decorative: the parent supplies the label.
struct CategoryIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = Theme.Size.iconRow

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

extension CategoryIcon {
    init(_ category: SpendingCategory, size: CGFloat = Theme.Size.iconRow) {
        self.init(symbol: category.symbolName, color: Theme.categoryColor(hex: category.colorHex), size: size)
    }
}

/// Progress bar with a capsule track (design spec §6 BudgetProgressRow).
struct ProgressBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = Theme.Size.barHeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(uiColor: .systemFill))
                Capsule()
                    .fill(color)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: fraction)
        .accessibilityHidden(true)
    }
}
