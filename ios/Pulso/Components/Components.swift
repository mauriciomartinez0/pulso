import PulsoCore
import SwiftUI

// Reusable components from the design spec §6. They take plain values, never SwiftData models.

// MARK: - CategoryChip

struct CategoryChip: View {
    let name: String
    let symbol: String
    let color: Color
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Theme.Space.s) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                }
                CategoryIcon(symbol: symbol, color: color, size: Theme.Size.iconChip)
                Text(verbatim: name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: Theme.Size.minTarget)
            .foregroundStyle(isSelected ? Theme.onAccent : Color.primary)
            .background(
                Capsule().fill(isSelected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Categoría \(name)"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - TransactionRow

struct TransactionRow: View {
    enum Style {
        case full, compact
    }

    let merchant: String?
    let categoryName: String
    let symbol: String
    let color: Color
    let amount: Money
    let isIncome: Bool
    let date: Date
    var note: String? = nil
    var needsReview = false
    /// Where an imported movement came from ("Nequi").
    var sourceName: String? = nil
    var style: Style = .full
    var now: Date = .now

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack(spacing: Theme.Space.m) {
                        CategoryIcon(symbol: symbol, color: color)
                        titleBlock
                    }
                    MoneyText(amount: amount, kind: isIncome ? .income : .expense, style: .row)
                    timeText
                }
            } else {
                HStack(spacing: Theme.Space.m) {
                    CategoryIcon(symbol: symbol, color: color)
                    titleBlock
                    Spacer(minLength: Theme.Space.s)
                    VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                        MoneyText(amount: amount, kind: isIncome ? .income : .expense, style: .row)
                        timeText
                    }
                }
            }
        }
        .frame(minHeight: Theme.Size.minTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    private var title: String { merchant ?? categoryName }

    private var subtitle: String {
        let base: String? = merchant == nil ? nil : categoryName
        let parts = [base, note].compactMap { $0 }
        return parts.isEmpty ? "" : parts.joined(separator: " · ")
    }

    private var timeLabel: String {
        style == .full ? SpanishDates.time(date) : SpanishDates.relativeShort(date, now: now)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(verbatim: title)
                .font(.headline)
                .lineLimit(1)
            if needsReview || sourceName != nil || !subtitle.isEmpty {
                HStack(spacing: Theme.Space.xs) {
                    if needsReview {
                        Image(systemName: "questionmark.circle.fill")
                            .foregroundStyle(Theme.needsReview)
                        Text("Por revisar")
                            .foregroundStyle(Theme.needsReview)
                    }
                    if let sourceName {
                        SourceBadge(name: sourceName)
                            .layoutPriority(1)
                    }
                    if !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
            }
        }
    }

    private var timeText: some View {
        Text(verbatim: timeLabel)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    /// "Éxito, Mercado, 45.900 pesos, 2:15 p. m." / "Ingreso, Nómina, 1.200.000 pesos, Ayer".
    private var accessibilityText: String {
        var parts: [String] = []
        if isIncome { parts.append(String(localized: "Ingreso")) }
        parts.append(title)
        if merchant != nil { parts.append(categoryName) }
        if let note { parts.append(note) }
        if let sourceName { parts.append(sourceName) }
        if needsReview { parts.append(String(localized: "Por revisar")) }
        parts.append(MoneyFormatter.spokenString(amount))
        parts.append(timeLabel)
        return parts.joined(separator: ", ")
    }
}

extension TransactionRow {
    init(_ t: CoreTransaction, category: SpendingCategory, style: Style = .full, now: Date = .now) {
        self.init(
            merchant: t.merchant,
            categoryName: category.name,
            symbol: category.symbolName,
            color: Theme.categoryColor(hex: category.colorHex),
            amount: t.amount,
            isIncome: t.kind == .income,
            date: t.date,
            note: t.note,
            needsReview: t.status == .needsReview,
            sourceName: SourceBadge.name(for: t.source),
            style: style,
            now: now
        )
    }
}

/// Small "Nequi" capsule on movements imported from the bank's emails.
struct SourceBadge: View {
    let name: String

    var body: some View {
        Text(verbatim: name)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, Theme.Space.xxs)
            .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
            .lineLimit(1)
    }

    /// `nil` for movements that show no badge.
    static func name(for source: TransactionSource) -> String? {
        source == .email ? "Nequi" : nil
    }
}

// MARK: - BudgetProgressRow

struct BudgetProgressRow: View {
    enum Style {
        case compact, standard, prominent
    }

    let title: String
    var symbol: String? = nil
    var color: Color? = nil
    let spent: Money
    let limit: Money
    var isPastMonth = false
    var style: Style = .standard
    /// Appends " de {limit}" to the remaining line (Inicio "Total del mes").
    var showsLimitInStatus = false

    private var progress: BudgetProgress { BudgetProgress(spent: spent, limit: limit) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.m) {
                if let symbol, let color {
                    CategoryIcon(symbol: symbol, color: color)
                }
                Text(verbatim: title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                if style != .prominent {
                    MoneyText(amount: spent, kind: .neutral, style: .row)
                }
            }
            if style == .prominent {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    MoneyText(amount: spent, kind: .neutral, style: .large)
                    Text("de \(MoneyText.text(limit))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: Theme.Space.s) {
                ProgressBar(fraction: progress.barFraction, color: barColor)
                Text(verbatim: "\(progress.percent) %")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(progress.level == .over ? Theme.overBudget : Color.secondary)
            }
            statusLine
        }
        .padding(.vertical, style == .compact ? 0 : Theme.Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityValue(Text("\(progress.percent) por ciento"))
    }

    private var barColor: Color {
        switch progress.level {
        case .normal: Theme.accent
        case .warning: Theme.warning
        case .over: Theme.overBudget
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        if progress.isOver {
            Label {
                Text("Te pasaste por \(MoneyText.text(progress.overBy))")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(Theme.Fonts.moneyCaption)
            .foregroundStyle(Theme.overBudget)
        } else {
            HStack(spacing: Theme.Space.xs) {
                if progress.level == .warning {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(Theme.warning)
                }
                remainingText
                    .font(Theme.Fonts.moneyCaption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var remainingText: Text {
        let remaining = MoneyText.text(progress.remaining)
        if isPastMonth { return Text("Sobraron \(remaining)") }
        if showsLimitInStatus { return Text("Quedan \(remaining) de \(MoneyText.text(limit))") }
        return Text("Quedan \(remaining)")
    }

    /// "Mercado. Gastado 245.900 pesos de 300.000 pesos, 82 por ciento. Quedan 54.100 pesos."
    private var accessibilityText: String {
        let spentText = MoneyFormatter.spokenString(spent)
        let limitText = MoneyFormatter.spokenString(limit)
        var text = String(localized: "\(title). Gastado \(spentText) de \(limitText), \(progress.percent) por ciento.")
        if progress.isOver {
            text += " " + String(localized: "Te pasaste por \(MoneyFormatter.spokenString(progress.overBy)).")
        } else if isPastMonth {
            text += " " + String(localized: "Sobraron \(MoneyFormatter.spokenString(progress.remaining)).")
        } else {
            text += " " + String(localized: "Quedan \(MoneyFormatter.spokenString(progress.remaining)).")
        }
        return text
    }
}

// MARK: - EmptyState

struct EmptyState: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var actionTitle: LocalizedStringKey? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title).font(.title3.bold())
            } icon: {
                Image(systemName: symbol)
                    .font(.system(size: 48))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

/// Shared error view (design spec §4 "Error").
struct LoadErrorView: View {
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No pudimos cargar tus datos", systemImage: "exclamationmark.triangle")
        } description: {
            Text("Intenta de nuevo. Tus datos siguen guardados en este iPhone.")
        } actions: {
            Button("Reintentar", action: retry)
        }
    }
}

// MARK: - FloatingAddButton

struct FloatingAddButton: View {
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: Theme.Size.fab, height: Theme.Size.fab)
                .background(Circle().fill(Theme.accent))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.15), radius: 4, x: 0, y: 2)
        .accessibilityLabel("Agregar movimiento")
        .accessibilityHint("Registra un gasto o ingreso manual")
        .padding(.trailing, Theme.Space.l)
        .padding(.bottom, Theme.Space.l)
    }
}

// MARK: - Toast

struct ToastView: View {
    let item: ToastCenter.Item
    let onAction: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            if let systemImage = item.systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(Theme.overBudget)
                    .accessibilityHidden(true)
            }
            Text(verbatim: item.message)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle = item.actionTitle {
                Button(action: onAction) {
                    Text(verbatim: actionTitle)
                        .font(.subheadline.bold())
                        .frame(minWidth: Theme.Size.minTarget, minHeight: Theme.Size.minTarget)
                }
                .buttonStyle(.borderless)
                .tint(Theme.accent)
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.xs)
        .frame(minHeight: Theme.Size.minTarget + Theme.Space.s)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.cardBackground)
            } else {
                RoundedRectangle(cornerRadius: Theme.Radius.card).fill(.regularMaterial)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Shows the current toast at the bottom of a tab's content (above the tab bar).
struct ToastHost: ViewModifier {
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let item = toasts.current {
                    ToastView(item: item) { toasts.performAction() }
                        .padding(.horizontal, Theme.Space.l)
                        .padding(.bottom, Theme.Space.s)
                        .gesture(
                            DragGesture(minimumDistance: 10).onEnded { value in
                                if value.translation.height > 20 { toasts.dismiss() }
                            }
                        )
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .id(item.id)
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.2), value: toasts.current?.id)
    }
}

extension View {
    func toastHost() -> some View { modifier(ToastHost()) }
}

// MARK: - Card container (Inicio)

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            content
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.cardBackground))
    }
}
