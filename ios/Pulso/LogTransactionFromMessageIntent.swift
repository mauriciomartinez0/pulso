import AppIntents
import SwiftData
import WidgetKit

/// Runs in the background from a Shortcuts "Message" automation and stores the message text.
/// Spike version: amount is always 0; parsing comes in Phase 2.
struct LogTransactionFromMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Registrar movimiento de Pulso"
    static let description = IntentDescription("Guarda en Pulso el texto de un mensaje del banco.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Texto del mensaje")
    var text: String

    @Parameter(title: "Remitente")
    var sender: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Registrar \(\.$text)") {
            \.$sender
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let context = SharedStore.container.mainContext
        context.insert(SpikeEntry(amountMinor: 0, text: text, date: .now))
        try context.save()
        WidgetCenter.shared.reloadAllTimelines()

        let message = "Registrado: \(String(text.prefix(40)))"
        return .result(value: message, dialog: "\(message)")
    }
}

struct PulsoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogTransactionFromMessageIntent(),
            phrases: [
                "Registrar movimiento en \(.applicationName)",
                "Registrar gasto en \(.applicationName)",
            ],
            shortTitle: "Registrar movimiento",
            systemImageName: "square.and.arrow.down"
        )
    }
}
