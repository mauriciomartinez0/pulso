import Foundation

/// What is kept from a Nequi notification.
public struct NotificationMovement: Sendable, Equatable {
    public var kind: TransactionKind
    public var amount: Money
    public var method: PaymentMethod
}

/// Reads the text of a Nequi push notification handed over by a Shortcuts automation.
/// Only formats seen on a real phone are recognized; anything else goes to review.
public enum NequiNotificationParser {
    private static let amount = "\\$ ?([0-9][0-9.]*(?:,[0-9]{1,2})?)"

    public static func parse(_ text: String) -> NotificationMovement? {
        let text = EmailText.normalize(String(MessageIntake.boundedText(text)))
        guard text.matchCount(amount) == 1,
              let c = text.captures("\\bTe enviaron \(amount)\\.? Entra a tu app y revisa tu saldo\\b"),
              let money = try? MoneyFormatter.parseKeypadInput(c[0].trimmingCharacters(in: CharacterSet(charactersIn: ".,"))),
              money.isPositive else { return nil }
        let isBreB = text.captures("\\bBre-?B\\b") != nil
        return NotificationMovement(kind: .income, amount: money, method: isBreB ? .breb : .transfer)
    }

    /// True when an unrecognized text mentions money, so it is worth reviewing (codes and news are not).
    public static func mentionsAmount(_ text: String) -> Bool {
        EmailText.normalize(String(MessageIntake.boundedText(text))).captures(amount) != nil
    }
}
