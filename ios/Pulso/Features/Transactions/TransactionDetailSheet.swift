import PulsoCore
import SwiftData
import SwiftUI

/// Detail / edit sheet for one transaction (design spec §4.2.4).
struct TransactionDetailSheet: View {
    let record: TransactionRecord
    var startsEditing = false

    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]

    private struct Draft: Equatable {
        var amount: AmountInput
        var kind: TransactionKind
        var categoryID: CategoryID
        var merchant: String
        var date: Date
        var note: String

        init(_ t: CoreTransaction) {
            amount = AmountInput(t.amount)
            kind = t.kind
            categoryID = t.categoryID
            merchant = t.merchant ?? ""
            date = t.date
            note = t.note ?? ""
        }
    }

    @State private var isEditing = false
    @State private var draft: Draft?
    @State private var original: Draft?
    @State private var isAmountKeypadPresented = false
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false
    @State private var errorMessage: String?

    var body: some View {
        let transaction = record.value
        let categories = categoryRecords.map(\.value)
        let lookup = CategoryLookup(categories)

        NavigationStack {
            Form {
                if isEditing && draft != nil {
                    editContent(categories: categories, lookup: lookup)
                } else {
                    readContent(transaction, category: lookup[transaction.categoryID])
                }
            }
            .navigationTitle("Movimiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarItems(transaction) }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(isEditing && draft != original)
        .confirmationDialog("¿Eliminar este movimiento?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Eliminar movimiento", role: .destructive) {
                dismiss()
                StoreActions.delete(record, context: context, app: app, toasts: toasts)
            }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Descartar cambios?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button("Descartar cambios", role: .destructive) { endEditing() }
            Button("Seguir editando", role: .cancel) {}
        }
        .onAppear {
            if startsEditing && !isEditing { beginEditing() }
        }
    }

    // MARK: Read mode

    @ViewBuilder
    private func readContent(_ t: CoreTransaction, category: SpendingCategory) -> some View {
        Section {
            VStack(spacing: Theme.Space.s) {
                CategoryIcon(category, size: Theme.Size.iconEditor)
                MoneyText(amount: t.amount, kind: t.kind == .income ? .income : .expense, style: .large)
                if let merchant = t.merchant {
                    Text(verbatim: merchant).font(.headline)
                } else {
                    Text("Sin comercio").font(.headline)
                }
                Text(verbatim: SpanishDates.longDateTime(t.date, now: .now))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(Color.clear)

        Section {
            LabeledContent("Categoría") {
                Label {
                    Text(verbatim: category.name)
                } icon: {
                    CategoryIcon(category, size: Theme.Size.iconChip)
                }
            }
            LabeledContent("Tipo") {
                if t.kind == .income { Text("Ingreso") } else { Text("Gasto") }
            }
            LabeledContent("Nota") {
                if let note = t.note {
                    Text(verbatim: note)
                } else {
                    Text("Sin nota").foregroundStyle(.secondary)
                }
            }
        }

        Section("Origen") {
            switch t.source {
            case .manual: Text("Manual")
            case .message: Text("Mensaje del banco")
            case .wallet: Text("Apple Wallet")
            case .share: Text("Compartido")
            case .email:
                HStack(spacing: Theme.Space.s) {
                    Text("Correo del banco")
                    if let name = SourceBadge.name(for: t.source) { SourceBadge(name: name) }
                }
                .accessibilityElement(children: .combine)
            case .statement: Text("Extracto")
            }
        }

        Section {
            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Label("Eliminar movimiento", systemImage: "trash")
            }
        }
    }

    // MARK: Edit mode

    @ViewBuilder
    private func editContent(categories: [SpendingCategory], lookup: CategoryLookup) -> some View {
        let binding = Binding<Draft>(
            get: { draft ?? Draft(record.value) },
            set: { draft = $0 }
        )
        let current = binding.wrappedValue
        Section {
            Button {
                isAmountKeypadPresented = true
            } label: {
                LabeledContent("Monto") {
                    MoneyText(amount: current.amount.money, kind: current.kind == .income ? .income : .expense, style: .large)
                }
            }
            .foregroundStyle(Color.primary)
            .sheet(isPresented: $isAmountKeypadPresented) {
                AmountKeypadSheet(input: binding.amount, isIncome: current.kind == .income)
            }
            Picker("Tipo", selection: binding.kind) {
                Text("Gasto").tag(TransactionKind.expense)
                Text("Ingreso").tag(TransactionKind.income)
            }
            .pickerStyle(.segmented)
            NavigationLink {
                CategoryPickerList(categories: categories, selection: binding.categoryID)
            } label: {
                LabeledContent("Categoría") {
                    Text(verbatim: lookup[current.categoryID].name)
                }
            }
            TextField("Comercio", text: binding.merchant)
                .textInputAutocapitalization(.words)
            DatePicker(
                "Fecha",
                selection: binding.date,
                in: ...Date.now.addingTimeInterval(ManualEntryDraft.maxFutureInterval),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.compact)
            TextField("Nota", text: binding.note, axis: .vertical)
                .lineLimit(1...4)
        } footer: {
            if let errorMessage {
                Label {
                    Text(verbatim: errorMessage)
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                }
                .foregroundStyle(Theme.overBudget)
            }
        }
    }

    // MARK: Toolbar and actions

    @ToolbarContentBuilder
    private func toolbarItems(_ t: CoreTransaction) -> some ToolbarContent {
        if isEditing {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancelar") {
                    if draft != original { isConfirmingDiscard = true } else { endEditing() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Guardar") { saveEdits() }
                    .disabled(draft?.amount.money.isZero ?? true)
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cerrar") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Editar") { beginEditing() }
            }
        }
    }

    private func beginEditing() {
        let initial = Draft(record.value)
        draft = initial
        original = initial
        errorMessage = nil
        isEditing = true
    }

    private func endEditing() {
        if startsEditing {
            dismiss()
        } else {
            isEditing = false
            draft = nil
            original = nil
            errorMessage = nil
        }
    }

    private func saveEdits() {
        guard let draft else { return }
        let now = Date.now
        let entry = ManualEntryDraft(
            amount: draft.amount.money,
            kind: draft.kind,
            date: draft.date,
            merchant: draft.merchant,
            note: draft.note,
            categoryID: draft.categoryID
        )
        if let error = entry.validate(now: now).first {
            errorMessage = Bundle.main.localizedString(forKey: error.messageKey, value: error.defaultMessage, table: nil)
            return
        }
        var updated = record.value
        updated.amount = entry.amount
        updated.kind = entry.kind
        updated.date = entry.date
        updated.merchant = entry.normalizedMerchant
        updated.note = entry.normalizedNote
        updated.categoryID = entry.categoryID
        // A transaction the user reviewed and saved is confirmed.
        updated.status = .confirmed
        record.apply(updated, now: now)
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        toasts.show(String(localized: "Cambios guardados"), actionTitle: nil)
        endEditing()
    }
}
