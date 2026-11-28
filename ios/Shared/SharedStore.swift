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

    @MainActor private static var openContainer: ModelContainer?

    /// The app process's container (app UI and App Intents), opened on first use and replaced by
    /// `eraseAllData()`. Throws if the store can't be opened; nothing is ever deleted because of that.
    /// The widget opens its own container with `makeContainer()`.
    @MainActor
    static func container() throws -> ModelContainer {
        if let openContainer { return openContainer }
        try adoptPrivateStore()
        let container = try makeContainer()
        openContainer = container
        return container
    }

    /// Store file name ("Pulso.store"). The Phase 1a spike used SwiftData's "default.store";
    /// a new name avoids migrating spike data (see `removeSpikeStore`).
    private static let storeName = "Pulso"

    static func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            TransactionRecord.self,
            CategoryRecord.self,
            BudgetRecord.self,
            PendingMessage.self,
            SyncStateRecord.self,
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
        return try ModelContainer(for: schema, configurations: configuration)
    }

    /// Directories where a store may live: the App Group container and the private fallback.
    private static var storeDirectories: [URL] {
        var directories: [URL] = []
        if let group = groupContainerURL {
            directories.append(group.appending(path: "Library/Application Support", directoryHint: .isDirectory))
        }
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            directories.append(support)
        }
        return directories
    }

    /// The widget must not create the store: an empty one would hide the app's data.
    static var storeExists: Bool {
        guard let directory = storeDirectories.first else { return false }
        return FileManager.default.fileExists(atPath: directory.appending(path: storeName + ".store").path(percentEncoded: false))
    }

    /// Builds signed without the App Group keep the store in the app's private container. The first
    /// time the group is available, that store is copied there. The original is left in place.
    /// Throws rather than opening an empty store over existing data.
    private static func adoptPrivateStore() throws {
        let files = FileManager.default
        let directories = storeDirectories
        guard usesAppGroup, directories.count == 2, !storeExists else { return }
        let source = directories[1].appending(path: storeName + ".store").path(percentEncoded: false)
        let target = directories[0].appending(path: storeName + ".store").path(percentEncoded: false)
        guard files.fileExists(atPath: source) else { return }
        try files.createDirectory(at: directories[0], withIntermediateDirectories: true)
        // The main file goes last, so an interrupted copy is started again. "-shm" is rebuilt by SQLite.
        for suffix in ["-wal", ""] where files.fileExists(atPath: source + suffix) {
            let partial = target + suffix + ".partial"
            try? files.removeItem(atPath: partial)
            try files.copyItem(atPath: source + suffix, toPath: partial)
            try? files.removeItem(atPath: target + suffix)
            try files.moveItem(atPath: partial, toPath: target + suffix)
        }
    }

    /// Removes `<name>`, `<name>-wal` and `<name>-shm` from every store directory. Best effort.
    private static func removeStoreFiles(named fileName: String, extraURLs: [URL] = []) {
        var urls = storeDirectories.map { $0.appending(path: fileName, directoryHint: .notDirectory) }
        urls.append(contentsOf: extraURLs)
        for url in Set(urls) {
            for suffix in ["", "-wal", "-shm"] {
                let file = URL(fileURLWithPath: url.path(percentEncoded: false) + suffix)
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// Deletes the Phase 1a spike store, which held raw message text. Best effort, idempotent.
    static func removeSpikeStore() {
        removeStoreFiles(named: "default.store")
    }

    /// "Borrar todos los datos": deletes every row, then removes the store files (including the
    /// WAL and shared-memory files, so deleted rows can't be recovered from free pages), opens a
    /// fresh container and seeds the default categories. Callers must switch their views to the
    /// returned container.
    @MainActor
    static func eraseAllData() throws -> ModelContainer {
        let old = try container()
        let context = old.mainContext
        try context.delete(model: TransactionRecord.self)
        try context.delete(model: BudgetRecord.self)
        try context.delete(model: PendingMessage.self)
        try context.delete(model: SyncStateRecord.self)
        try context.delete(model: CategoryRecord.self)
        try context.save()

        removeStoreFiles(named: storeName + ".store", extraURLs: old.configurations.map(\.url))

        openContainer = nil
        let fresh = try container()
        try StoreSeeder.seedDefaultCategories(in: fresh.mainContext)
        return fresh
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
