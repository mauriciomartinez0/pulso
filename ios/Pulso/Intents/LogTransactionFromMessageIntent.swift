import AppIntents
import SwiftData

/// Runs in the background from a Shortcuts "Message" automation.
///
/// Phase 1: records that a bank message arrived (a `PendingMessage` counted in "Por revisar").
/// The message text is NOT stored: the raw-text setting is off and not yet available, and the
/// Phase 2 parser will turn messages into transactions here. Title, parameters and summary must
/// stay as they are: existing Shortcuts automations reference them.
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
        let trimmedSender = sender?.trimmingCharacters(in: .whitespacesAndNewlines)
        context.insert(PendingMessage(
            receivedAt: .now,
            sender: (trimmedSender?.isEmpty ?? true) ? nil : String(trimmedSender!.prefix(40))
        ))
        try context.save()

        let message = String(localized: "Mensaje guardado en Pulso para revisar")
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
