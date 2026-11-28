import Foundation
import PulsoCore
import SwiftData

/// The SwiftData store shared by the app, its App Intents and the widget through the App Group.
/// The group ID is derived from the running bundle ID so xtool's rewritten IDs work (ADR-0005).
enum SharedStore {
    static let groupIdentifier: String? = Bundle.main.bundleIdentifier
        .flatMap(AppGroup.identifier(forBundleID:))

    static var groupContainerURL: URL? {
        groupIdentifier.flatMap {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    }

    /// True when the store lives in the App Group container (false means a private fallback).
    static let usesAppGroup: Bool = groupContainerURL != nil

    static let container: ModelContainer = makeContainer()

    /// Store file name ("Pulso.store"). The Phase 1a spike used SwiftData's "default.store";
    /// a new name avoids migrating spike data (see `removeSpikeStore`).
    private static let storeName = "Pulso"

    private static func makeContainer() -> ModelContainer {
        let schema = Schema([
            TransactionRecord.self,
            CategoryRecord.self,
            BudgetRecord.self,
            PendingMessage.self,
        ])
        let configuration: ModelConfiguration
        if let groupIdentifier, usesAppGroup {
            configuration = ModelConfiguration(
                storeName,
                schema: schema,
                groupContainer: .identifier(groupIdentifier),
                cloudKitDatabase: .none
            )
        } else {
            configuration = ModelConfiguration(storeName, schema: schema, groupContainer: .none, cloudKitDatabase: .none)
        }
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // Never include store contents in the message.
            fatalError("Could not open the shared store.")
        }
    }

    /// Deletes the Phase 1a spike store, which held raw message text. Best effort, idempotent.
    static func removeSpikeStore() {
        var directories: [URL] = []
        if let group = groupContainerURL {
            directories.append(group.appending(path: "Library/Application Support", directoryHint: .isDirectory))
        }
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            directories.append(support)
        }
        for directory in directories {
            for suffix in ["", "-shm", "-wal"] {
                let url = directory.appending(path: "default.store" + suffix, directoryHint: .notDirectory)
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

enum StoreSeeder {
    /// Inserts any default category that is missing, by its stable `default.*` ID. Existing
    /// categories (renamed, recolored or hidden by the user) are left untouched.
    static func seedDefaultCategories(in context: ModelContext) throws {
        let existing = Set(try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.id))
        var inserted = false
        for category in DefaultCategories.all where !existing.contains(category.id.rawValue) {
            context.insert(CategoryRecord(category))
            inserted = true
        }
        if inserted { try context.save() }
    }
}
