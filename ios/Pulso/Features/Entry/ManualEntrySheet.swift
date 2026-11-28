import PulsoCore
import SwiftData
import SwiftUI
import UIKit

/// Entrada manual (design spec §4.3): keypad active immediately, last category preselected.
struct ManualEntrySheet: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @Query(filter: RecordQueries.activeTransactions, sort: \TransactionRecord.date, order: .reverse)
    private var records: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgetRecords: [BudgetRecord]

    @AppStorage(EntryPreferences.lastUsedCategoryKey) private var lastUsedCategory = ""

    private enum Field: Hashable {
        case merchant, note
    }

    @State private var input = AmountInput()
    @State private var kind: TransactionKind = .expense
    @State private var categoryID: CategoryID = DefaultCategories.groceriesID
    @State private var userPickedCategory = false
    @State private var chipOrder: [CategoryID] = []
    @State private var merchant = ""
    @State private var note = ""
    @State private var showsNote = false
    @State private var date = Date.now
    @State private var isDatePickerPresented = false
    @State private var isCategoryListPresented = false
    @State private var isConfirmingDiscard = false
    @State private var validationMessage: String?
    @State private var didSetUp = false
    @FocusState private var focus: Field?

    var body: some View {
        let categories = categoryRecords.map(\.value)
        let lookup = CategoryLookup(categories)

        NavigationStack {
            VStack(spacing: Theme.Space.m) {
                Button {
                    focus = nil
                } label: {
                    AmountDisplay(input: input, isIncome: kind == .income)
                }
                .buttonStyle(.plain)

                Button {
                    focus = nil
                    isDatePickerPresented = true
                } label: {
                    Text(verbatim: SpanishDates.dateTimeCaption(date, now: .now))
                        .font(.subheadline)
                        .frame(minHeight: Theme.Size.minTarget)
                }
                .accessibilityLabel(Text("Fecha, \(SpanishDates.dateTimeCaption(date, now: .now))"))

                if let validationMessage {
                    Label {
                        Text(verbatim: validationMessage)
                    } icon: {
                        Image(systemName: "exclamationmark.circle")
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.overBudget)
                }

                chipRow(lookup: lookup)

                merchantSection

                Spacer(minLength: 0)

                if focus == nil {
                    AmountKeypad(
                        input: $input,
                        onMaxReached: { validationMessage = String(localized: "Monto máximo alcanzado") },
                        onChange: { validationMessage = nil }
                    )
                    .transition(.opacity)
                }

                Button {
                    save(lookup: lookup)
                } label: {
                    Text(kind == .income ? "Guardar ingreso" : "Guardar gasto")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                // VoiceOver users can still activate it to hear why it can't save (spec §4.3).
                .disabled(input.money.isZero && !voiceOverEnabled)
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.s)
            .background(Theme.screenBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        if input.isEmpty { dismiss() } else { isConfirmingDiscard = true }
                    }
                }
                ToolbarItem(placement: .principal) {
                    Picker("Tipo", selection: $kind) {
                        Text("Gasto").tag(TransactionKind.expense)
                        Text("Ingreso").tag(TransactionKind.income)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
            }
            .animation(.snappy(duration: 0.25), value: focus == nil)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(!input.isEmpty)
        .confirmationDialog("¿Descartar este movimiento?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) { dismiss() }
            Button("Seguir editando", role: .cancel) {}
        }
        .sheet(isPresented: $isDatePickerPresented) {
            DatePickerSheet(date: $date)
        }
        .sheet(isPresented: $isCategoryListPresented) {
            NavigationStack {
                CategoryPickerList(categories: categories, selection: $categoryID) {
                    userPickedCategory = true
                    if !chipOrder.contains(categoryID) { chipOrder.insert(categoryID, at: 0) }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .sensoryFeedback(.selection, trigger: categoryID)
        .sensoryFeedback(.selection, trigger: kind)
        .onAppear { setUp(categories: categories) }
    }

    // MARK: Sections

    private func chipRow(lookup: CategoryLookup) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    LazyHGrid(rows: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Space.s) {
                        chips(lookup: lookup)
                    }
                } else {
                    HStack(spacing: Theme.Space.s) {
                        chips(lookup: lookup)
                    }
                }
            }
            .padding(.vertical, Theme.Space.xxs)
        }
    }

    @ViewBuilder
    private func chips(lookup: CategoryLookup) -> some View {
        ForEach(chipOrder, id: \.self) { id in
            let category = lookup[id]
            CategoryChip(
                name: category.name,
                symbol: category.symbolName,
                color: Theme.categoryColor(hex: category.colorHex),
                isSelected: id == categoryID
            ) {
                withAnimation(.snappy(duration: 0.25)) {
                    categoryID = id
                    userPickedCategory = true
                }
            }
        }
        Button {
            focus = nil
            isCategoryListPresented = true
        } label: {
            Text("Más…")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, Theme.Space.m)
                .frame(minHeight: Theme.Size.minTarget)
                .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
    }

    @ViewBuilder
    private var merchantSection: some View {
        let suggestions = focus == .merchant
            ? MerchantSuggestions.suggestions(for: merchant, from: records.map(\.value))
            : []
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(suggestions, id: \.merchant) { suggestion in
                            Button {
                                merchant = suggestion.merchant
                                if !userPickedCategory {
                                    categoryID = suggestion.categoryID
                                    if !chipOrder.contains(suggestion.categoryID) {
                                        chipOrder.insert(suggestion.categoryID, at: 0)
                                    }
                                }
                                focus = nil
                            } label: {
                                Text(verbatim: suggestion.merchant)
                                    .font(.subheadline)
                                    .padding(.horizontal, Theme.Space.m)
                                    .frame(minHeight: Theme.Size.minTarget)
                                    .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.primary)
                        }
                    }
                }
            }
            TextField("Comercio (opcional)", text: $merchant)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .focused($focus, equals: .merchant)
                .onSubmit { focus = nil }
                .padding(.horizontal, Theme.Space.m)
                .frame(minHeight: Theme.Size.minTarget)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.sheetControl).fill(Theme.cardBackground))
            if showsNote {
                TextField("Nota", text: $note, axis: .vertical)
                    .lineLimit(1...3)
                    .focused($focus, equals: .note)
                    .padding(Theme.Space.m)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.sheetControl).fill(Theme.cardBackground))
            } else {
                Button("Agregar nota") {
                    showsNote = true
                    focus = .note
                }
                .font(.subheadline)
                .frame(minHeight: Theme.Size.minTarget)
            }
        }
    }

    // MARK: Actions

    private func setUp(categories: [SpendingCategory]) {
        guard !didSetUp else { return }
        didSetUp = true
        let lastUsed = lastUsedCategory.isEmpty ? nil : CategoryID(rawValue: lastUsedCategory)
        chipOrder = CategoryOrdering.chipOrder(
            categories,
            transactions: records.map(\.value),
            lastUsed: lastUsed,
            now: .now
        ).map(\.id)
        categoryID = CategoryOrdering.preselected(categories, lastUsed: lastUsed)
        if !chipOrder.contains(categoryID) { chipOrder.insert(categoryID, at: 0) }
    }

    private func save(lookup: CategoryLookup) {
        let now = Date.now
        let draft = ManualEntryDraft(
            amount: input.money,
            kind: kind,
            date: date,
            merchant: merchant,
            note: showsNote ? note : nil,
            categoryID: categoryID
        )
        if let error = draft.validate(now: now).first {
            validationMessage = Bundle.main.localizedString(forKey: error.messageKey, value: error.defaultMessage, table: nil)
            UIAccessibility.post(notification: .announcement, argument: validationMessage)
            return
        }
        guard let transaction = draft.makeTransaction(now: now) else { return }

        let existing = records.map(\.value)
        let crosses = Analytics.crossesBudget(
            adding: transaction,
            to: existing,
            budgets: budgetRecords.compactMap(\.value)
        )
        let record = TransactionRecord(transaction)
        context.insert(record)
        guard StoreActions.save(context, app: app) else { return }

        lastUsedCategory = categoryID.rawValue
        app.play(crosses ? .warning : .success)

        let amountText = MoneyText.text(transaction.amount, kind: kind == .income ? .income : .expense)
        let message: String
        if crosses {
            message = String(localized: "Gasto guardado · Te pasaste en \(lookup[categoryID].name)")
        } else if kind == .income {
            message = String(localized: "Ingreso guardado · \(amountText)")
        } else {
            message = String(localized: "Gasto guardado · \(amountText)")
        }
        let context = context
        let app = app
        toasts.show(message, systemImage: crosses ? "exclamationmark.triangle.fill" : nil) {
            context.delete(record)
            if StoreActions.save(context, app: app) { app.play(.impact(weight: .light)) }
        }
        dismiss()
    }
}

/// "Fecha" sheet: graphical date + hour picker.
struct DatePickerSheet: View {
    @Binding var date: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker(
                    "Fecha",
                    selection: $date,
                    in: ...Date.now.addingTimeInterval(ManualEntryDraft.maxFutureInterval),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.graphical)
                .padding(.horizontal, Theme.Space.l)
            }
            .navigationTitle("Fecha")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
