import Observation
import PulsoCore
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

/// App-wide UI state: selected tab, global sheets, Movimientos filter, haptics.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable {
        case home, transactions, budgets, settings
    }

    struct HapticEvent: Equatable {
        let id = UUID()
        let feedback: SensoryFeedback
    }

    var selectedTab: Tab = .home
    /// The store the UI reads; `nil` when it can't be opened. Replaced after "Borrar todos los
    /// datos"; views are rebuilt for it.
    var container: ModelContainer? = try? SharedStore.container()
    var isEntryPresented = false
    var isOnboardingPresented = false
    /// Ajustes → Conexiones → Gmail, when opened from elsewhere (onboarding).
    var isGmailScreenPresented = false
    var saveFailed = false
    /// A message that must not be missed, shown as an app-level alert.
    var notice: String?
    var haptic: HapticEvent?
    /// Movimientos filter; lives here so Inicio can open Movimientos pre-filtered.
    var transactionsFilter = TransactionFilter.default(currentMonth: Month(containing: .now))

    func reopenStore() {
        container = try? SharedStore.container()
        if let container { try? StoreSeeder.seedDefaultCategories(in: container.mainContext) }
    }

    func play(_ feedback: SensoryFeedback) {
        haptic = HapticEvent(feedback: feedback)
    }

    func showTransactions(categoryID: CategoryID?) {
        transactionsFilter = TransactionFilter(month: Month(containing: .now), categoryID: categoryID)
        selectedTab = .transactions
    }

    func showGmailConnection() {
        selectedTab = .settings
        isGmailScreenPresented = true
    }

    /// `pulso://nuevo` opens the entry sheet; `pulso://inicio` shows Inicio.
    func handle(url: URL) {
        guard url.scheme == "pulso" else { return }
        switch url.host() {
        case "nuevo":
            selectedTab = .home
            isEntryPresented = true
        case "inicio":
            selectedTab = .home
        default:
            break
        }
    }
}

/// One toast at a time (design spec §5.3).
@MainActor
@Observable
final class ToastCenter {
    struct Item: Identifiable, Equatable {
        let id = UUID()
        let message: String
        let systemImage: String?
        let actionTitle: String?
        let action: (@MainActor () -> Void)?

        static func == (lhs: Item, rhs: Item) -> Bool { lhs.id == rhs.id }
    }

    private(set) var current: Item?
    private var dismissTask: Task<Void, Never>?

    func show(
        _ message: String,
        systemImage: String? = nil,
        actionTitle: String? = String(localized: "Deshacer"),
        action: (@MainActor () -> Void)? = nil
    ) {
        let item = Item(
            message: message,
            systemImage: systemImage,
            actionTitle: action == nil ? nil : actionTitle,
            action: action
        )
        current = item
        UIAccessibility.post(notification: .announcement, argument: message)
        dismissTask?.cancel()
        let seconds: UInt64 = UIAccessibility.isVoiceOverRunning ? 6 : 4
        let id = item.id
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.dismiss(id)
        }
    }

    func performAction() {
        let action = current?.action
        dismiss()
        action?()
    }

    func dismiss(_ id: UUID? = nil) {
        if let id, current?.id != id { return }
        current = nil
    }
}

/// Persistence helpers shared by screens. Every successful save refreshes the widget.
@MainActor
enum StoreActions {
    /// Saves and reloads widget timelines. Returns false (and flags the app-level alert) on failure.
    @discardableResult
    static func save(_ context: ModelContext, app: AppModel?) -> Bool {
        do {
            try context.save()
            WidgetCenter.shared.reloadAllTimelines()
            return true
        } catch {
            context.rollback()
            app?.saveFailed = true
            return false
        }
    }

    /// Soft-deletes a transaction and offers undo.
    static func delete(_ record: TransactionRecord, context: ModelContext, app: AppModel, toasts: ToastCenter) {
        let now = Date.now
        record.deletedAt = now
        record.updatedAt = now
        guard save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        toasts.show(String(localized: "Movimiento eliminado")) {
            record.deletedAt = nil
            record.updatedAt = .now
            if save(context, app: app) { app.play(.impact(weight: .light)) }
        }
    }

    /// Copy dated now (design spec §4.2.3 "Duplicar"); returns the new record to open for editing.
    static func duplicate(_ record: TransactionRecord, context: ModelContext, app: AppModel) -> TransactionRecord? {
        let now = Date.now
        var copy = record.value
        copy.id = UUID()
        copy.date = now
        copy.source = .manual
        copy.status = .confirmed
        copy.cardLast4 = nil
        copy.rawTextEncrypted = nil
        copy.externalID = nil
        copy.createdAt = now
        copy.updatedAt = now
        let duplicate = TransactionRecord(copy)
        context.insert(duplicate)
        return save(context, app: app) ? duplicate : nil
    }

    static func softDeleteBudgets(of categoryID: CategoryID, context: ModelContext) throws -> [BudgetRecord] {
        let raw = categoryID.rawValue
        let records = try context.fetch(FetchDescriptor<BudgetRecord>(
            predicate: #Predicate { $0.categoryID == raw && $0.deletedAt == nil }
        ))
        let now = Date.now
        for record in records {
            record.deletedAt = now
            record.updatedAt = now
        }
        return records
    }

    /// Deletes a category's budgets (all months) with undo.
    static func deleteBudget(of categoryID: CategoryID, context: ModelContext, app: AppModel, toasts: ToastCenter) {
        guard let records = try? softDeleteBudgets(of: categoryID, context: context) else {
            app.saveFailed = true
            return
        }
        guard save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        toasts.show(String(localized: "Presupuesto eliminado")) {
            for record in records {
                record.deletedAt = nil
                record.updatedAt = .now
            }
            if save(context, app: app) { app.play(.impact(weight: .light)) }
        }
    }

    /// "Borrar todos los datos": deletes the store files and switches the UI to a fresh store
    /// with the default categories (see `SharedStore.eraseAllData`). Gmail syncs are stopped first so
    /// none can write into the new store; then the Gmail tokens are removed whether or not the store
    /// could be erased. The caller revokes the returned tokens.
    static func eraseAll(app: AppModel) async -> (storeErased: Bool, tokens: GmailController.RemovedTokens) {
        let gmail = GmailController.shared
        gmail.invalidate()
        let storeErased: Bool
        do {
            app.container = try SharedStore.eraseAllData()
            storeErased = true
        } catch {
            app.container = try? SharedStore.container()
            storeErased = false
        }
        WidgetCenter.shared.reloadAllTimelines()
        return (storeErased, await gmail.removeTokens())
    }

    /// Marks a movement from "Por revisar" as correct.
    static func confirm(_ record: TransactionRecord, context: ModelContext, app: AppModel, toasts: ToastCenter) {
        let previous = record.statusRaw
        record.statusRaw = TransactionStatus.confirmed.rawValue
        record.updatedAt = .now
        guard save(context, app: app) else { return }
        app.play(.success)
        toasts.show(String(localized: "Movimiento confirmado")) {
            record.statusRaw = previous
            record.updatedAt = .now
            if save(context, app: app) { app.play(.impact(weight: .light)) }
        }
    }
}

/// Last category used in the entry sheet (app-private preference).
enum EntryPreferences {
    static let lastUsedCategoryKey = "lastUsedCategoryID"
    static let hasSeenOnboardingKey = "hasSeenOnboarding"
}
