import Foundation

/// An email as the parser needs it. Never persisted.
public struct EmailEnvelope: Sendable {
    public var messageID: String
    public var from: String
    public var to: String?
    public var subject: String
    public var receivedAt: Date
    public var text: String
    /// Value of the topmost `Authentication-Results` header, the one Gmail itself adds.
    public var authenticationResults: String?

    public init(
        messageID: String, from: String, to: String? = nil, subject: String, receivedAt: Date, text: String,
        authenticationResults: String?
    ) {
        self.messageID = messageID
        self.from = from
        self.to = to
        self.subject = subject
        self.receivedAt = receivedAt
        self.text = text
        self.authenticationResults = authenticationResults
    }
}

public enum PaymentMethod: String, Sendable, Codable {
    case breb, bill, pse, card, transfer, other
}

/// What is kept from an email: no references, contract numbers, phones, Bre-B keys, addresses or codes.
public struct ParsedMovement: Sendable, Equatable {
    public var externalID: String
    public var kind: TransactionKind
    public var amount: Money
    public var counterparty: String?
    public var merchant: String?
    public var occurredAt: Date
    public var method: PaymentMethod
    public var suggestedCategoryID: CategoryID?
    public var confidence: Double

    public init(
        externalID: String, kind: TransactionKind, amount: Money, counterparty: String? = nil, merchant: String? = nil,
        occurredAt: Date, method: PaymentMethod, suggestedCategoryID: CategoryID? = nil, confidence: Double
    ) {
        self.externalID = externalID
        self.kind = kind
        self.amount = amount
        self.counterparty = counterparty
        self.merchant = merchant
        self.occurredAt = occurredAt
        self.method = method
        self.suggestedCategoryID = suggestedCategoryID
        self.confidence = confidence
    }
}

/// Reads Nequi movement emails (ADR-0010). Formats are covered by `parser-spec/fixtures/nequi-email`.
public enum NequiEmailParser {
    /// Increase when a format is added or fixed, so the app reads recent emails again.
    public static let version = 1

    private static let domain = "nequi.com.co"
    private static let amount = "\\$? ?([0-9][0-9.]*(?:,[0-9]{1,2})?)"
    private static let longDate = "([0-9]{1,2}) de (\\p{L}+) de ([0-9]{4})"
    private static let time = "([0-9]{1,2}):([0-9]{2}) ?([ap])\\.? ?m\\b"

    // MARK: - Trust

    /// The address must belong to Nequi, and Gmail must report both DMARC and an aligned DKIM signature as passing.
    /// Anything ambiguous in the header is rejected.
    public static func isTrustedSender(from: String, authenticationResults: String?) -> Bool {
        guard let host = addressHost(from), isNequi(host),
              let results = authenticationResults, let parts = resultParts(results),
              parts.first == ["mx.google.com"] else { return false }
        func domain(_ part: [String], _ keys: [String]) -> String? {
            let values = part.dropFirst().compactMap { token -> String? in
                keys.first { token.hasPrefix($0 + "=") }.map { String(token.dropFirst($0.count + 1)) }
            }
            // header.d and header.i may both appear; more than one of the same property is ambiguous.
            guard let value = values.first, values.count == 1 else { return nil }
            let pieces = value.split(separator: "@", omittingEmptySubsequences: false)
            guard pieces.count <= 2, let last = pieces.last, !last.isEmpty,
                  last.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { return nil }
            return String(last)
        }
        let dmarc = parts.filter { $0.first?.hasPrefix("dmarc=") == true }
        guard dmarc.count == 1, dmarc[0].first == "dmarc=pass",
              let aligned = domain(dmarc[0], ["header.from"]), isNequi(aligned) else { return false }
        return parts.contains { part in
            part.first == "dkim=pass" && (domain(part, ["header.d", "header.i"]).map(isNequi) ?? false)
        }
    }

    /// True for subjects of movement emails. Lets the app skip codes and marketing without downloading their body.
    public static func isMovementSubject(_ subject: String) -> Bool { format(of: subject) != nil }

    /// A genuine email sent to somebody else can be re-sent to the user, so the recipient must be the connected account.
    public static func isAddressed(to: String?, account: String) -> Bool {
        guard let to, let recipient = canonical(to), let own = canonical(account) else { return false }
        return recipient == own
    }

    private static func canonical(_ text: String) -> String? {
        guard let address = address(text) else { return nil }
        let parts = address.split(separator: "@").map(String.init)
        guard parts.count == 2 else { return nil }
        guard ["gmail.com", "googlemail.com"].contains(parts[1]) else { return address }
        let local = parts[0].prefix { $0 != "+" }.filter { $0 != "." }
        return local.isEmpty ? nil : local + "@gmail.com"
    }

    private static func isNequi(_ host: String) -> Bool { host == domain || host.hasSuffix("." + domain) }

    private static func addressHost(_ text: String) -> String? {
        address(text).flatMap { $0.split(separator: "@").last.map(String.init) }
    }

    /// The single lowercased address in a header value; `nil` if there is none, several, or it is malformed.
    private static func address(_ text: String) -> String? {
        var address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let open = address.lastIndex(of: "<") {
            guard address.last == ">" else { return nil }
            address = String(address[address.index(after: open)...].dropLast())
        }
        let parts = address.lowercased().split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
              !address.contains(where: { $0.isWhitespace || ",;<>\"".contains($0) }) else { return nil }
        return address.lowercased()
    }

    /// Splits the header into parts (";") and tokens (whitespace). Comments are dropped and quoted strings become one
    /// opaque character, so text an attacker controls can never be read as a result. Real Nequi headers do quote
    /// `smtp.mailfrom`. Escapes, quotes inside comments, and unbalanced quotes or parentheses make it untrusted (`nil`).
    private static func resultParts(_ header: String) -> [[String]]? {
        var depth = 0
        var quoted = false
        var out = ""
        for character in header.lowercased() {
            if character == "\\" { return nil }
            if quoted {
                if character == "\"" { quoted = false }
                continue
            }
            switch character {
            case "\"":
                guard depth == 0 else { return nil }
                quoted = true
                out.append("\u{1}")
            case "(":
                depth += 1
                // A comment separates tokens; it must never glue the text around it.
                out.append(" ")
            case ")":
                depth -= 1
                if depth < 0 { return nil }
            default:
                if depth == 0 { out.append(character) }
            }
        }
        guard depth == 0, !quoted else { return nil }
        return out.split(separator: ";").map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
    }

    // MARK: - Parsing

    public static func parse(_ email: EmailEnvelope, timeZone: TimeZone = .bogota) -> ParsedMovement? {
        guard isTrustedSender(from: email.from, authenticationResults: email.authenticationResults) else { return nil }
        guard let format = format(of: email.subject) else { return nil }
        let text = EmailText.normalize(email.text)
        switch format {
        case .received: return received(text, email, timeZone)
        case .sent: return sent(text, email, timeZone)
        case .bill: return bill(text, email, timeZone)
        case .payment: return payment(text, email, timeZone)
        }
    }

    private enum Format { case received, sent, bill, payment }

    private static func format(of subject: String) -> Format? {
        let subject = String(subject.prefix(300))
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        if subject.contains("recibiste plata por bre-b") { return .received }
        if subject.contains("enviaste plata por bre-b") { return .sent }
        if subject.contains("comprobante de pago") || (subject.contains("tu pago en") && subject.contains("exitoso")) { return .bill }
        return subject.contains("pago exitoso") ? .payment : nil
    }

    private static func received(_ text: String, _ email: EmailEnvelope, _ zone: TimeZone) -> ParsedMovement? {
        guard let c = text.captures("\\bRecibiste \(amount) de (.{1,120}?) el \(longDate) a las \(time)\\.?,? desde el banco\\b"),
              let money = money(c[0]), let name = cleaned(c[1]), let date = date(Array(c[2...]), zone) else { return nil }
        return ParsedMovement(
            externalID: email.messageID, kind: .income, amount: money, counterparty: name, occurredAt: date, method: .breb,
            suggestedCategoryID: DefaultCategories.transfersID, confidence: confidence(date, text, email)
        )
    }

    private static func sent(_ text: String, _ email: EmailEnvelope, _ zone: TimeZone) -> ParsedMovement? {
        guard let c = text.captures("\\bEnviaste de manera exitosa \(amount) a la llave (\\S{1,120}) de (.{1,120}?) el \(longDate) a las \(time)\\.? Revisa el detalle\\b"),
              let money = money(c[0]), let name = cleaned(c[2]), let date = date(Array(c[3...]), zone) else { return nil }
        return ParsedMovement(
            externalID: email.messageID, kind: .expense, amount: money, counterparty: name, merchant: name,
            occurredAt: date, method: .breb, suggestedCategoryID: DefaultCategories.transfersID, confidence: confidence(date, text, email)
        )
    }

    private static func payment(_ text: String, _ email: EmailEnvelope, _ zone: TimeZone) -> ParsedMovement? {
        guard let c = text.captures("\\bHiciste un pago en (.{1,120}?) por \(amount) Fecha: (?:El )?\(longDate) Hora: \(time)\\.? CUS:"),
              let merchant = cleaned(c[0]), let money = money(c[1]), let date = date(Array(c[2...]), zone) else { return nil }
        return ParsedMovement(
            externalID: email.messageID, kind: .expense, amount: money, merchant: merchant, occurredAt: date, method: .pse,
            confidence: confidence(date, text, email)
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

    /// Names inside the email are chosen by other people: repeated dates or amounts mean one may be fake.
    /// Those, and a date far from the email's own date, go to review.
    private static func confidence(_ date: Date, _ text: String, _ email: EmailEnvelope) -> Double {
        let unambiguous = text.matchCount(longDate) == 1 && text.matchCount(" por \\$") <= 1 && text.matchCount("\\bFecha:") <= 1
        return unambiguous && abs(date.timeIntervalSince(email.receivedAt)) <= 48 * 3600 ? 0.95 : 0.7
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
