import PulsoCore
import SwiftData
import SwiftUI
import UIKit

/// Ajustes (design spec §4.5).
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(GmailController.self) private var gmail
    @AppStorage(EntryPreferences.lastUsedCategoryKey) private var lastUsedCategory = ""

    @State private var isConfirmingErase = false
    @State private var isTypingConfirmation = false
    @State private var confirmationText = ""

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    private var confirmationMatches: Bool {
        confirmationText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "BORRAR"
    }

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        CategoriesView()
                    } label: {
                        Label("Categorías", systemImage: "square.grid.2x2")
                    }
                    LabeledContent("Moneda") {
                        Text("Peso colombiano (COP)")
                    }
                } header: {
                    Text("General")
                } footer: {
                    Text("Por ahora Pulso solo maneja pesos colombianos.")
                }

                Section("Conexiones") {
                    NavigationLink {
                        GmailConnectionView()
                    } label: {
                        LabeledContent {
                            gmailStatus
                        } label: {
                            Label("Gmail (Nequi)", systemImage: "envelope")
                        }
                    }
                }

                Section {
                    Toggle(isOn: .constant(false)) {
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            Text("Guardar texto original de mensajes")
                            Text("Disponible pronto")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(true)
                    Toggle(isOn: .constant(false)) {
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            Text("Bloquear con Face ID")
                            Text("Disponible pronto")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(true)
                    NavigationLink {
                        PrivacyView()
                    } label: {
                        Label("Cómo protegemos tus datos", systemImage: "hand.raised")
                    }
                } header: {
                    Text("Privacidad y seguridad")
                } footer: {
                    Text("Si lo activas, Pulso guardará el texto del mensaje del banco junto al movimiento, cifrado con una llave que solo existe en este iPhone. Está apagado por defecto.")
                }

                Section("Datos") {
                    Button(role: .destructive) {
                        isConfirmingErase = true
                    } label: {
                        Label("Borrar todos los datos", systemImage: "trash")
                    }
                }

                Section("Acerca de") {
                    LabeledContent("Versión") {
                        Text(verbatim: versionText)
                    }
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = versionText
                        } label: {
                            Label("Copiar", systemImage: "doc.on.doc")
                        }
                    }
                    Button("Ver introducción") { app.isOnboardingPresented = true }
                }

                Section("Diagnóstico") {
                    LabeledContent("Bundle ID") {
                        Text(verbatim: Bundle.main.bundleIdentifier ?? "—")
                    }
                    LabeledContent("App Group") {
                        Text(verbatim: SharedStore.groupIdentifier ?? "—")
                    }
                    LabeledContent("Contenedor compartido") {
                        if SharedStore.usesAppGroup {
                            Label("Disponible", systemImage: "checkmark.circle.fill")
                        } else {
                            Label("No disponible", systemImage: "xmark.octagon.fill")
                                .foregroundStyle(Theme.overBudget)
                        }
                    }
                }
                .textSelection(.enabled)
                .font(.footnote)
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.large)
            .toastHost()
            .navigationDestination(isPresented: $app.isGmailScreenPresented) {
                GmailConnectionView()
            }
            .confirmationDialog("¿Borrar todos los datos?", isPresented: $isConfirmingErase, titleVisibility: .visible) {
                Button("Continuar", role: .destructive) {
                    confirmationText = ""
                    isTypingConfirmation = true
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se eliminarán todos tus movimientos, presupuestos y categorías personalizadas de este iPhone, y se desconectará Gmail. Esta acción no se puede deshacer.")
            }
            .alert("Confirma que quieres borrar todo", isPresented: $isTypingConfirmation) {
                TextField("BORRAR", text: $confirmationText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Borrar todo", role: .destructive) {
                    guard confirmationMatches else { return }
                    confirmationText = ""
                    Task { await eraseAll() }
                }
                    .disabled(!confirmationMatches)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Escribe BORRAR para confirmar.")
            }
        }
    }

    @ViewBuilder
    private var gmailStatus: some View {
        switch gmail.status {
        case .loading: EmptyView()
        case .notConfigured: Text("No configurado")
        case .disconnected: Text("Desconectado")
        case .connected: Text("Conectado")
        case .expired: Text("Vencida")
        }
    }

    private func eraseAll() async {
        let (storeErased, tokens) = await StoreActions.eraseAll(app: app)
        let revocation = Task { await gmail.revoke(tokens) }
        guard storeErased else {
            app.saveFailed = true
            if !tokens.isDeleted { app.notice = GmailError.tokenNotDeleted.message }
            return
        }
        lastUsedCategory = ""
        app.transactionsFilter = TransactionFilter.default(currentMonth: Month(containing: .now))
        app.selectedTab = .home
        app.play(.success)
        if !tokens.isDeleted {
            // Separate from the erase result: the data is gone, the Gmail permission may not be. The
            // views were rebuilt for the new store, so the alert belongs to the app, not this screen.
            app.notice = GmailError.tokenNotDeleted.message
            return
        }
        toasts.show(String(localized: "Se borraron todos los datos"))
        if await !revocation.value {
            app.notice = GmailError.notRevoked.message
        }
    }
}

/// "Cómo protegemos tus datos".
struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                block(
                    "Tus datos se quedan en tu iPhone",
                    "Pulso guarda tus movimientos solo en este dispositivo. No necesitas cuenta y no se envían a ningún servidor nuestro."
                )
                block(
                    "Sin acceso a tus mensajes",
                    "iOS no permite que las apps lean tus SMS. Más adelante podrás enviar a Pulso los mensajes de tu banco con Atajos, y solo esos."
                )
                block(
                    "Gmail, solo si lo conectas",
                    "El permiso de Google cubre técnicamente todo tu buzón, pero Pulso solo busca correos de Nequi, revisa sus encabezados y lee completos únicamente los de movimientos verificados. Solo guarda el monto, la fecha, el comercio o la persona, tu dirección de Gmail y el identificador de cada correo. El texto de los correos no se guarda ni se envía a nadie."
                )
                block("Tú decides", "Puedes borrar todos tus datos cuando quieras desde Ajustes.")
            }
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Cómo protegemos tus datos")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func block(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title).font(.headline)
            Text(body).font(.body)
        }
        .accessibilityElement(children: .combine)
    }
}
