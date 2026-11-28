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

    private static func makeContainer() -> ModelContainer {
        let schema = Schema([SpikeEntry.self])
        let configuration: ModelConfiguration
        if let groupIdentifier, usesAppGroup {
            configuration = ModelConfiguration(schema: schema, groupContainer: .identifier(groupIdentifier))
        } else {
            configuration = ModelConfiguration(schema: schema, groupContainer: .none)
        }
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Could not open the shared store: \(error)")
        }
    }
}
