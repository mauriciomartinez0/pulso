import SwiftData
import SwiftUI
import WidgetKit

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SpikeEntry.date, order: .reverse) private var entries: [SpikeEntry]

    var body: some View {
        NavigationStack {
            List {
                Section("Diagnóstico") {
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "—")
                    LabeledContent("App Group", value: SharedStore.groupIdentifier ?? "—")
                    LabeledContent("Contenedor compartido") {
                        Text(SharedStore.usesAppGroup ? "Disponible" : "No disponible")
                            .foregroundStyle(SharedStore.usesAppGroup ? .green : .red)
                    }
                }
                .textSelection(.enabled)

                Section("Movimientos (\(entries.count))") {
                    if entries.isEmpty {
                        Text("Aún no hay movimientos. Ejecuta la automatización o toca “Agregar prueba”.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.text).lineLimit(3)
                            Text(entry.date, format: .dateTime.day().month().hour().minute())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete(perform: delete)
                }
            }
            .navigationTitle("Pulso")
            .toolbar {
                Button("Agregar prueba", systemImage: "plus") { addSample() }
            }
        }
    }

    private func addSample() {
        modelContext.insert(SpikeEntry(amountMinor: 0, text: "Prueba manual", date: .now))
        try? modelContext.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func delete(at offsets: IndexSet) {
        offsets.map { entries[$0] }.forEach(modelContext.delete)
        try? modelContext.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
