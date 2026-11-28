import PulsoCore
import SwiftData
import SwiftUI
import WidgetKit

/// "Gastado este mes" (design spec §7).
struct MonthSpendEntry: TimelineEntry {
    struct TopCategory: Hashable {
        let name: String
        let symbolName: String
        let colorHex: String
        let spent: Money
    }

    let date: Date
    let spent: Money
    let comparison: MonthToDateComparison?
    let budget: BudgetProgress?
    let top: [TopCategory]
    let hasMonthData: Bool
    /// The store could not be opened: no amounts are shown.
    var isUnavailable = false

    static func unavailable(date: Date) -> MonthSpendEntry {
        MonthSpendEntry(
            date: date, spent: .zero(), comparison: nil, budget: nil, top: [], hasMonthData: false, isUnavailable: true
        )
    }

    static func sample(date: Date = .now) -> MonthSpendEntry {
        MonthSpendEntry(
            date: date,
            spent: Money(minorUnits: 845_900_00),
            comparison: nil,
            budget: BudgetProgress(spent: Money(minorUnits: 845_900_00), limit: Money(minorUnits: 1_200_000_00)),
            top: DefaultCategories.all.prefix(3).enumerated().map { index, category in
                TopCategory(
                    name: category.name,
                    symbolName: category.symbolName,
                    colorHex: category.colorHex,
                    spent: Money(minorUnits: Int64(300_000_00 - index * 80_000_00))
                )
            },
            hasMonthData: true
        )
    }
}

struct MonthSpendProvider: TimelineProvider {
    func placeholder(in context: Context) -> MonthSpendEntry {
        .sample()
    }

    func getSnapshot(in context: Context, completion: @escaping (MonthSpendEntry) -> Void) {
        completion(context.isPreview ? .sample() : Self.load(now: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MonthSpendEntry>) -> Void) {
        let now = Date.now
        let entry = Self.load(now: now)
        // Refresh at the next local midnight; the app also reloads after every save.
        let nextMidnight = CalendarDay(containing: now).adding(days: 1).start()
        let refresh = entry.isUnavailable ? min(now.addingTimeInterval(15 * 60), nextMidnight) : nextMidnight
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }

    static func load(now: Date) -> MonthSpendEntry {
        // A fresh container per load: the app may have replaced the store files ("Borrar todos los datos").
        guard SharedStore.storeExists, let container = try? SharedStore.makeContainer() else { return .unavailable(date: now) }
        let context = ModelContext(container)
        let month = Month(containing: now)
        let since = month.previous.range().lowerBound
        let transactions = (try? context.fetch(FetchDescriptor<TransactionRecord>(
            predicate: #Predicate { $0.deletedAt == nil && $0.date >= since }
        )))?.map(\.value) ?? []
        let categories = CategoryLookup(((try? context.fetch(FetchDescriptor<CategoryRecord>())) ?? []).map(\.value))
        let budgets = ((try? context.fetch(FetchDescriptor<BudgetRecord>(predicate: RecordQueries.activeBudgets))) ?? [])
            .compactMap(\.value)

        let comparison = Analytics.monthToDate(transactions, now: now)
        let spent = Analytics.totals(transactions, in: month).spent
        let statuses = Analytics.budgetStatuses(budgets: budgets, transactions: transactions, in: month)
        let top = Analytics.topCategories(transactions, in: month, count: 3).map { item in
            let category = categories[item.categoryID]
            return MonthSpendEntry.TopCategory(
                name: category.name,
                symbolName: category.symbolName,
                colorHex: category.colorHex,
                spent: item.spent
            )
        }
        return MonthSpendEntry(
            date: now,
            spent: spent,
            comparison: comparison.hasPreviousMonthData ? comparison : nil,
            budget: statuses.isEmpty ? nil : Analytics.budgetTotal(statuses),
            top: top,
            hasMonthData: transactions.contains { month.contains($0.date) }
        )
    }
}

struct MonthSpendWidgetView: View {
    let entry: MonthSpendEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if entry.isUnavailable {
                unavailable
            } else if family == .systemMedium {
                HStack(alignment: .top, spacing: Theme.Space.l) {
                    summary(maxCharacters: 12)
                    categories
                }
            } else {
                summary(maxCharacters: 9)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(URL(string: "pulso://inicio"))
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text("Abre Pulso para ver tus datos")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func summary(maxCharacters: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(verbatim: "Pulso")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text("Gastado este mes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: MoneyFormatter.widgetString(entry.spent, maxCharacters: maxCharacters))
                    .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .widgetAccentable()
                    .privacySensitive()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Gastado este mes, \(MoneyFormatter.spokenString(entry.spent))"))
            .privacySensitive()
            footer
                .privacySensitive()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var footer: some View {
        if !entry.hasMonthData {
            Text("Toca + en Pulso para empezar")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        } else if let budget = entry.budget {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                ProgressBar(fraction: budget.barFraction, color: barColor(budget), height: 6)
                if budget.isOver {
                    Label("Te pasaste", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.overBudget)
                } else {
                    Text("Quedan \(MoneyFormatter.widgetString(budget.remaining, maxCharacters: 9))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } else if let comparison = entry.comparison {
            let previous = SpanishDates.shortMonthName(comparison.month.previous.month) + "."
            let difference = MoneyFormatter.widgetString(comparison.difference, maxCharacters: 9)
            HStack(spacing: Theme.Space.xxs) {
                switch comparison.direction {
                case .more:
                    Image(systemName: "arrow.up.right")
                    Text("\(difference) vs. \(previous)")
                case .less:
                    Image(systemName: "arrow.down.right")
                    Text("\(difference) vs. \(previous)")
                case .same:
                    Text("Igual que el mes pasado")
                }
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    private func barColor(_ budget: BudgetProgress) -> Color {
        switch budget.level {
        case .normal: Theme.accent
        case .warning: Theme.warning
        case .over: Theme.overBudget
        }
    }

    private var categories: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Por categoría")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(entry.top, id: \.self) { item in
                HStack(spacing: Theme.Space.s) {
                    CategoryIcon(symbol: item.symbolName, color: Theme.categoryColor(hex: item.colorHex), size: 20)
                    Text(verbatim: item.name)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer(minLength: Theme.Space.xs)
                    Text(verbatim: MoneyFormatter.widgetString(item.spent, maxCharacters: 8))
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                        .privacySensitive()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(item.name), \(MoneyFormatter.spokenString(item.spent))"))
                .privacySensitive()
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Link(destination: URL(string: "pulso://nuevo")!) {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: Theme.Size.minTarget, height: Theme.Size.minTarget)
                        .background(Circle().fill(Theme.accent))
                }
                .accessibilityLabel("Agregar movimiento")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct MonthSpendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoMonthSpendWidget", provider: MonthSpendProvider()) { entry in
            MonthSpendWidgetView(entry: entry)
        }
        .configurationDisplayName("Gastado este mes")
        .description("Cuánto llevas gastado en el mes y en qué.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct PulsoWidgetBundle: WidgetBundle {
    var body: some Widget {
        MonthSpendWidget()
    }
}
