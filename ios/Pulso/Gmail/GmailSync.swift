import Foundation
import PulsoCore

/// One parsed email waiting to be stored. Holds no email text.
struct ImportCandidate: Sendable {
    let movement: ParsedMovement
    let receivedAt: Date
    /// False when the email was not addressed to the connected account (it may have been re-sent).
    let isAddressedToAccount: Bool
}

/// What one group of messages turned into.
struct SyncBatch: Sendable {
    var candidates: [ImportCandidate] = []
    /// External IDs of verified movement emails that could not be read.
    var unreadable: [String] = []
    /// Gmail IDs that were answered (also when ignored or gone).
    var processed: [String] = []
    /// Gmail IDs whose download failed even after retrying.
    var failed: [String] = []
    /// Newest `internalDate` seen.
    var newest: Date?
}

struct SyncResult: Sendable, Equatable {
    var imported = 0
    var unreadable = 0

    static func += (lhs: inout SyncResult, rhs: SyncResult) {
        lhs.imported += rhs.imported
        lhs.unreadable += rhs.unreadable
    }
}

/// Reads new Nequi emails and hands the parsed movements to an `EmailImporter`.
///
/// Headers are read first (`format=metadata`); the body is downloaded only for movement emails whose
/// sender is verified. Email content only lives in memory while it is being parsed.
actor GmailSync {
    static let maxMessagesPerRun = 500
    /// `GmailAPI.envelope` prefixes Gmail message IDs with this to build external IDs.
    static let externalIDPrefix = "gmail:"
    private static let maxPages = 200
    private static let batchSize = 8
    private static let maxConsecutiveFailures = 10
    private static let nequiTimeZone = TimeZone(identifier: "America/Bogota") ?? .current
    /// Serial, so parsing never takes more than one thread and stays off the cooperative pool.
    private static let parseQueue = DispatchQueue(label: "com.mauromm.pulso.email-parse", qos: .utility)

    private let client: GmailClient

    init(client: GmailClient = GmailClient()) {
        self.client = client
    }

    /// Work done before an error is kept, and the next run continues from there.
    func run(account: String, into importer: EmailImporter) async throws -> SyncResult {
        let plan = try await importer.begin(account: account, now: .now)
        let listed = try await listAll(after: plan.after)

        // Gmail lists newest first. Oldest first means everything before the last processed message
        // is done, so an interrupted or capped run can resume from it.
        let skipped = plan.knownExternalIDs
        let retries = Set(plan.retryIDs)
        let fresh = listed.reversed().filter {
            !retries.contains($0) && !skipped.contains(Self.externalIDPrefix + $0)
        }
        let pending = Array(fresh.prefix(Self.maxMessagesPerRun))

        var result = SyncResult()
        result += try await process(plan.retryIDs, account: account, advancesResumePoint: false, into: importer)
        result += try await process(pending, account: account, advancesResumePoint: true, into: importer)
        try await importer.finish(isComplete: pending.count == fresh.count, plan: plan, now: .now)
        return result
    }

    /// Every matching ID. Never stops early in silence: the oldest are on the last page.
    private func listAll(after: Date) async throws -> [String] {
        let query = GmailAPI.listQuery(after: after)
        var ids: [String] = []
        var seen = Set<String>()
        var pageToken: String?
        for _ in 0..<Self.maxPages {
            let page = try await client.list(query: query, pageToken: pageToken)
            for id in page.ids where Self.isSafeID(id) && seen.insert(id).inserted { ids.append(id) }
            guard let next = page.nextPageToken, next != pageToken else { return ids }
            pageToken = next
        }
        throw GmailError.invalidResponse
    }

    private func process(
        _ ids: [String],
        account: String,
        advancesResumePoint: Bool,
        into importer: EmailImporter
    ) async throws -> SyncResult {
        var result = SyncResult()
        var consecutiveFailures = 0
        for start in stride(from: 0, to: ids.count, by: Self.batchSize) {
            let slice = Array(ids[start..<min(start + Self.batchSize, ids.count)])
            let batch = try await fetch(slice, account: account)
            try Task.checkCancellation()
            result += try await importer.record(batch, advancesResumePoint: advancesResumePoint, now: .now)
            consecutiveFailures = batch.processed.isEmpty ? consecutiveFailures + batch.failed.count : 0
            // Gmail itself is failing, not a single message.
            guard consecutiveFailures < Self.maxConsecutiveFailures else { throw GmailError.server }
        }
        return result
    }

    private enum Outcome: Sendable {
        case gone
        case ignored(Date?)
        case movement(ImportCandidate)
        case unreadable(String, Date)
        case failed
    }

    private func fetch(_ ids: [String], account: String) async throws -> SyncBatch {
        let client = client
        return try await withThrowingTaskGroup(of: (String, Outcome).self) { group in
            for id in ids {
                group.addTask { (id, try await Self.outcome(of: id, account: account, client: client)) }
            }
            var batch = SyncBatch()
            for try await (id, outcome) in group {
                var date: Date?
                switch outcome {
                case .failed:
                    batch.failed.append(id)
                    continue
                case .gone:
                    break
                case .ignored(let received):
                    date = received
                case .movement(let candidate):
                    batch.candidates.append(candidate)
                    date = candidate.receivedAt
                case .unreadable(let externalID, let received):
                    batch.unreadable.append(externalID)
                    date = received
                }
                batch.processed.append(id)
                if let date { batch.newest = max(batch.newest ?? date, date) }
            }
            batch.candidates.sort { $0.receivedAt < $1.receivedAt }
            return batch
        }
    }

    private static func outcome(of id: String, account: String, client: GmailClient) async throws -> Outcome {
        do {
            guard let headers = try await client.message(id: id, format: .metadata) else { return .gone }
            let first = try await offPool { readHeaders(headers, id: id) }
            guard first.isVerifiedMovement, let received = first.receivedAt else { return .ignored(first.receivedAt) }

            let externalID = externalIDPrefix + id
            let full: Data?
            do {
                full = try await client.message(id: id, format: .full)
            } catch GmailError.tooLarge {
                return .unreadable(externalID, received)
            }
            guard let full else { return .gone }
            return try await offPool { readMovement(full, id: id, account: account, receivedAt: received) }
        } catch let error as GmailError {
            switch error {
            case .server, .invalidResponse, .tooLarge: return .failed
            default: throw error
            }
        }
    }

    private struct Headers: Sendable {
        var receivedAt: Date?
        var isVerifiedMovement = false
    }

    private static func readHeaders(_ json: Data, id: String) -> Headers {
        guard let envelope = try? GmailAPI.envelope(fromMessageJSON: json) else {
            return Headers(receivedAt: internalDate(json))
        }
        return Headers(receivedAt: envelope.receivedAt, isVerifiedMovement: isVerifiedMovement(envelope, id: id))
    }

    /// The full message is checked again: only what is parsed may be trusted.
    private static func readMovement(_ json: Data, id: String, account: String, receivedAt: Date) -> Outcome {
        guard let envelope = try? GmailAPI.envelope(fromMessageJSON: json) else {
            return .unreadable(externalIDPrefix + id, receivedAt)
        }
        guard isVerifiedMovement(envelope, id: id) else { return .ignored(envelope.receivedAt) }
        guard let movement = NequiEmailParser.parse(envelope, timeZone: nequiTimeZone) else {
            return .unreadable(envelope.messageID, envelope.receivedAt)
        }
        return .movement(ImportCandidate(
            movement: movement,
            receivedAt: envelope.receivedAt,
            isAddressedToAccount: NequiEmailParser.isAddressed(to: envelope.to, account: account)
        ))
    }

    private static func isVerifiedMovement(_ envelope: EmailEnvelope, id: String) -> Bool {
        envelope.messageID == externalIDPrefix + id
            && NequiEmailParser.isMovementSubject(envelope.subject)
            && NequiEmailParser.isTrustedSender(from: envelope.from, authenticationResults: envelope.authenticationResults)
    }

    /// The date of a message whose envelope was rejected, so it can't hold the resume point back.
    private static func internalDate(_ json: Data) -> Date? {
        struct Message: Decodable { let internalDate: String }
        guard let message = try? JSONDecoder().decode(Message.self, from: json),
              let milliseconds = Int64(message.internalDate) else { return nil }
        return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    private static func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async throws -> T {
        try Task.checkCancellation()
        return await withCheckedContinuation { continuation in
            parseQueue.async { continuation.resume(returning: work()) }
        }
    }

    /// Gmail IDs are hexadecimal; anything else never reaches a URL path.
    private static func isSafeID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 64 && id.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        }
    }
}
