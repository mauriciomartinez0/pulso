import Foundation

/// An email as the parser needs it. Never persisted.
public struct EmailEnvelope: Sendable {
    public var messageID: String
    public var from: String
    public var subject: String
    public var receivedAt: Date
    public var text: String
    /// Value of the topmost `Authentication-Results` header, the one Gmail itself adds.
    public var authenticationResults: String?

    public init(messageID: String, from: String, subject: String, receivedAt: Date, text: String, authenticationResults: String?) {
        self.messageID = messageID
        self.from = from
        self.subject = subject
        self.receivedAt = receivedAt
        self.text = text
        self.authenticationResults = authenticationResults
    }
}

public enum PaymentMethod: String, Sendable, Codable {
    case breb, bill, pse, card, transfer, other
}

/// What is kept from an email: no references, contract numbers, phones, addresses or codes.
public struct ParsedMovement: Sendable, Equatable {
    public var externalID: String
    public var kind: TransactionKind
    public var amount: Money
    public var counterparty: String?
    public var merchant: String?
    public var breBKey: String?
    public var occurredAt: Date
    public var method: PaymentMethod
    public var suggestedCategoryID: CategoryID?
    public var confidence: Double

    public init(
        externalID: String, kind: TransactionKind, amount: Money, counterparty: String? = nil, merchant: String? = nil,
        breBKey: String? = nil, occurredAt: Date, method: PaymentMethod, suggestedCategoryID: CategoryID? = nil, confidence: Double
    ) {
        self.externalID = externalID
        self.kind = kind
        self.amount = amount
        self.counterparty = counterparty
        self.merchant = merchant
        self.breBKey = breBKey
        self.occurredAt = occurredAt
        self.method = method
        self.suggestedCategoryID = suggestedCategoryID
        self.confidence = confidence
    }
}

/// Reads Nequi movement emails (ADR-0010). Formats are covered by `parser-spec/fixtures/nequi-email`.
public enum NequiEmailParser {
    private static let domain = "nequi.com.co"
    private static let amount = "\\$? ?([0-9][0-9.]*(?:,[0-9]{1,2})?)"
    private static let longDate = "([0-9]{1,2}) de (\\p{L}+) de ([0-9]{4})"
    private static let time = "([0-9]{1,2}):([0-9]{2}) ?([ap])\\.? ?m\\b"

    // MARK: - Trust

    /// The address must belong to Nequi and Gmail must have verified a DKIM signature from Nequi.
    public static func isTrustedSender(from: String, authenticationResults: String?) -> Bool {
        guard let host = senderHost(from), isNequi(host), let results = authenticationResults else { return false }
        let parts = withoutComments(results).split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard parts.first == "mx.google.com" else { return false }
        return parts.dropFirst().contains { part in
            let tokens = part.split(whereSeparator: \.isWhitespace).map(String.init)
            guard tokens.first == "dkim=pass" else { return false }
            return tokens.contains { token in
                if token.hasPrefix("header.d=") { return isNequi(String(token.dropFirst(9))) }
                guard token.hasPrefix("header.i="), let at = token.lastIndex(of: "@") else { return false }
                return isNequi(String(token[token.index(after: at)...]))
            }
        }
    }

    private static func isNequi(_ host: String) -> Bool { host == domain || host.hasSuffix("." + domain) }

    private static func senderHost(_ from: String) -> String? {
        var address = from.trimmingCharacters(in: .whitespacesAndNewlines)
        if let open = address.lastIndex(of: "<") {
            guard address.last == ">" else { return nil }
            address = String(address[address.index(after: open)...].dropLast())
        }
        let parts = address.lowercased().split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty,
              !address.contains(where: { $0.isWhitespace || ",;<>\"".contains($0) }) else { return nil }
        return String(parts[1])
    }

    /// Comments in parentheses are free text and must not be read as results.
    private static func withoutComments(_ text: String) -> String {
        var depth = 0
        var out = ""
        for character in text {
            if character == "(" { depth += 1 } else if character == ")" { depth = max(0, depth - 1) } else if depth == 0 { out.append(character) }
        }
        return out
    }

    // MARK: - Parsing

    public static func parse(_ email: EmailEnvelope, timeZone: TimeZone = .bogota) -> ParsedMovement? {
        guard isTrustedSender(from: email.from, authenticationResults: email.authenticationResults) else { return nil }
        let text = EmailText.normalize(email.text)
        let subject = email.subject.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))

        if subject.contains("recibiste plata por bre-b") { return received(text, email, timeZone) }
        if subject.contains("enviaste plata por bre-b") { return sent(text, email, timeZone) }
        if subject.contains("comprobante de pago") || (subject.contains("tu pago en") && subject.contains("exitoso")) {
            return bill(text, email, timeZone)
        }
        if subject.contains("pago exitoso") { return payment(text, email, timeZone) }
        return nil
    }

    private static func received(_ text: String, _ email: EmailEnvelope, _ zone: TimeZone) -> ParsedMovement? {
        guard let c = text.captures("\\bRecibiste \(amount) de (.{1,120}?) el \(longDate) a las \(time)"),
              let money = money(c[0]), let name = cleaned(c[1]), let date = date(Array(c[2...]), zone) else { return nil }
        return ParsedMovement(
            externalID: email.messageID, kind: .income, amount: money, counterparty: name, occurredAt: date, method: .breb,
            suggestedCategoryID: DefaultCategories.transfersID, confidence: confidence(date, email)
        )
    }

    private static func sent(_ text: String, _ email: EmailEnvelope, _ zone: TimeZone) -> ParsedMovement? {
        guard let c = text.captures("\\bEnviaste de manera exitosa \(amount) a la llave (\\S{1,120}) de (.{1,120}?) el \(longDate) a las \(time)"),
              let money = money(c[0]), let name = cleaned(c[2]), let date = date(Array(c[3...]), zone) else { return nil }
        return ParsedMovement(
            externalID: email.messageID, kind: .expense, amount: money, counterparty: name, merchant: name, breBKey: c[1],
            occurredAt: date, method: .breb, suggestedCategoryID: DefaultCategories.transfersID, confidence: confidence(date, email)
        )
    }

    private static func payment(_ text: String, _ email: EmailEnvelope, _ zone: TimeZone) -> ParsedMovement? {
        guard let c = text.captures("\\bHiciste un pago en (.{1,120}?) por \(amount) Fecha: (?:El )?\(longDate) Hora: \(time)"),
              let merchant = cleaned(c[0]), let money = money(c[1]), let date = date(Array(c[2...]), zone) else { return nil }
        return ParsedMovement(
            externalID: email.messageID, kind: .expense, amount: money, merchant: merchant, occurredAt: date, method: .pse,
            confidence: confidence(date, email)
        )
    }

    private static func bill(_ text: String, _ email: EmailEnvelope, _ zone: TimeZone) -> ParsedMovement? {
        guard let c = text.captures("\\bListo tu pago en (.{1,120}?) Pagaste con Nequi tu factura por \(amount)"),
              let merchant = cleaned(c[0]), let money = money(c[1]),
              text.captures("\\bEstado: ?Exitoso\\b") != nil else { return nil }

        // Bills carry only a date; the email arrives right after the payment, so its time is used.
        var occurredAt = email.receivedAt
        var confidence = 0.9
        if let d = text.captures("\\bFecha(?: del pago)?: ?([0-9]{1,2})/(\\p{L}+)\\.?/([0-9]{4})"),
           let noon = date([d[0], d[1], d[2], "12", "00", "p"], zone) {
            if CalendarDay(containing: noon, timeZone: zone) != CalendarDay(containing: email.receivedAt, timeZone: zone) {
                occurredAt = noon
                confidence = 0.7
            }
        } else {
            confidence = 0.7
        }
        return ParsedMovement(
            externalID: email.messageID, kind: .expense, amount: money, merchant: merchant, occurredAt: occurredAt, method: .bill,
            suggestedCategoryID: DefaultCategories.utilitiesID, confidence: confidence
        )
    }

    // MARK: - Pieces

    /// A date in the text far from the email's own date is suspicious and goes to review.
    private static func confidence(_ date: Date, _ email: EmailEnvelope) -> Double {
        abs(date.timeIntervalSince(email.receivedAt)) <= 48 * 3600 ? 0.95 : 0.7
    }

    private static func money(_ text: String) -> Money? {
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        guard let money = try? MoneyFormatter.parseKeypadInput(trimmed), money.isPositive else { return nil }
        return money
    }

    private static func cleaned(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : String(value.prefix(80))
    }

    /// `parts`: day, month name, year, hour (1–12), minute, "a"/"p".
    private static func date(_ parts: [String], _ zone: TimeZone) -> Date? {
        guard parts.count == 6, let day = Int(parts[0]), let month = monthNumber(parts[1]), let year = Int(parts[2]),
              let hour = Int(parts[3]), let minute = Int(parts[4]), (1...12).contains(hour), (0...59).contains(minute),
              let valid = Month(year: year, month: month), (1...valid.daysInMonth).contains(day) else { return nil }
        let hour24 = hour % 12 + (parts[5].lowercased() == "p" ? 12 : 0)
        return Calendar.gregorian(zone).date(from: DateComponents(year: year, month: month, day: day, hour: hour24, minute: minute))
    }

    private static func monthNumber(_ name: String) -> Int? {
        let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
        let full = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
        let key = name.lowercased()
        if key == "setiembre" || key == "sept" { return 9 }
        return (months.firstIndex(of: key) ?? full.firstIndex(of: key)).map { $0 + 1 }
    }
}
