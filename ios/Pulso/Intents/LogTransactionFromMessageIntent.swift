import AppIntents
import Foundation
import PulsoCore
import SwiftData

/// Runs in the background from a Shortcuts "Message" automation.
///
/// Phase 1: records that a bank message arrived (a `PendingMessage` counted in "Por revisar").
/// The message text is NOT stored: the raw-text setting is off and not yet available, and the
/// Phase 2 parser will turn messages into transactions here. Title, parameters and summary must
/// stay as they are: existing Shortcuts automations reference them.
struct LogTransactionFromMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Registrar movimiento de Pulso"
    static let description = IntentDescription("Avisa a Pulso que llegó un mensaje del banco para revisarlo después.")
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
        SharedStore.removeSpikeStore()
        // Only a bounded prefix of the text is ever looked at; nothing of it is stored (Phase 1).
        _ = MessageIntake.boundedText(text)

        let context = try SharedStore.container().mainContext
        try PendingMessageStore.record(sender: sender, at: .now, in: context)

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
        AppShortcut(
            intent: LogNequiNotificationIntent(),
            phrases: ["Registrar notificación de Nequi en \(.applicationName)"],
            shortTitle: "Registrar notificación",
            systemImageName: "bell.badge"
        )
    }
}
