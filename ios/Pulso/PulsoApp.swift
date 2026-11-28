import SwiftData
import SwiftUI

@main
struct PulsoApp: App {
    @State private var app = AppModel()
    @State private var toasts = ToastCenter()
    @State private var gmail = GmailController.shared

    init() {
        SharedStore.removeSpikeStore()
        // Idempotent; a failure here only means defaults appear on the next launch.
        if let container = try? SharedStore.container() {
            try? StoreSeeder.seedDefaultCategories(in: container.mainContext)
        }
    }

    var body: some Scene {
        WindowGroup {
            StoreHost()
                .environment(app)
                .environment(toasts)
                .environment(gmail)
        }
        .backgroundTask(.appRefresh(GmailController.backgroundTaskID)) {
            await GmailController.shared.backgroundRefresh()
        }
    }
}

/// Injects the current store; a new container (after erasing all data) rebuilds every view so no
/// query or context keeps pointing at the deleted store.
struct StoreHost: View {
    @Environment(AppModel.self) private var app

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let container = app.container {
            RootView()
                .modelContainer(container)
                .id(ObjectIdentifier(container))
        } else {
            // The store could not be opened (damaged, or before the first unlock). Nothing is deleted.
            LoadErrorView { app.reopenStore() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { app.reopenStore() }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(GmailController.self) private var gmail
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(EntryPreferences.hasSeenOnboardingKey) private var hasSeenOnboarding = false

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.selectedTab) {
            HomeView()
                .tabItem { Label("Inicio", systemImage: "house") }
                .tag(AppModel.Tab.home)
            TransactionsView()
                .tabItem { Label("Movimientos", systemImage: "list.bullet.rectangle") }
                .tag(AppModel.Tab.transactions)
            BudgetsView()
                .tabItem { Label("Presupuestos", systemImage: "chart.pie") }
                .tag(AppModel.Tab.budgets)
            SettingsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
                .tag(AppModel.Tab.settings)
        }
        .sheet(isPresented: $app.isEntryPresented) {
            ManualEntrySheet()
                .environment(app)
                .environment(toasts)
        }
        .fullScreenCover(isPresented: $app.isOnboardingPresented) {
            OnboardingView { connectsGmail in
                hasSeenOnboarding = true
                app.isOnboardingPresented = false
                if connectsGmail { app.showGmailConnection() }
            }
            .environment(gmail)
        }
        .alert("No se pudo guardar", isPresented: $app.saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Intenta de nuevo. Si el problema sigue, reinicia la app.")
        }
        .alert(
            "Gmail",
            isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } }),
            presenting: app.notice
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { text in
            Text(verbatim: text)
        }
        .sensoryFeedback(trigger: app.haptic) { _, new in new?.feedback }
        .onOpenURL { app.handle(url: $0) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                Task { await GmailToasts.syncAutomatically(gmail: gmail, app: app, toasts: toasts) }
            case .background:
                gmail.scheduleBackgroundRefresh()
            default:
                break
            }
        }
        .onAppear {
            if !hasSeenOnboarding { app.isOnboardingPresented = true }
        }
    }
}
