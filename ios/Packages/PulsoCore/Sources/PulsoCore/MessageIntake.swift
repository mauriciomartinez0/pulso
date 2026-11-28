import Foundation

/// Limits for messages arriving from the Shortcuts automation before the Phase 2 parser exists.
public enum MessageIntake {
    /// At most this many pending messages are kept; older ones are dropped first.
    public static let maxPendingMessages = 200
    /// A message from the same sender within this interval is treated as a repeat and not recorded.
    public static let debounceInterval: TimeInterval = 5
    /// Only this many UTF-8 bytes of the incoming text are ever looked at.
    public static let maxTextBytes = 1024
    /// Sender names are stored truncated to this many characters.
    public static let maxSenderLength = 40

    /// Trimmed sender, truncated to `maxSenderLength`; `nil` when blank.
    public static func normalizedSender(_ sender: String?) -> String? {
        guard let trimmed = sender?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxSenderLength))
    }

    /// The longest prefix of `text` (whole characters) that fits in `maxTextBytes` UTF-8 bytes.
    public static func boundedText(_ text: String) -> Substring {
        var bytes = 0
        var end = text.startIndex
        for index in text.indices {
            let size = text[index].utf8.count
            if bytes + size > maxTextBytes { break }
            bytes += size
            end = text.index(after: index)
        }
        return text[..<end]
    }

    /// False when the previous message came from the same (normalized) sender less than
    /// `debounceInterval` ago, e.g. an automation that fired twice for one SMS.
    public static func shouldRecord(sender: String?, at date: Date, previousSender: String?, previousDate: Date?) -> Bool {
        guard let previousDate else { return true }
        guard normalizedSender(sender) == normalizedSender(previousSender) else { return true }
        return abs(date.timeIntervalSince(previousDate)) >= debounceInterval
    }

    /// How many of the oldest messages to delete so that, after inserting one, at most
    /// `maxPendingMessages` remain.
    public static func overflowAfterInsert(existingCount: Int) -> Int {
        max(0, existingCount + 1 - maxPendingMessages)
    }
}
