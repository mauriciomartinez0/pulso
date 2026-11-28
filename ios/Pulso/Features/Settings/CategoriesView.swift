import PulsoCore
import SwiftData
import SwiftUI

/// Ajustes → Categorías (design spec §4.5).
struct CategoriesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \CategoryRecord.sortOrder) private var records: [CategoryRecord]
    @State private var isAdding = false

    var body: some View {
        let visible = records.filter { !$0.isHidden }
        let hidden = records.filter(\.isHidden)

        List {
            Section {
                ForEach(visible) { record in
                    NavigationLink {
                        CategoryEditorView(record: record)
                    } label: {
                        row(record.value, isHidden: false)
                    }
                }
                .onMove { source, destination in
                    move(visible: visible, hidden: hidden, from: source, to: destination)
                }
            } header: {
                Text("Visibles")
            } footer: {
                if hidden.isEmpty { footer }
            }

            if !hidden.isEmpty {
                Section {
                    ForEach(hidden) { record in
                        NavigationLink {
                            CategoryEditorView(record: record)
                        } label: {
                            row(record.value, isHidden: true)
                        }
                    }
                } header: {
                    Text("Ocultas")
                } footer: {
                    footer
                }
            }
        }
        .navigationTitle("Categorías")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isAdding = true
                } label: {
                    Label("Agregar", systemImage: "plus")
                }
                .accessibilityLabel("Agregar categoría")
            }
        }
        .sheet(isPresented: $isAdding) {
            NavigationStack {
                CategoryEditorView(record: nil)
            }
        }
    }

    private var footer: some View {
        Text("Las categorías ocultas no aparecen al registrar movimientos, pero tus movimientos anteriores las conservan.")
    }

    private func row(_ category: SpendingCategory, isHidden: Bool) -> some View {
        HStack(spacing: Theme.Space.m) {
            CategoryIcon(category)
            Text(verbatim: category.name)
                .foregroundStyle(isHidden ? Color.secondary : Color.primary)
            if isHidden {
                Spacer()
                Image(systemName: "eye.slash")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Oculta")
            }
        }
        .frame(minHeight: Theme.Size.minTarget)
    }

    /// Reorders the visible categories; hidden ones keep their relative order after them.
    private func move(visible: [CategoryRecord], hidden: [CategoryRecord], from source: IndexSet, to destination: Int) {
        var ordered = visible
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, record) in (ordered + hidden).enumerated() where record.sortOrder != index {
            record.sortOrder = index
            record.updatedAt = .now
        }
        StoreActions.save(context, app: app)
    }
}

/// Category editor (design spec §4.5). `record == nil` creates a custom category.
struct CategoryEditorView: View {
    let record: CategoryRecord?

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CategoryRecord.sortOrder) private var allRecords: [CategoryRecord]

    @State private var name = ""
    @State private var colorHex = DefaultCategories.Palette.mint
    @State private var symbolName = "square.grid.2x2.fill"
    @State private var isHidden = false
    @State private var didSetUp = false
    @State private var isConfirmingDelete = false

    private let grid = [GridItem(.adaptive(minimum: Theme.Size.minTarget), spacing: Theme.Space.m)]

    var body: some View {
        let issue = CategoryNameValidation.validate(
            name,
            among: allRecords.map(\.value),
            excluding: record.map { CategoryID(rawValue: $0.id) }
        )
        let displayName = name.trimmingCharacters(in: .whitespaces)

        Form {
            Section {
                VStack(spacing: Theme.Space.s) {
                    CategoryIcon(symbol: symbolName, color: Theme.categoryColor(hex: colorHex), size: Theme.Size.iconEditor)
                    if displayName.isEmpty {
                        Text("Nueva categoría").font(.headline).foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: displayName).font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            .listRowBackground(Color.clear)

            Section {
                TextField("Nombre", text: $name)
                    .textInputAutocapitalization(.sentences)
                    .onChange(of: name) { _, newValue in
                        if newValue.count > CategoryNameValidation.maxLength {
                            name = String(newValue.prefix(CategoryNameValidation.maxLength))
                        }
                    }
            } header: {
                Text("Nombre")
            } footer: {
                if issue == .duplicate {
                    Text("Ya existe una categoría con ese nombre.")
                }
            }

            Section("Color") {
                LazyVGrid(columns: grid, spacing: Theme.Space.m) {
                    ForEach(CategoryStyleOptions.swatches) { swatch in
                        let selected = swatch.hex.caseInsensitiveCompare(colorHex) == .orderedSame
                        Button {
                            colorHex = swatch.hex
                        } label: {
                            Circle()
                                .fill(Theme.categoryColor(hex: swatch.hex))
                                .frame(width: 36, height: 36)
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .padding(3)
                                .overlay {
                                    if selected { Circle().stroke(Color.primary, lineWidth: 2) }
                                }
                                .frame(width: Theme.Size.minTarget, height: Theme.Size.minTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: swatch.name))
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.vertical, Theme.Space.xs)
            }

            Section("Ícono") {
                LazyVGrid(columns: grid, spacing: Theme.Space.m) {
                    ForEach(CategoryStyleOptions.symbols) { option in
                        let selected = option.symbolName == symbolName
                        Button {
                            symbolName = option.symbolName
                        } label: {
                            Image(systemName: option.symbolName)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(selected ? Theme.onAccent : Color.primary)
                                .frame(width: Theme.Size.minTarget, height: Theme.Size.minTarget)
                                .background(
                                    Circle().fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)))
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: option.name))
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.vertical, Theme.Space.xs)
            }

            Section {
                Toggle("Ocultar categoría", isOn: $isHidden)
            } footer: {
                if record?.isDefault ?? false {
                    Text("Las categorías predeterminadas no se pueden eliminar, solo ocultar.")
                }
            }

            if let record, !record.isDefault {
                Section {
                    Button("Eliminar categoría", role: .destructive) { isConfirmingDelete = true }
                }
            }
        }
        .navigationTitle(record.map { Text(verbatim: $0.name) } ?? Text("Nueva categoría"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancelar") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Guardar") { save() }
                    .disabled(issue != nil)
            }
        }
        .confirmationDialog(
            Text("¿Eliminar \(record?.name ?? "")?"),
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Eliminar categoría", role: .destructive) { deleteCategory() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Sus movimientos pasarán a Otros.")
        }
        .onAppear(perform: setUp)
    }

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        if let record {
            name = record.name
            colorHex = record.colorHex
            symbolName = record.symbolName
            isHidden = record.isHidden
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date.now
        if let record {
            record.name = trimmed
            record.colorHex = colorHex
            record.symbolName = symbolName
            record.isHidden = isHidden
            record.updatedAt = now
        } else {
            let nextOrder = (allRecords.map(\.sortOrder).max() ?? -1) + 1
            let category = SpendingCategory(
                id: .newCustom(),
                name: trimmed,
                symbolName: symbolName,
                colorHex: colorHex,
                isDefault: false,
                isHidden: isHidden,
                sortOrder: nextOrder
            )
            context.insert(CategoryRecord(category, now: now))
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }

    /// Custom categories only: transactions move to Otros, budgets are removed.
    private func deleteCategory() {
        guard let record, !record.isDefault else { return }
        let raw = record.id
        let other = DefaultCategories.otherID.rawValue
        do {
            let transactions = try context.fetch(FetchDescriptor<TransactionRecord>(
                predicate: #Predicate { $0.categoryID == raw }
            ))
            let now = Date.now
            for transaction in transactions {
                transaction.categoryID = other
                transaction.updatedAt = now
            }
            _ = try StoreActions.softDeleteBudgets(of: CategoryID(rawValue: raw), context: context)
            context.delete(record)
        } catch {
            context.rollback()
            app.saveFailed = true
            return
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        dismiss()
    }
}
