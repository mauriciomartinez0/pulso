import SwiftData
import SwiftUI
import WidgetKit

struct EntryCountEntry: TimelineEntry {
    let date: Date
    let count: Int?
}

struct EntryCountProvider: TimelineProvider {
    func placeholder(in context: Context) -> EntryCountEntry {
        EntryCountEntry(date: .now, count: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (EntryCountEntry) -> Void) {
        completion(EntryCountEntry(date: .now, count: Self.fetchCount()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EntryCountEntry>) -> Void) {
        let entry = EntryCountEntry(date: .now, count: Self.fetchCount())
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private static func fetchCount() -> Int? {
        let context = ModelContext(SharedStore.container)
        return try? context.fetchCount(FetchDescriptor<SpikeEntry>())
    }
}

struct EntryCountView: View {
    let entry: EntryCountEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Pulso").font(.headline)
            Spacer()
            Text(entry.count.map(String.init) ?? "—")
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
            Text("movimientos").font(.caption).foregroundStyle(.secondary)
            if !SharedStore.usesAppGroup {
                Text("Sin App Group").font(.caption2).foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct PulsoCountWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoCountWidget", provider: EntryCountProvider()) { entry in
            EntryCountView(entry: entry)
        }
        .configurationDisplayName("Movimientos")
        .description("Cantidad de movimientos registrados en Pulso.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct PulsoWidgetBundle: WidgetBundle {
    var body: some Widget {
        PulsoCountWidget()
    }
}
