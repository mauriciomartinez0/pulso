import Testing
@testable import PulsoCore

@Suite("Nequi notifications") struct NequiNotificationTests {
    private static let body = "Te enviaron $1. Entra a tu app y revisa tu saldo"

    @Test(arguments: [
        "Te enviaron plata por Bre-B\n\(body)", "Te enviaron plata por Bre-B \(body)", "Nequi\nTe enviaron plata por Bre-B\n\(body)",
    ])
    func brebReceived(_ text: String) {
        #expect(NequiNotificationParser.parse(text) == NotificationMovement(kind: .income, amount: cop(1), method: .breb))
    }

    @Test func messageWithoutTitle() {
        #expect(NequiNotificationParser.parse(Self.body)?.method == .transfer)
    }

    @Test(arguments: [("$1.250.000", 125_000_000), ("$ 45.900,50", 4_590_050), ("$100", 10_000)])
    func amounts(_ text: String, _ minor: Int64) {
        #expect(NequiNotificationParser.parse("Te enviaron \(text). Entra a tu app y revisa tu saldo")?.amount.minorUnits == minor)
    }

    @Test(arguments: [
        "", "Te enviaron plata por Bre-B", "Te enviaron $0. Entra a tu app y revisa tu saldo",
        "Te enviaron $1.00. Entra a tu app y revisa tu saldo", "Te enviaron $5.000 de cupo",
        "Te enviaron $1. Entra a tu app y revisa tu saldo. Te enviaron $9.000", "Tu código es 123456",
    ])
    func notRecognized(_ text: String) { #expect(NequiNotificationParser.parse(text) == nil) }

    @Test func mentionsAmount() {
        #expect(NequiNotificationParser.mentionsAmount("Pagaste $5.000"))
        #expect(!NequiNotificationParser.mentionsAmount("Tu código es 123456"))
    }
}
