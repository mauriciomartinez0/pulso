import PulsoCore
import SwiftUI

/// Ajustes → Conexiones → Gmail (Nequi).
struct GmailConnectionView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(GmailController.self) private var gmail

    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var isConfirmingDisconnect = false
    @State private var isDisconnecting = false

    var body: some View {
        Form {
            switch gmail.status {
            case .notConfigured:
                Section {
                    LabeledContent("Estado") { Text("No configurado") }
                } footer: {
                    Text("Esta versión de Pulso no tiene un ID de cliente de Google. Puedes seguir registrando tus movimientos a mano.")
                }
            case .loading, .disconnected:
                Section {
                    connectButton("Conectar con Google")
                } footer: {
                    Text("Es opcional. Se abrirá la página de Google para que elijas tu cuenta y des permiso de solo lectura.")
                }
            case .expired(let email):
                Section {
                    LabeledContent("Cuenta") { Text(verbatim: email) }
                    Label {
                        Text("La conexión venció")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .foregroundStyle(Theme.warning)
                    connectButton("Conectar de nuevo")
                } footer: {
                    Text("Google pide iniciar sesión de nuevo cada 7 días. Tus movimientos siguen guardados.")
                }
                disconnectSection
            case .connected(let email):
                Section {
                    LabeledContent("Cuenta") { Text(verbatim: email) }
                    LabeledContent("Última sincronización") {
                        if let date = gmail.lastSyncAt {
                            Text(verbatim: SpanishDates.longDateTime(date, now: .now))
                        } else {
                            Text("Nunca")
                        }
                    }
                    Button {
                        Task { await GmailToasts.syncNow(gmail: gmail, app: app, toasts: toasts) }
                    } label: {
                        HStack {
                            Label("Sincronizar ahora", systemImage: "arrow.clockwise")
                            if gmail.isSyncing {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(gmail.isSyncing)
                    if gmail.unreadableCount > 0 {
                        Label {
                            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                                Text("\(gmail.unreadableCount) correos de Nequi no se pudieron leer")
                                Text("Revisa esos movimientos en Nequi y regístralos a mano si hace falta.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Theme.warning)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } footer: {
                    Text("Pulso también sincroniza al abrir la app y, cuando iOS lo permite, en segundo plano.")
                }
                disconnectSection
            }

            Section("Qué lee y qué guarda") {
                explanation("lock.open", "El permiso de Google es de solo lectura, pero técnicamente cubre todo tu buzón.")
                explanation("envelope.open", "Pulso solo busca correos de Nequi y revisa sus encabezados. Lee completos únicamente los de movimientos verificados de Nequi.")
                explanation("tray.and.arrow.down", "Guarda el monto, la fecha, el comercio o la persona, tu dirección de Gmail y el identificador de cada correo. El texto del correo no se guarda.")
                explanation("iphone", "Todo pasa en tu iPhone, directo con Google. No se envía nada a nadie más.")
                explanation("hand.raised", "Puedes desconectar cuando quieras.")
            }
        }
        .navigationTitle("Gmail (Nequi)")
        .navigationBarTitleDisplayMode(.inline)
        .toastHost()
        .task { await gmail.load() }
        .alert("Gmail", isPresented: $isShowingError, presenting: errorMessage) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(verbatim: message)
        }
        .confirmationDialog("¿Desconectar Gmail?", isPresented: $isConfirmingDisconnect, titleVisibility: .visible) {
            Button("Desconectar", role: .destructive) {
                Task { await disconnect() }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Pulso borrará el permiso de este iPhone y le pedirá a Google que lo quite. Tus movimientos no se borran.")
        }
    }

    private func connectButton(_ title: LocalizedStringKey) -> some View {
        Button {
            Task { await connect() }
        } label: {
            HStack {
                Text(title)
                if gmail.isConnecting {
                    Spacer()
                    ProgressView()
                }
            }
            .frame(minHeight: Theme.Size.minTarget)
        }
        .disabled(gmail.isConnecting)
    }

    private var disconnectSection: some View {
        Section {
            Button(role: .destructive) {
                isConfirmingDisconnect = true
            } label: {
                Text("Desconectar")
            }
            .disabled(isDisconnecting)
        }
    }

    private func explanation(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text).font(.subheadline)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private func connect() async {
        if let message = await GmailToasts.connectAndSync(gmail: gmail, app: app, toasts: toasts) {
            errorMessage = message
            isShowingError = true
        }
    }

    private func disconnect() async {
        isDisconnecting = true
        defer { isDisconnecting = false }
        if let problem = await gmail.disconnect() {
            errorMessage = problem.message
            isShowingError = true
        } else {
            toasts.show(String(localized: "Gmail desconectado"))
        }
    }
}

/// Runs Gmail actions and reports them with toasts.
@MainActor
enum GmailToasts {
    /// Set once the "expired" toast was shown, so opening the app doesn't repeat it until reconnecting.
    private static var didWarnExpired = false

    /// Launch and foreground: only speaks when something was imported or the user must sign in again.
    static func syncAutomatically(gmail: GmailController, app: AppModel, toasts: ToastCenter) async {
        let outcome = await gmail.syncAutomatically()
        switch outcome {
        case .finished(let result) where result != SyncResult():
            showResult(result, app: app, toasts: toasts)
        case .finished, .failed, .skipped:
            break
        }
        if case .expired = gmail.status, !didWarnExpired, !app.isOnboardingPresented {
            didWarnExpired = true
            showExpired(gmail: gmail, app: app, toasts: toasts)
        }
    }

    /// "Sincronizar ahora" and pull-to-refresh: always reports the result.
    static func syncNow(gmail: GmailController, app: AppModel, toasts: ToastCenter) async {
        switch await gmail.sync() {
        case .finished(let result):
            showResult(result, app: app, toasts: toasts)
        case .failed(.sessionExpired):
            showExpired(gmail: gmail, app: app, toasts: toasts)
        case .failed(let error):
            toasts.show(error.message, systemImage: "exclamationmark.triangle.fill")
        case .skipped:
            break
        }
    }

    /// Returns the message to show when connecting failed; `nil` when it worked or was cancelled.
    static func connectAndSync(gmail: GmailController, app: AppModel, toasts: ToastCenter) async -> String? {
        do {
            try await gmail.connect()
        } catch GmailError.cancelled {
            return nil
        } catch {
            return (error as? GmailError ?? .signInFailed).message
        }
        didWarnExpired = false
        app.play(.success)
        await syncNow(gmail: gmail, app: app, toasts: toasts)
        return nil
    }

    private static func showResult(_ result: SyncResult, app: AppModel, toasts: ToastCenter) {
        var parts: [String] = []
        if result.imported > 0 {
            app.play(.success)
            parts.append(String(localized: "\(result.imported) movimientos de Nequi importados"))
        } else if result.unreadable == 0 {
            parts.append(String(localized: "No hay movimientos nuevos de Nequi"))
        }
        if result.unreadable > 0 {
            parts.append(String(localized: "\(result.unreadable) correos de Nequi no se pudieron leer"))
        }
        toasts.show(
            parts.joined(separator: " · "),
            systemImage: result.unreadable > 0 ? "exclamationmark.triangle.fill" : nil
        )
    }

    private static func showExpired(gmail: GmailController, app: AppModel, toasts: ToastCenter) {
        toasts.show(
            GmailError.sessionExpired.message,
            systemImage: "exclamationmark.triangle.fill",
            actionTitle: String(localized: "Conectar")
        ) {
            Task {
                if let message = await connectAndSync(gmail: gmail, app: app, toasts: toasts) {
                    toasts.show(message, systemImage: "exclamationmark.triangle.fill")
                }
            }
        }
    }
}
