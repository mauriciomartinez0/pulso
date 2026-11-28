import Foundation
import PulsoCore

/// One parsed email waiting to be stored. Holds no email text.
struct ImportCandidate: Sendable {
    let movement: ParsedMovement
    let receivedAt: Date
}

/// Reads new Nequi emails and hands the parsed movements to an `EmailImporter`.
/// Email content only lives in memory while it is being parsed.
actor GmailSync {
    static let firstSyncInterval: TimeInterval = 60 * 24 * 60 * 60
    static let overlap: TimeInterval = 2 * 24 * 60 * 60
    static let maxMessagesPerRun = 500
    /// `GmailAPI.envelope` prefixes Gmail message IDs with this to build external IDs.
    private static let externalIDPrefix = "gmail:"
    private static let maxPages = 10
    private static let batchSize = 8
    private static let nequiTimeZone = TimeZone(identifier: "America/Bogota") ?? .current

    private let client: GmailClient

    init(client: GmailClient = GmailClient()) {
        self.client = client
    }

    /// Returns how many movements were added. Work done before an error is kept.
    func run(into importer: EmailImporter) async throws -> Int {
        let started = Date.now
        let cursor = try await importer.cursor()
        let after = cursor.map { $0.addingTimeInterval(-Self.overlap) } ?? started.addingTimeInterval(-Self.firstSyncInterval)
        let known = try await importer.knownExternalIDs()

        var seen = Set<String>()
        var newIDs: [String] = []
        var pageToken: String?
        for _ in 0..<Self.maxPages {
            let page = try await client.list(query: GmailAPI.listQuery(after: after), pageToken: pageToken)
            for id in page.ids where seen.insert(id).inserted && !known.contains(Self.externalIDPrefix + id) && Self.isSafeID(id) {
                newIDs.append(id)
            }
            pageToken = page.nextPageToken
            if pageToken == nil { break }
        }

        // Oldest first, so that when the cap cuts the run short the next one continues from there.
        let pending = Array(newIDs.reversed().prefix(Self.maxMessagesPerRun))
        var imported = 0
        var lastReceived: Date?
        for start in stride(from: 0, to: pending.count, by: Self.batchSize) {
            let ids = pending[start..<min(start + Self.batchSize, pending.count)]
            let batch = try await fetch(Array(ids))
            if let newest = batch.newest { lastReceived = max(lastReceived ?? newest, newest) }
            imported += try await importer.insert(batch.candidates, now: .now)
        }

        let isComplete = pending.count == newIDs.count && pageToken == nil
        try await importer.finish(cursor: isComplete ? started : (lastReceived ?? cursor), at: .now)
        return imported
    }

    private struct Batch {
        var candidates: [ImportCandidate] = []
        var newest: Date?
    }

    private func fetch(_ ids: [String]) async throws -> Batch {
        let client = client
        let parsed = try await withThrowingTaskGroup(of: (Date, ParsedMovement?)?.self) { group in
            for id in ids {
                group.addTask {
                    guard let data = try await client.message(id: id) else { return nil }
                    return Self.parse(data)
                }
            }
            var results: [(Date, ParsedMovement?)] = []
            for try await result in group {
                if let result { results.append(result) }
            }
            return results
        }
        var batch = Batch()
        for (receivedAt, movement) in parsed.sorted(by: { $0.0 < $1.0 }) {
            batch.newest = receivedAt
            if let movement {
                batch.candidates.append(ImportCandidate(movement: movement, receivedAt: receivedAt))
            }
        }
        return batch
    }

    /// `nil` for an unreadable message; a `nil` movement for a readable one that is not a movement
    /// or whose sender is not verified as Nequi.
    private static func parse(_ json: Data) -> (Date, ParsedMovement?)? {
        guard let envelope = try? GmailAPI.envelope(fromMessageJSON: json) else { return nil }
        guard NequiEmailParser.isTrustedSender(
            from: envelope.from,
            authenticationResults: envelope.authenticationResults
        ) else { return (envelope.receivedAt, nil) }
        return (envelope.receivedAt, NequiEmailParser.parse(envelope, timeZone: nequiTimeZone))
    }

    /// Gmail IDs are hexadecimal; anything else never reaches a URL path.
    private static func isSafeID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        }
    }
}
