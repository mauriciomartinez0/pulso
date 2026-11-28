import PulsoCore
import SwiftData
import SwiftUI

/// Presupuestos (design spec §4.4).
struct BudgetsView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context

    @Query(filter: RecordQueries.activeTransactions) private var records: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgetRecords: [BudgetRecord]

    @State private var month = Month(containing: .now)
    @State private var editor: BudgetEditorSheet.Mode?
    @State private var pendingDelete: SpendingCategory?
    @State private var showsUnbudgeted = false

    var body: some View {
        let currentMonth = Month(containing: .now)
        let transactions = records.map(\.value)
        let categories = categoryRecords.map(\.value)
        let lookup = CategoryLookup(categories)
        let budgets = budgetRecords.compactMap(\.value)
        let statuses = Analytics.budgetStatuses(budgets: budgets, transactions: transactions, in: month)
            .sorted { $0.progress.percent != $1.progress.percent ? $0.progress.percent > $1.progress.percent : $0.budget.categoryID < $1.budget.categoryID }
        let budgeted = Set(statuses.map(\.budget.categoryID))
        let spendByCategory = Analytics.spendByCategory(transactions, in: month)
        let unbudgeted = CategoryOrdering.sorted(categories.filter { !$0.isHidden && !budgeted.contains($0.id) })
        let isPast = month < currentMonth

        NavigationStack {
            Group {
                if budgets.isEmpty {
                    EmptyState(
                        symbol: "chart.pie",
                        title: "Sin presupuestos",
                        message: "Ponle un límite mensual a tus categorías y mira cuánto te queda en cada una.",
                        actionTitle: "Crear presupuesto",
                        action: { editor = .create(nil) }
                    )
                } else {
                    List {
                        Section {
                            monthSwitcher(currentMonth: currentMonth)
                        }
                        .listRowBackground(Color.clear)

                        if !statuses.isEmpty {
                            Section {
                                let total = Analytics.budgetTotal(statuses)
                                BudgetProgressRow(
                                    title: String(localized: "Total"),
                                    spent: total.spent,
                                    limit: total.limit,
                                    isPastMonth: isPast,
                                    style: .prominent
                                )
                            }
                            Section("Por categoría") {
                                ForEach(statuses, id: \.budget.id) { status in
                                    let category = lookup[status.budget.categoryID]
                                    Button {
                                        editor = .edit(category.id)
                                    } label: {
                                        BudgetProgressRow(
                                            title: category.name,
                                            symbol: category.symbolName,
                                            color: Theme.categoryColor(hex: category.colorHex),
                                            spent: status.spent,
                                            limit: status.budget.monthlyLimit,
                                            isPastMonth: isPast
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            pendingDelete = category
                                        } label: {
                                            Label("Eliminar", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }

                        if !unbudgeted.isEmpty {
                            Section {
                                DisclosureGroup(isExpanded: $showsUnbudgeted) {
                                    ForEach(unbudgeted) { category in
                                        HStack(spacing: Theme.Space.m) {
                                            CategoryIcon(category)
                                            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                                                Text(verbatim: category.name).font(.headline)
                                                MoneyText(
                                                    amount: spendByCategory[category.id] ?? .zero(),
                                                    kind: .neutral,
                                                    style: .caption
                                                )
                                                .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Button("Definir") { editor = .create(category.id) }
                                                .buttonStyle(.borderless)
                                                .frame(minHeight: Theme.Size.minTarget)
                                                .accessibilityLabel(Text("Definir presupuesto para \(category.name)"))
                                        }
                                    }
                                } label: {
                                    Text("Categorías sin presupuesto (\(unbudgeted.count))")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Presupuestos")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editor = .create(nil)
                    } label: {
                        Label("Agregar", systemImage: "plus")
                    }
                    .accessibilityLabel("Agregar presupuesto")
                }
            }
            .toastHost()
            .sheet(item: $editor) { mode in
                BudgetEditorSheet(mode: mode)
            }
            .confirmationDialog(
                Text("¿Eliminar el presupuesto de \(pendingDelete?.name ?? "")?"),
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { category in
                Button("Eliminar presupuesto", role: .destructive) {
                    StoreActions.deleteBudget(of: category.id, context: context, app: app, toasts: toasts)
                }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text("Tus movimientos no se borran.")
            }
        }
    }

    private func monthSwitcher(currentMonth: Month) -> some View {
        HStack {
            Button {
                month = month.previous
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: Theme.Size.minTarget, height: Theme.Size.minTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Mes anterior")
            Spacer()
            Text(verbatim: SpanishDates.monthYear(month))
                .font(.headline)
            Spacer()
            Button {
                month = month.next
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: Theme.Size.minTarget, height: Theme.Size.minTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(month >= currentMonth)
            .accessibilityLabel("Mes siguiente")
        }
    }
}

/// Create / edit budget sheet. Budgets apply from the current month forward (`BudgetPlanning`).
struct BudgetEditorSheet: View {
    enum Mode: Identifiable, Hashable {
        case create(CategoryID?)
        case edit(CategoryID)

        var id: String {
            switch self {
            case .create(let id): "create:" + (id?.rawValue ?? "")
            case .edit(let id): "edit:" + id.rawValue
            }
        }
    }

    let mode: Mode

    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(filter: RecordQueries.activeTransactions) private var records: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgetRecords: [BudgetRecord]

    @State private var categoryID: CategoryID?
    @State private var input = AmountInput()
    @State private var isKeypadPresented = false
    @State private var isConfirmingDelete = false
    @State private var didSetUp = false

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var body: some View {
        let currentMonth = Month(containing: .now)
        let categories = categoryRecords.map(\.value)
        let lookup = CategoryLookup(categories)
        let budgets = budgetRecords.compactMap(\.value)
        let budgeted = Set(Analytics.effectiveBudgets(budgets, in: currentMonth).map(\.categoryID))
        let lastMonthSpent = categoryID.flatMap {
            Analytics.spendByCategory(records.map(\.value), in: currentMonth.previous)[$0]
        } ?? .zero()

        NavigationStack {
            Form {
                Section {
                    if isEditing, let categoryID {
                        LabeledContent("Categoría") {
                            Text(verbatim: lookup[categoryID].name)
                        }
                    } else {
                        NavigationLink {
                            BudgetCategoryPicker(categories: categories, budgeted: budgeted, selection: $categoryID)
                        } label: {
                            LabeledContent("Categoría") {
                                if let categoryID {
                                    Text(verbatim: lookup[categoryID].name)
                                } else {
                                    Text("Elegir")
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        isKeypadPresented = true
                    } label: {
                        LabeledContent("Monto mensual") {
                            MoneyText(amount: input.money, kind: .neutral, style: .large)
                        }
                    }
                    .foregroundStyle(Color.primary)
                    if let suggestion = BudgetPlanning.suggestedLimit(lastMonthSpent: lastMonthSpent) {
                        Button("Igual al mes pasado") { input = AmountInput(suggestion) }
                            .accessibilityHint(Text(verbatim: MoneyFormatter.spokenString(suggestion)))
                    }
                } footer: {
                    if let categoryID, lastMonthSpent.isPositive {
                        Text("Gastaste \(MoneyText.text(lastMonthSpent)) en \(lookup[categoryID].name) el mes pasado.")
                    }
                }

                if isEditing {
                    Section {
                        Button("Eliminar presupuesto", role: .destructive) { isConfirmingDelete = true }
                    }
                }
            }
            .navigationTitle(isEditing ? Text("Editar presupuesto") : Text("Nuevo presupuesto"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save(budgets: budgets, currentMonth: currentMonth) }
                        .disabled(categoryID == nil || input.money.isZero)
                }
            }
            .sheet(isPresented: $isKeypadPresented) {
                AmountKeypadSheet(input: $input)
            }
            .confirmationDialog(
                Text("¿Eliminar el presupuesto de \(categoryID.map { lookup[$0].name } ?? "")?"),
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("Eliminar presupuesto", role: .destructive) {
                    if let categoryID {
                        dismiss()
                        StoreActions.deleteBudget(of: categoryID, context: context, app: app, toasts: toasts)
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Tus movimientos no se borran.")
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { setUp(budgets: budgets, currentMonth: currentMonth) }
    }

    private func setUp(budgets: [Budget], currentMonth: Month) {
        guard !didSetUp else { return }
        didSetUp = true
        switch mode {
        case .create(let id):
            categoryID = id
        case .edit(let id):
            categoryID = id
            if let budget = Analytics.effectiveBudgets(budgets, in: currentMonth).first(where: { $0.categoryID == id }) {
                input = AmountInput(budget.monthlyLimit)
            }
        }
    }

    private func save(budgets: [Budget], currentMonth: Month) {
        guard let categoryID, input.money.isPositive else { return }
        switch BudgetPlanning.change(categoryID: categoryID, monthlyLimit: input.money, existing: budgets, currentMonth: currentMonth) {
        case .insert(let budget):
            context.insert(BudgetRecord(budget))
        case .update(let id, let limit):
            if let record = budgetRecords.first(where: { $0.id == id }) {
                record.limitMinor = limit.minorUnits
                record.currencyCode = limit.currency.rawValue
                record.updatedAt = .now
            }
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }
}

/// Category list for a new budget: categories that already have one are disabled.
struct BudgetCategoryPicker: View {
    let categories: [SpendingCategory]
    let budgeted: Set<CategoryID>
    @Binding var selection: CategoryID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(CategoryOrdering.sorted(categories.filter { !$0.isHidden })) { category in
            let hasBudget = budgeted.contains(category.id)
            Button {
                selection = category.id
                dismiss()
            } label: {
                HStack(spacing: Theme.Space.m) {
                    CategoryIcon(category)
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text(verbatim: category.name)
                            .foregroundStyle(hasBudget ? Color.secondary : Color.primary)
                        if hasBudget {
                            Text("Ya tiene presupuesto")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if selection == category.id {
                        Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                    }
                }
                .frame(minHeight: Theme.Size.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(hasBudget)
        }
        .navigationTitle("Categoría")
        .navigationBarTitleDisplayMode(.inline)
    }
}
