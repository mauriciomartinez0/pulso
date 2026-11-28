import Combine
import PulsoCore
import SwiftData
import SwiftUI

/// Inicio (design spec §4.1).
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(filter: RecordQueries.activeTransactions, sort: \TransactionRecord.date, order: .reverse)
    private var records: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgetRecords: [BudgetRecord]
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    /// Counted with `fetchCount` instead of a `@Query` so the badge never loads the rows.
    @State private var pendingCount = 0

    @State private var selectedRecord: TransactionRecord?
    @State private var isCreatingBudget = false
    @State private var isReviewPresented = false

    var body: some View {
        let now = Date.now
        let transactions = records.map(\.value)
        let categories = CategoryLookup(categoryRecords.map(\.value))
        let month = Month(containing: now)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    hero(transactions: transactions, now: now)
                    if transactions.isEmpty {
                        Card {
                            EmptyState(
                                symbol: "sparkles",
                                title: "Empieza registrando un gasto",
                                message: "Toca + para agregar tu primer movimiento. Pronto podrás registrarlos automáticamente desde los mensajes de tu banco.",
                                actionTitle: "Agregar gasto",
                                action: { app.isEntryPresented = true }
                            )
                        }
                    } else {
                        budgetsCard(transactions: transactions, categories: categories, month: month)
                        topCategoriesCard(transactions: transactions, categories: categories, month: month)
                        recentCard(records: Array(records.prefix(5)), categories: categories, now: now)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Size.fabClearance)
            }
            .background(Theme.screenBackground)
            .navigationTitle("Inicio")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    reviewBadge(count: pendingCount + transactions.filter { $0.status == .needsReview }.count)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if toasts.current == nil {
                    FloatingAddButton { app.isEntryPresented = true }
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.easeInOut(duration: 0.15), value: toasts.current == nil)
            .toastHost()
            .sheet(item: $selectedRecord) { record in
                TransactionDetailSheet(record: record)
            }
            .sheet(isPresented: $isCreatingBudget) {
                BudgetEditorSheet(mode: .create(nil))
            }
            .sheet(isPresented: $isReviewPresented, onDismiss: refreshPendingCount) {
                ReviewQueueSheet()
            }
            .onAppear(perform: refreshPendingCount)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshPendingCount() }
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in
                refreshPendingCount()
            }
        }
    }

    private func refreshPendingCount() {
        pendingCount = (try? context.fetchCount(FetchDescriptor<PendingMessage>())) ?? 0
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(transactions: [CoreTransaction], now: Date) -> some View {
        let comparison = Analytics.monthToDate(transactions, now: now)
        let totals = Analytics.totals(transactions, in: comparison.month)
        let monthName = SpanishDates.monthName(comparison.month.month)

        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text("Gastado en \(monthName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            MoneyText(amount: totals.spent, kind: .neutral, style: .hero)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: totals.spent)
            if !transactions.isEmpty {
                deltaLine(comparison, spentThisMonth: totals.spent)
                    .font(Theme.Fonts.moneyCaption)
                    .foregroundStyle(.secondary)
            }
            if totals.income.isPositive {
                HStack(spacing: Theme.Space.xs) {
                    Text("Ingresos:")
                    MoneyText(amount: totals.income, kind: .income, style: .caption)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: heroAccessibility(comparison, totals: totals, monthName: monthName, hasData: !transactions.isEmpty)))
    }

    @ViewBuilder
    private func deltaLine(_ c: MonthToDateComparison, spentThisMonth: Money) -> some View {
        if spentThisMonth.isZero {
            Text("Sin gastos este mes todavía")
        } else if !c.hasPreviousMonthData {
            Text("Primer mes con Pulso")
        } else {
            switch c.direction {
            case .same:
                Text("Igual que el mes pasado")
            case .more:
                Label {
                    Text("\(MoneyText.text(c.difference)) más que el mes pasado")
                } icon: {
                    Image(systemName: "arrow.up.right")
                }
            case .less:
                Label {
                    Text("\(MoneyText.text(c.difference)) menos que el mes pasado")
                } icon: {
                    Image(systemName: "arrow.down.right")
                }
            }
        }
    }

    private func heroAccessibility(_ c: MonthToDateComparison, totals: MonthTotals, monthName: String, hasData: Bool) -> String {
        var text = String(localized: "Gastado en \(monthName), \(MoneyFormatter.spokenString(totals.spent)).")
        guard hasData else { return text }
        let difference = MoneyFormatter.spokenString(c.difference)
        if totals.spent.isZero {
            text += " " + String(localized: "Sin gastos este mes todavía")
        } else if !c.hasPreviousMonthData {
            text += " " + String(localized: "Primer mes con Pulso")
        } else {
            switch c.direction {
            case .same: text += " " + String(localized: "Igual que el mes pasado")
            case .more: text += " " + String(localized: "\(difference) más que el mes pasado.")
            case .less: text += " " + String(localized: "\(difference) menos que el mes pasado.")
            }
        }
        if totals.income.isPositive {
            text += " " + String(localized: "Ingresos: \(MoneyFormatter.spokenString(totals.income)).")
        }
        return text
    }

    // MARK: Budgets card

    @ViewBuilder
    private func budgetsCard(transactions: [CoreTransaction], categories: CategoryLookup, month: Month) -> some View {
        let statuses = Analytics.budgetStatuses(
            budgets: budgetRecords.compactMap(\.value),
            transactions: transactions,
            in: month
        )
        Card {
            if statuses.isEmpty {
                Text("Define un presupuesto para saber cuánto te queda.")
                    .font(.subheadline)
                Button("Crear presupuesto") { isCreatingBudget = true }
                    .frame(minHeight: Theme.Size.minTarget)
            } else {
                HStack {
                    Text("Presupuestos").font(.headline)
                    Spacer()
                    Button("Ver todos") { app.selectedTab = .budgets }
                        .frame(minHeight: Theme.Size.minTarget)
                }
                let total = Analytics.budgetTotal(statuses)
                BudgetProgressRow(
                    title: String(localized: "Total del mes"),
                    spent: total.spent,
                    limit: total.limit,
                    style: .compact,
                    showsLimitInStatus: true
                )
                let top = statuses.sorted { a, b in
                    if a.isOver != b.isOver { return a.isOver }
                    return a.progress.percent > b.progress.percent
                }.prefix(2)
                ForEach(Array(top), id: \.budget.id) { status in
                    let category = categories[status.budget.categoryID]
                    Divider()
                    BudgetProgressRow(
                        title: category.name,
                        symbol: category.symbolName,
                        color: Theme.categoryColor(hex: category.colorHex),
                        spent: status.spent,
                        limit: status.budget.monthlyLimit,
                        style: .compact
                    )
                }
            }
        }
    }

    // MARK: Top categories

    @ViewBuilder
    private func topCategoriesCard(transactions: [CoreTransaction], categories: CategoryLookup, month: Month) -> some View {
        let top = Analytics.topCategories(transactions, in: month, count: 4)
        let total = Analytics.totals(transactions, in: month).spent
        if !top.isEmpty && total.isPositive {
            Card {
                Text("En qué gastas más").font(.headline)
                ForEach(top, id: \.categoryID) { item in
                    let category = categories[item.categoryID]
                    let share = Double(item.spent.minorUnits) / Double(total.minorUnits)
                    let percent = Int((share * 100).rounded())
                    Button {
                        app.showTransactions(categoryID: item.categoryID)
                    } label: {
                        HStack(spacing: Theme.Space.m) {
                            CategoryIcon(category)
                            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                                Text(verbatim: category.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                HStack(spacing: Theme.Space.s) {
                                    ProgressBar(fraction: share, color: Theme.categoryColor(hex: category.colorHex), height: 4)
                                    Text(verbatim: "\(percent) %")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            MoneyText(amount: item.spent, kind: .expense, style: .row)
                        }
                        .frame(minHeight: Theme.Size.minTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "\(category.name), \(MoneyFormatter.spokenString(item.spent)), \(percent) %"))
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
    }

    // MARK: Recent

    private func recentCard(records: [TransactionRecord], categories: CategoryLookup, now: Date) -> some View {
        Card {
            HStack {
                Text("Últimos movimientos").font(.headline)
                Spacer()
                Button("Ver todos") { app.selectedTab = .transactions }
                    .frame(minHeight: Theme.Size.minTarget)
            }
            ForEach(records) { record in
                let t = record.value
                Button {
                    selectedRecord = record
                } label: {
                    TransactionRow(t, category: categories[t.categoryID], style: .compact, now: now)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isButton)
            }
        }
    }

    // MARK: Por revisar

    @ViewBuilder
    private func reviewBadge(count: Int) -> some View {
        if count > 0 {
            Button {
                isReviewPresented = true
            } label: {
                HStack(spacing: Theme.Space.xs) {
                    Image(systemName: "questionmark.circle")
                    Text(verbatim: "\(count)")
                        .font(.caption.bold())
                }
                .foregroundStyle(Theme.needsReview)
                .padding(.horizontal, Theme.Space.s)
                .padding(.vertical, Theme.Space.xs)
                .background(Capsule().fill(Theme.needsReview.opacity(0.15)))
                .frame(minHeight: Theme.Size.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Por revisar: \(count) movimientos"))
        }
    }
}

/// "Por revisar": imported movements waiting for the user's confirmation, and messages captured by
/// the Shortcuts automation (their text is not stored).
struct ReviewQueueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Query(filter: RecordQueries.transactionsToReview, sort: \TransactionRecord.date, order: .reverse)
    private var transactions: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @State private var editedRecord: TransactionRecord?
    @Query(sort: \PendingMessage.receivedAt, order: .reverse) private var messages: [PendingMessage]
    @State private var isConfirmingDiscard = false

    var body: some View {
        NavigationStack {
            let categories = CategoryLookup(categoryRecords.map(\.value))
            List {
                if !transactions.isEmpty {
                    Section("Movimientos") {
                        ForEach(transactions) { record in
                            reviewRow(record, categories: categories)
                        }
                    }
                }
                if !messages.isEmpty {
                    Section {
                        ForEach(messages) { message in
                            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                                if let sender = message.sender, !sender.isEmpty {
                                    Text("Mensaje de \(sender)").font(.headline)
                                } else {
                                    Text("Mensaje del banco").font(.headline)
                                }
                                Text(verbatim: SpanishDates.dateTimeCaption(message.receivedAt, now: .now))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .onDelete { offsets in
                            for index in offsets { context.delete(messages[index]) }
                            StoreActions.save(context, app: app)
                        }
                    } footer: {
                        Text("Pulso recibió estos mensajes desde Atajos. Muy pronto los convertirá en movimientos automáticamente; por ahora no guarda su texto.")
                    }
                    Section {
                        Button("Descartar todos", role: .destructive) { isConfirmingDiscard = true }
                    }
                }
            }
            .overlay {
                if transactions.isEmpty && messages.isEmpty {
                    ContentUnavailableView("Nada por revisar", systemImage: "checkmark.circle")
                }
            }
            .toastHost()
            .sheet(item: $editedRecord) { record in
                TransactionDetailSheet(record: record, startsEditing: true)
            }
            .navigationTitle("Por revisar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .confirmationDialog("¿Descartar todos los mensajes?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                Button("Descartar todos", role: .destructive) {
                    for message in messages { context.delete(message) }
                    StoreActions.save(context, app: app)
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    private func reviewRow(_ record: TransactionRecord, categories: CategoryLookup) -> some View {
        let t = record.value
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            TransactionRow(t, category: categories[t.categoryID], style: .compact)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.s) { reviewActions(record) }
                VStack(alignment: .leading, spacing: Theme.Space.s) { reviewActions(record) }
            }
        }
    }

    @ViewBuilder
    private func reviewActions(_ record: TransactionRecord) -> some View {
        Group {
            Button("Confirmar") { StoreActions.confirm(record, context: context, app: app, toasts: toasts) }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onAccent)
            Button("Editar") { editedRecord = record }
                .buttonStyle(.bordered)
            Button("Descartar", role: .destructive) {
                StoreActions.delete(record, context: context, app: app, toasts: toasts)
            }
            .buttonStyle(.bordered)
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .frame(minHeight: Theme.Size.minTarget)
    }
}
