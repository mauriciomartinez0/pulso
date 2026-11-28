import AppIntents
import Foundation
import PulsoCore
import SwiftData
import WidgetKit

/// Runs in the background from a Shortcuts "Notification" automation for the Nequi app (iOS 27).
/// Known formats become movements; other texts that mention money only count in "Por revisar".
/// The notification text is never stored.
struct LogNequiNotificationIntent: AppIntent {
    static let title: LocalizedStringResource = "Registrar notificación de Nequi"
    static let description = IntentDescription("Registra en Pulso el movimiento de una notificación de Nequi.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Texto de la notificación")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Registrar notificación \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        SharedStore.removeSpikeStore()
        let context = try SharedStore.container().mainContext
        let now = Date.now

        guard let movement = NequiNotificationParser.parse(text) else {
            guard NequiNotificationParser.mentionsAmount(text) else {
                return .result(value: String(localized: "La notificación no es un movimiento"))
            }
            try PendingMessageStore.record(sender: "Nequi", at: now, in: context)
            return .result(value: String(localized: "Notificación guardada en Pulso para revisar"))
        }

        var transaction = CoreTransaction(
            amount: movement.amount,
            kind: movement.kind,
            date: now,
            categoryID: DefaultCategories.transfersID,
            source: .message
        )
        // It may be a repeat or a second real movement: keep it and let the user decide.
        let range = Dedupe.searchRange(around: now)
        let (from, to, amount) = (range.lowerBound, range.upperBound, movement.amount.minorUnits)
        let nearby = try context.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate {
            $0.deletedAt == nil && $0.amountMinor == amount && $0.date >= from && $0.date <= to
        }))
        let fingerprint = DedupeFingerprint(transaction)
        if nearby.contains(where: { Dedupe.isLikelyDuplicate(fingerprint, of: DedupeFingerprint($0.value)) }) {
            transaction.status = .needsReview
        }
        let record = TransactionRecord(transaction)
        context.insert(record)
        do {
            try context.save()
        } catch {
            context.delete(record)
            throw error
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result(value: String(localized: "Movimiento de Nequi registrado"))
    }
}

/// Counts a bank message in "Por revisar" without its text, within `MessageIntake`'s limits.
enum PendingMessageStore {
    @MainActor
    static func record(sender: String?, at now: Date, in context: ModelContext) throws {
        let senderName = MessageIntake.normalizedSender(sender)
        var latest = FetchDescriptor<PendingMessage>(sortBy: [SortDescriptor(\.receivedAt, order: .reverse)])
        latest.fetchLimit = 1
        let previous = try context.fetch(latest).first
        guard MessageIntake.shouldRecord(
            sender: senderName, at: now, previousSender: previous?.sender, previousDate: previous?.receivedAt
        ) else { return }

        let existingCount = try context.fetchCount(FetchDescriptor<PendingMessage>())
        let overflow = MessageIntake.overflowAfterInsert(existingCount: existingCount)
        if overflow > 0 {
            var oldest = FetchDescriptor<PendingMessage>(sortBy: [SortDescriptor(\.receivedAt, order: .forward)])
            oldest.fetchLimit = overflow
            for message in try context.fetch(oldest) { context.delete(message) }
        }
        context.insert(PendingMessage(receivedAt: now, sender: senderName))
        try context.save()
    }
}
