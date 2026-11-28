import PulsoCore
import SwiftData
import SwiftUI

/// Movimientos (design spec §4.2).
struct TransactionsView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(GmailController.self) private var gmail
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Query(filter: RecordQueries.activeTransactions, sort: \TransactionRecord.date, order: .reverse)
    private var records: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]

    @State private var searchText = ""
    @State private var isSearching = false
    @State private var detail: DetailTarget?

    struct DetailTarget: Identifiable {
        let record: TransactionRecord
        let startsEditing: Bool
        var id: UUID { record.id }
    }

    var body: some View {
        let now = Date.now
        let currentMonth = Month(containing: now)
        let categoryValues = categoryRecords.map(\.value)
        let categories = CategoryLookup(categoryValues)
        let recordsByID = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let all = records.map(\.value)
        let filter = TransactionFilter(
            month: app.transactionsFilter.month,
            categoryID: app.transactionsFilter.categoryID,
            kind: app.transactionsFilter.kind,
            searchText: searchText
        )
        let filtered = filter.apply(all)
        let groups = Analytics.dayGroups(filtered)
        let today = CalendarDay(containing: now)

        NavigationStack {
            Group {
                if all.isEmpty {
                    EmptyState(
                        symbol: "list.bullet.rectangle",
                        title: "Aún no hay movimientos",
                        message: "Tus gastos e ingresos aparecerán aquí.",
                        actionTitle: "Agregar movimiento",
                        action: { app.isEntryPresented = true }
                    )
                } else {
                    List {
                        if filter.hasActiveFilters(currentMonth: currentMonth) {
                            filterChips(filter: filter, currentMonth: currentMonth, categories: categories)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                        if !filtered.isEmpty {
                            Section {
                                summaryLine(filtered)
                            }
                        }
                        ForEach(groups, id: \.day) { group in
                            Section {
                                ForEach(group.transactions) { t in
                                    if let record = recordsByID[t.id] {
                                        row(record: record, transaction: t, category: categories[t.categoryID], now: now)
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(verbatim: SpanishDates.dayHeader(group.day, today: today))
                                    Spacer()
                                    MoneyText(amount: group.spent, kind: .neutral, style: .caption)
                                }
                                .textCase(nil)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .modifier(RefreshWhen(isEnabled: gmail.isConnected) {
                        await GmailToasts.syncNow(gmail: gmail, app: app, toasts: toasts)
                    })
                    .overlay {
                        if filtered.isEmpty {
                            if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                                ContentUnavailableView.search(text: searchText)
                            } else {
                                ContentUnavailableView {
                                    Label("Nada por aquí", systemImage: "line.3.horizontal.decrease.circle")
                                } description: {
                                    Text("No hay movimientos con estos filtros.")
                                } actions: {
                                    Button("Quitar filtros") { resetFilters() }
                                }
                            }
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        Color.clear.frame(height: dynamicTypeSize.isAccessibilitySize ? Theme.Size.fabClearance : 0)
                    }
                }
            }
            .animation(.snappy(duration: 0.25), value: filtered.map(\.id))
            .navigationTitle("Movimientos")
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $searchText,
                isPresented: $isSearching,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: Text("Buscar comercio o nota")
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    filterMenu(all: all, categories: categoryValues, currentMonth: currentMonth)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !isSearching && toasts.current == nil {
                    FloatingAddButton { app.isEntryPresented = true }
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.easeInOut(duration: 0.15), value: isSearching || toasts.current != nil)
            .toastHost()
            .sheet(item: $detail) { target in
                TransactionDetailSheet(record: target.record, startsEditing: target.startsEditing)
            }
        }
    }

    // MARK: Rows

    private func row(record: TransactionRecord, transaction t: CoreTransaction, category: SpendingCategory, now: Date) -> some View {
        Button {
            detail = DetailTarget(record: record, startsEditing: false)
        } label: {
            TransactionRow(t, category: category, style: .full, now: now)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                StoreActions.delete(record, context: context, app: app, toasts: toasts)
            } label: {
                Label("Eliminar", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                detail = DetailTarget(record: record, startsEditing: true)
            } label: {
                Label("Editar", systemImage: "pencil")
            }
            .tint(Theme.accent)
        }
        .contextMenu {
            Button {
                detail = DetailTarget(record: record, startsEditing: true)
            } label: {
                Label("Editar", systemImage: "pencil")
            }
            Button {
                duplicate(record)
            } label: {
                Label("Duplicar", systemImage: "plus.square.on.square")
            }
            Button(role: .destructive) {
                StoreActions.delete(record, context: context, app: app, toasts: toasts)
            } label: {
                Label("Eliminar", systemImage: "trash")
            }
        }
        .accessibilityAction(named: Text("Duplicar")) { duplicate(record) }
    }

    private func duplicate(_ record: TransactionRecord) {
        if let copy = StoreActions.duplicate(record, context: context, app: app) {
            detail = DetailTarget(record: copy, startsEditing: true)
        }
    }

    private func summaryLine(_ transactions: [CoreTransaction]) -> some View {
        var spent = Money.zero()
        var income = Money.zero()
        for t in transactions {
            switch t.kind {
            case .expense: spent = (try? spent.adding(t.amount)) ?? spent
            case .income: income = (try? income.adding(t.amount)) ?? income
            }
        }
        return HStack(spacing: Theme.Space.xs) {
            Text("Gastos:")
            MoneyText(amount: spent, kind: .neutral, style: .caption)
            Text(verbatim: "·")
            Text("Ingresos:")
            MoneyText(amount: income, kind: .income, style: .caption)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    // MARK: Filters

    private func filterMenu(all: [CoreTransaction], categories: [SpendingCategory], currentMonth: Month) -> some View {
        @Bindable var app = app
        var months = Analytics.monthsWithData(all)
        if !months.contains(currentMonth) {
            months.append(currentMonth)
            months.sort(by: >)
        }
        let isActive = app.transactionsFilter.hasActiveFilters(currentMonth: currentMonth)
        return Menu {
            Section("Mes") {
                Picker("Mes", selection: $app.transactionsFilter.month) {
                    ForEach(months, id: \.self) { month in
                        Text(verbatim: SpanishDates.monthYear(month)).tag(Optional(month))
                    }
                    Text("Todos los meses").tag(Month?.none)
                }
                .pickerStyle(.inline)
            }
            Section("Categoría") {
                Picker("Categoría", selection: $app.transactionsFilter.categoryID) {
                    Text("Todas").tag(CategoryID?.none)
                    ForEach(CategoryOrdering.sorted(categories.filter { !$0.isHidden })) { category in
                        Label {
                            Text(verbatim: category.name)
                        } icon: {
                            Image(systemName: category.symbolName)
                        }
                        .tag(Optional(category.id))
                    }
                }
                .pickerStyle(.inline)
            }
            Section("Tipo") {
                Picker("Tipo", selection: $app.transactionsFilter.kind) {
                    Text("Todos").tag(TransactionFilter.KindFilter.all)
                    Text("Gastos").tag(TransactionFilter.KindFilter.expense)
                    Text("Ingresos").tag(TransactionFilter.KindFilter.income)
                }
                .pickerStyle(.inline)
            }
            if isActive {
                Button("Quitar filtros") { resetFilters() }
            }
        } label: {
            Label("Filtrar", systemImage: isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }

    private func filterChips(filter: TransactionFilter, currentMonth: Month, categories: CategoryLookup) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.s) {
                if filter.month != currentMonth {
                    let name = filter.month.map(SpanishDates.monthYear) ?? String(localized: "Todos los meses")
                    filterChip(name) { app.transactionsFilter.month = currentMonth }
                }
                if let id = filter.categoryID {
                    filterChip(categories[id].name) { app.transactionsFilter.categoryID = nil }
                }
                switch filter.kind {
                case .all: EmptyView()
                case .expense: filterChip(String(localized: "Gastos")) { app.transactionsFilter.kind = .all }
                case .income: filterChip(String(localized: "Ingresos")) { app.transactionsFilter.kind = .all }
                }
            }
            .padding(.horizontal, Theme.Space.l)
        }
    }

    private func filterChip(_ name: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: Theme.Space.xs) {
                Text(verbatim: name)
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: Theme.Size.minTarget)
            .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
            .contentShape(Capsule())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Color.primary)
        .accessibilityLabel(Text("Filtro: \(name)"))
        .accessibilityHint(Text("Toca dos veces para quitar."))
    }

    private func resetFilters() {
        app.transactionsFilter = TransactionFilter.default(currentMonth: Month(containing: .now))
    }
}

/// Pull-to-refresh only when there is something to refresh from.
private struct RefreshWhen: ViewModifier {
    let isEnabled: Bool
    let action: @MainActor @Sendable () async -> Void

    init(isEnabled: Bool, action: @escaping @MainActor @Sendable () async -> Void) {
        self.isEnabled = isEnabled
        self.action = action
    }

    func body(content: Content) -> some View {
        if isEnabled {
            content.refreshable { await action() }
        } else {
            content
        }
    }
}

/// Full category list used by the entry and edit sheets ("Más…", "Categoría").
struct CategoryPickerList: View {
    let categories: [SpendingCategory]
    @Binding var selection: CategoryID
    var onSelect: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(CategoryOrdering.sorted(categories.filter { !$0.isHidden || $0.id == selection })) { category in
            Button {
                selection = category.id
                onSelect?()
                dismiss()
            } label: {
                HStack(spacing: Theme.Space.m) {
                    CategoryIcon(category)
                    Text(verbatim: category.name)
                        .foregroundStyle(Color.primary)
                    Spacer()
                    if category.id == selection {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Theme.accent)
                            .fontWeight(.semibold)
                    }
                }
                .frame(minHeight: Theme.Size.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(category.id == selection ? [.isButton, .isSelected] : .isButton)
        }
        .navigationTitle("Categoría")
        .navigationBarTitleDisplayMode(.inline)
    }
}
