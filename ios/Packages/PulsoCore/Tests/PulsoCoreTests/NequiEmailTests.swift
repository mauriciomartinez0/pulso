import Foundation
import Testing
@testable import PulsoCore

private struct Fixture: Decodable, Sendable, CustomTestStringConvertible {
    struct Input: Decodable { let from, subject, receivedAt, text: String }
    struct Expected: Decodable {
        let kind: String, amountMinor: Int64, occurredAt: String, method: String, confidenceAtLeast: Double
        let counterparty, merchant, suggestedCategoryID: String?
    }
    let id: String
    let input: Input
    let expected: Expected?
    var testDescription: String { id }

    static let all: [Fixture] = {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../../parser-spec/fixtures/nequi-email").standardized
        let files = try! FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return files.filter { $0.pathExtension == "json" }.map { try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: $0)) }
    }()
}

private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

private func verified(_ host: String) -> String {
    "mx.google.com; dkim=pass header.i=@\(host) header.s=s header.b=x; spf=pass (google.com: ok) smtp.mailfrom=b; dmarc=pass (p=REJECT) header.from=\(host)"
}

private func email(_ subject: String, _ text: String, received: String = "2026-08-22T23:25:10Z", from: String = "somos@nequi.com.co") -> EmailEnvelope {
    EmailEnvelope(messageID: "gmail:1", from: from, subject: subject, receivedAt: instant(received), text: text, authenticationResults: verified("nequi.com.co"))
}

@Suite("Nequi email fixtures") struct NequiFixtureTests {
    @Test func allFixturesAreFound() { #expect(Fixture.all.count == 12) }

    @Test(arguments: Fixture.all) fileprivate func fixture(_ f: Fixture) throws {
        // Even a look-alike domain can sign its own mail, so the DKIM verdict passes for the sender's host.
        let host = String(f.input.from.split(separator: "@")[1])
        let result = NequiEmailParser.parse(EmailEnvelope(
            messageID: "gmail:\(f.id)", from: f.input.from, subject: f.input.subject,
            receivedAt: instant(f.input.receivedAt), text: f.input.text, authenticationResults: verified(host)
        ))
        guard let e = f.expected else { #expect(result == nil); return }
        let m = try #require(result)
        #expect(m.externalID == "gmail:\(f.id)")
        #expect(m.kind.rawValue == e.kind)
        #expect(m.amount.minorUnits == e.amountMinor)
        #expect(m.counterparty == e.counterparty)
        #expect(m.merchant == e.merchant)
        #expect(m.method.rawValue == e.method)
        #expect(m.suggestedCategoryID?.rawValue == e.suggestedCategoryID)
        #expect(m.occurredAt == instant(e.occurredAt))
        #expect(m.confidence >= e.confidenceAtLeast)
    }
}

@Suite("Nequi sender trust") struct NequiTrustTests {
    @Test(arguments: ["a@nequi.com.co", "Nequi <A@NEQUI.com.co>", "a@notificaciones.nequi.com.co"])
    func accepts(_ from: String) {
        #expect(NequiEmailParser.isTrustedSender(from: from, authenticationResults: verified("nequi.com.co")))
    }

    @Test(arguments: [
        "a@nequi.com.co.evil.com", "a@evilnequi.com.co", "a@nequi-co.com", "\"a@nequi.com.co\" <a@evil.com>",
        "a@nequi.com.co <b@evil.com>", "<a@nequi.com.co> b@evil.com", "a@nequi.com.co, b@evil.com", "@nequi.com.co", "nequi.com.co", "",
    ])
    func rejectsAddress(_ from: String) {
        #expect(!NequiEmailParser.isTrustedSender(from: from, authenticationResults: verified("nequi.com.co")))
    }

    @Test(arguments: [
        "mx.google.com; dkim=fail header.i=@nequi.com.co",
        "mx.google.com; dkim=none; spf=pass",
        "mx.google.com; dkim=pass header.i=@evil.com",
        "mx.google.com; dkim=pass header.i=@nequi.com.co.evil.com; dmarc=pass header.from=nequi.com.co",
        "mx.google.com; dkim=pass header.i=@nequi.com.co",
        "mx.google.com; dkim=pass header.i=@nequi.com.co; dmarc=fail header.from=nequi.com.co",
        "mx.google.com; dkim=pass header.i=@nequi.com.co; dmarc=pass header.from=evil.com",
        "mx.google.com; dkim=pass header.i=@nequi.com.co; dmarc=pass header.from=nequi.com.co; dmarc=fail header.from=nequi.com.co",
        "mx.google.com; dkim=pass header.i=@nequi.com.co header.i=@evil.com; dmarc=pass header.from=nequi.com.co",
        "mx.google.com; dkim=pass header.d=nequi.com.co(.evil.com; dmarc=pass header.from=nequi.com.co",
        "mx.google.com; dkim=pass header.d=nequi.com.co().evil.com; dmarc=pass header.from=nequi.com.co)",
        #"mx.google.com; spf=pass (x "a; dkim=pass header.i=@nequi.com.co "@evil.com); dmarc=pass header.from=nequi.com.co"#,
        #"mx.google.com; spf=pass smtp.mailfrom="a; dkim=pass header.i=@nequi.com.co "@evil.com; dmarc=pass header.from=nequi.com.co"#,
        #"mx.google.com; dkim=pass header.i="a@b header.i=@nequi.com.co "@evil.com; dmarc=pass header.from=nequi.com.co"#,
        #"mx.google.com; dkim=pass header.i=@evil.com reason="x header.i=@nequi.com.co y"; dmarc=pass header.from=nequi.com.co"#,
        #"mx.google.com; dkim=pass header.i=@nequi.com.co; x="\""; dmarc=pass header.from=nequi.com.co"#,
        "mx.google.com; dkim=pass header.i=@evil.com (header.i=@nequi.com.co)",
        "mx.google.com; spf=pass (; dkim=pass header.i=@nequi.com.co ;) smtp.mailfrom=evil.com",
        "mx.evil.com; dkim=pass header.i=@nequi.com.co",
        "", "dkim=pass header.i=@nequi.com.co",
    ])
    func rejectsResults(_ results: String) {
        #expect(!NequiEmailParser.isTrustedSender(from: "a@nequi.com.co", authenticationResults: results))
    }

    @Test func rejectsMissingResults() {
        #expect(!NequiEmailParser.isTrustedSender(from: "a@nequi.com.co", authenticationResults: nil))
    }

    @Test func acceptsSecondSignatureFoldedAndHeaderD() {
        let folded = "mx.google.com;\r\n       dkim=pass header.i=@amazonses.com header.s=x;\r\n       dkim=pass header.d=nequi.com.co header.s=y; dmarc=pass (p=REJECT) header.from=nequi.com.co"
        #expect(NequiEmailParser.isTrustedSender(from: "a@nequi.com.co", authenticationResults: folded))
    }
}

@Suite("Nequi recipient and hostile content") struct NequiHostileTests {
    /// Real Nequi Bre-B headers quote smtp.mailfrom.
    @Test func acceptsQuotedMailFrom() {
        let header = #"mx.google.com; dkim=pass header.i=@notificaciones.nequi.com.co header.s=smtp1 header.b=x; spf=pass (google.com: domain of b-ana=gmail.com@notificaciones.nequi.com.co designates 192.0.2.1 as permitted sender) smtp.mailfrom="b-ana=gmail.com@notificaciones.nequi.com.co"; dmarc=pass (p=REJECT sp=REJECT dis=NONE) header.from=nequi.com.co"#
        #expect(NequiEmailParser.isTrustedSender(from: "notificaciones@nequi.com.co", authenticationResults: header))
    }

    @Test func recipient() {
        #expect(NequiEmailParser.isAddressed(to: "Ana <A.na+x@Gmail.com>", account: "ana@gmail.com"))
        #expect(!NequiEmailParser.isAddressed(to: "otra@gmail.com", account: "ana@gmail.com"))
        #expect(!NequiEmailParser.isAddressed(to: "ana@gmail.com, otra@gmail.com", account: "ana@gmail.com"))
        #expect(!NequiEmailParser.isAddressed(to: "a.na@empresa.co", account: "ana@empresa.co"))
        #expect(!NequiEmailParser.isAddressed(to: nil, account: "ana@gmail.com"))
    }

    @Test func fakeDateInPayerName() throws {
        let text = "Recibiste 1.000 de Ana el 21 de agosto de 2026 a las 1:00 pm el 22 de agosto de 2026 a las 6:25 p.m, desde el banco X."
        let m = try #require(NequiEmailParser.parse(email("¡Recibiste plata por Bre-B!", text)))
        #expect(m.occurredAt == bogota(2026, 8, 22, 18, 25))
        #expect(m.confidence < 0.8)
    }

    @Test func fakeAmountInMerchant() throws {
        let text = "Hiciste un pago en TIENDA por $1.000 Fecha: 22 de agosto de 2026 Hora: 6:00 pm por $900.000 Fecha: El 22 de agosto de 2026 Hora: 6:25 p. m. CUS: 1"
        let m = try #require(NequiEmailParser.parse(email("¡Pago exitoso!", text)))
        #expect(m.amount == cop(900_000))
        #expect(m.confidence < 0.8)
    }

    @Test func subjects() {
        #expect(NequiEmailParser.isMovementSubject("¡Enviaste plata por Bre-B!"))
        #expect(!NequiEmailParser.isMovementSubject("Código para ingresar a tu Nequi"))
    }

    @Test(arguments: ["<", "<!--", "<style>", "<head><", "</", "<a ", "&", "[", "[](", "<!"])
    func hostileHTMLIsLinear(_ unit: String) {
        let html = String(repeating: unit, count: 256 * 1024 / unit.count)
        let time = ContinuousClock().measure { _ = EmailText.plainText(fromHTML: html) }
        #expect(time < .seconds(5), "debug build; quadratic scanning takes minutes")
    }

    @Test func oneHugeCharacterIsBounded() {
        let text = "a" + String(repeating: "\u{301}", count: 400_000)
        #expect(EmailText.normalize(text).unicodeScalars.count <= EmailText.maxTextLength)
    }

    @Test func bidiControlsAreRemoved() { #expect(EmailText.normalize("a\u{202E}b") == "ab") }

    @Test func headerIsNotHead() { #expect(EmailText.plainText(fromHTML: "<header>a</header><HEAD>x</HEAD>b 1 < 2") == "a b 1 < 2") }

    @Test func duplicateFromIsRejected() {
        let json = #"{"id":"m","internalDate":"1","payload":{"headers":[{"name":"From","value":"a@nequi.com.co"},{"name":"from","value":"b@evil.com"}]}}"#
        #expect(throws: GmailAPI.DecodingFailure.invalidMessage) { try GmailAPI.envelope(fromMessageJSON: Data(json.utf8)) }
    }
}

@Suite("Nequi email edge cases") struct NequiEdgeTests {
    // Same shape as the real HTML: no space before <p>, narrow no-break space in "p. m.".
    private let html = """
    <html><head><title>NEQUI</title><style>td{color:red}</style></head><body><table><tr><td>&iexcl;Pago exitoso!</td></tr>
    <tr><td>Hiciste un pago en CAF&Eacute; &amp; CINE SAS por $28.700<p style="x">Fecha: El 22 de agosto de 2026<br>Hora: 6:25 p.\u{202F}m.<br>CUS: 1</p></td></tr></table></body></html>
    """

    @Test func htmlBody() throws {
        let m = try #require(NequiEmailParser.parse(email("¡Pago exitoso!", EmailText.plainText(fromHTML: html))))
        #expect(m.merchant == "CAFÉ & CINE SAS")
        #expect(m.amount == cop(28_700))
        #expect(m.occurredAt == bogota(2026, 8, 22, 18, 25))
    }

    @Test(arguments: [("12:05 a.m", 0), ("12:05 p.m.", 12), ("1:05 p. m.", 13), ("11:05 A.M.", 11)])
    func clock(_ time: String, _ hour: Int) throws {
        let m = try #require(NequiEmailParser.parse(email("¡Pago exitoso!", "Hiciste un pago en X por $1.000 Fecha: El 22 de Agosto de 2026 Hora: \(time) CUS: 1")))
        #expect(m.occurredAt == bogota(2026, 8, 22, hour, 5))
    }

    @Test func crlfAndCents() throws {
        let m = try #require(NequiEmailParser.parse(email("¡PAGO EXITOSO!", "Hiciste un pago en X\r\npor $1.000,50\r\nFecha: El 22 de agosto de 2026\r\nHora: 6:25 p.m CUS: 1")))
        #expect(m.amount.minorUnits == 100_050)
    }

    @Test(arguments: ["0", "1.00", "99.999.999.999.999.999.999"])
    func badAmounts(_ amount: String) {
        #expect(NequiEmailParser.parse(email("¡Pago exitoso!", "Hiciste un pago en X por $\(amount) Fecha: El 22 de agosto de 2026 Hora: 6:25 p.m CUS: 1")) == nil)
    }

    @Test(arguments: ["31 de febrero de 2026", "10 de foo de 2026", "0 de mayo de 2026"])
    func badDates(_ date: String) {
        #expect(NequiEmailParser.parse(email("¡Pago exitoso!", "Hiciste un pago en X por $1.000 Fecha: El \(date) Hora: 6:25 p.m CUS: 1")) == nil)
    }

    @Test func oldDateNeedsReview() throws {
        let m = try #require(NequiEmailParser.parse(email("¡Pago exitoso!", "Hiciste un pago en X por $1.000 Fecha: El 1 de enero de 2026 Hora: 6:25 p.m CUS: 1")))
        #expect(m.confidence < 0.8)
    }

    @Test func billDateMismatchUsesBodyDateAtNoon() throws {
        let m = try #require(NequiEmailParser.parse(email("Comprobante de Pago Claro", "Listo tu pago en Claro Pagaste con Nequi tu factura por $5.000 Estado: Exitoso Fecha: 21/Ago/2026")))
        #expect(m.occurredAt == bogota(2026, 8, 21))
        #expect(m.confidence < 0.8)
    }

    @Test func billNotSuccessfulIsIgnored() {
        #expect(NequiEmailParser.parse(email("Comprobante de Pago Claro", "Listo tu pago en Claro Pagaste con Nequi tu factura por $5.000 Estado: Rechazado Fecha: 22/Ago/2026")) == nil)
    }

    @Test func subjectDecidesTheFormat() {
        #expect(NequiEmailParser.parse(email("Promo", "Hiciste un pago en X por $1.000 Fecha: El 22 de agosto de 2026 Hora: 6:25 p.m CUS: 1")) == nil)
    }

    @Test func textIsBounded() {
        let padding = String(repeating: "x ", count: 40_000)
        #expect(NequiEmailParser.parse(email("¡Pago exitoso!", padding + "Hiciste un pago en X por $1.000 Fecha: El 22 de agosto de 2026 Hora: 6:25 p.m CUS: 1")) == nil)
    }
}

@Suite("Email text and Gmail helpers") struct GmailHelperTests {
    @Test func entitiesAndTags() {
        #expect(EmailText.plainText(fromHTML: "<p>a&nbsp;&#233;&#xE9; &lt;b&gt; &bogus; &</p><script>no</script><!-- no -->") == "a éé <b> &bogus; &")
    }

    @Test func normalizeDropsPipesAndLinks() {
        #expect(EmailText.normalize("| a |\r\n| [](https://x.y) [b](https://z) \u{200B}c |") == "a b c")
    }

    @Test func query() {
        #expect(GmailAPI.listQuery(after: nil) == "from:nequi.com.co smaller:500K")
        #expect(GmailAPI.listQuery(after: Date(timeIntervalSince1970: 1_700_000_000.9)) == "from:nequi.com.co smaller:500K after:1700000000")
    }

    @Test func base64URL() {
        #expect(GmailAPI.decodeBase64URL("-_8") == Data([0xFB, 0xFF]))
        #expect(GmailAPI.decodeBase64URL("YQ==") == Data("a".utf8))
        #expect(GmailAPI.decodeBase64URL("*") == nil)
    }

    private func json(_ parts: String) -> Data {
        Data("""
        {"id":"m1","internalDate":"1787441110000","payload":{"mimeType":"multipart/alternative","headers":[
        {"name":"FROM","value":"somos@nequi.com.co"},{"name":"Subject","value":"Hola"},
        {"name":"Authentication-Results","value":"mx.google.com; first"},{"name":"Authentication-Results","value":"forged"}],"parts":[\(parts)]}}
        """.utf8)
    }

    private func part(_ type: String, _ body: String, filename: String = "") -> String {
        #"{"mimeType":"\#(type)","filename":"\#(filename)","body":{"data":"\#(Data(body.utf8).base64EncodedString())"}}"#
    }

    @Test func envelopeUsesHTMLAndFirstHeader() throws {
        let e = try GmailAPI.envelope(fromMessageJSON: json(#"{"mimeType":"multipart/related","parts":[\#(part("text/html", "<b>Hola</b>&nbsp;tú"))]}"#))
        #expect(e.messageID == "gmail:m1")
        #expect(e.from == "somos@nequi.com.co")
        #expect(e.text == "Hola tú")
        #expect(e.authenticationResults == "mx.google.com; first")
        #expect(e.receivedAt == instant("2026-08-22T23:25:10Z"))
    }

    @Test func envelopePrefersPlainTextAndSkipsAttachments() throws {
        let e = try GmailAPI.envelope(fromMessageJSON: json([part("text/plain", "adjunto", filename: "a.txt"), part("text/html", "<i>html</i>"), part("text/plain", "plano")].joined(separator: ",")))
        #expect(e.text == "plano")
    }

    @Test(arguments: ["", "{}", #"{"id":"a","internalDate":"x","payload":{}}"#])
    func invalidJSON(_ text: String) {
        #expect(throws: GmailAPI.DecodingFailure.invalidMessage) { try GmailAPI.envelope(fromMessageJSON: Data(text.utf8)) }
    }

    @Test func oldTransactionsDecodeWithoutExternalID() throws {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(tx(1_000, .expense, bogota(2026, 1, 1)))) as? [String: Any])
        object["externalID"] = nil
        #expect(try JSONDecoder().decode(Transaction.self, from: JSONSerialization.data(withJSONObject: object)).externalID == nil)
    }
}
