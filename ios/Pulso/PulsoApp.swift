import SwiftData
import SwiftUI

@main
struct PulsoApp: App {
    @State private var app = AppModel()
    @State private var toasts = ToastCenter()

    init() {
        SharedStore.removeSpikeStore()
        // Idempotent; a failure here only means defaults appear on the next launch.
        try? StoreSeeder.seedDefaultCategories(in: SharedStore.container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            StoreHost()
                .environment(app)
                .environment(toasts)
        }
    }
}

/// Injects the current store; a new container (after erasing all data) rebuilds every view so no
/// query or context keeps pointing at the deleted store.
struct StoreHost: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        RootView()
            .modelContainer(app.container)
            .id(ObjectIdentifier(app.container))
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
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
            OnboardingView {
                hasSeenOnboarding = true
                app.isOnboardingPresented = false
            }
        }
        .alert("No se pudo guardar", isPresented: $app.saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Intenta de nuevo. Si el problema sigue, reinicia la app.")
        }
        .sensoryFeedback(trigger: app.haptic) { _, new in new?.feedback }
        .onOpenURL { app.handle(url: $0) }
        .onAppear {
            if !hasSeenOnboarding { app.isOnboardingPresented = true }
        }
    }
}
