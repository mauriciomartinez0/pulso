import Foundation
import Testing
@testable import PulsoCore

@Suite("Dedupe")
struct DedupeTests {
    let base = bogota(2026, 11, 28, 12, 0)

    func fp(_ pesos: Int64 = 45_900, last4: String? = "1234", merchant: String? = "Éxito", offset: TimeInterval = 0,
            kind: TransactionKind = .expense) -> DedupeFingerprint {
        DedupeFingerprint(amount: cop(pesos), kind: kind, cardLast4: last4, merchant: merchant, date: base.addingTimeInterval(offset))
    }

    @Test("merchant normalization", arguments: [
        ("Éxito", "exito"),
        ("  ÉXITO  Calle-80 ", "exito calle 80"),
        ("D1 *Tienda", "d1 tienda"),
        ("PANADERÍA LA ESPAÑOLA", "panaderia la espanola"),
        ("Rappi.com", "rappi com"),
        ("crepes & waffles", "crepes waffles"),
    ])
    func normalize(raw: String, expected: String) {
        #expect(Dedupe.normalizeMerchant(raw) == expected)
    }

    @Test func normalizeEmpty() {
        #expect(Dedupe.normalizeMerchant("") == nil)
        #expect(Dedupe.normalizeMerchant(" *** ") == nil)
    }

    @Test func fingerprintNormalizesLast4() {
        #expect(fp(last4: "**1234").cardLast4 == "1234")
        #expect(fp(last4: "  ").cardLast4 == nil)
        #expect(fp(merchant: "  ").merchant == nil)
    }

    @Test func sameEverything() {
        #expect(Dedupe.isLikelyDuplicate(fp(), of: fp(merchant: "EXITO")))
    }

    @Test func windowIsInclusiveTenMinutes() {
        #expect(Dedupe.isLikelyDuplicate(fp(offset: 600), of: fp()))
        #expect(Dedupe.isLikelyDuplicate(fp(offset: -600), of: fp()))
        #expect(!Dedupe.isLikelyDuplicate(fp(offset: 601), of: fp()))
        #expect(!Dedupe.isLikelyDuplicate(fp(offset: -601), of: fp()))
    }

    @Test func differentAmountOrKind() {
        #expect(!Dedupe.isLikelyDuplicate(fp(45_901), of: fp()))
        #expect(!Dedupe.isLikelyDuplicate(fp(kind: .income), of: fp()))
    }

    @Test func last4() {
        #expect(!Dedupe.isLikelyDuplicate(fp(last4: "9999"), of: fp()))
        #expect(Dedupe.isLikelyDuplicate(fp(last4: nil), of: fp()))
        #expect(Dedupe.isLikelyDuplicate(fp(), of: fp(last4: nil)))
    }

    @Test func merchants() {
        #expect(!Dedupe.isLikelyDuplicate(fp(merchant: "Carulla"), of: fp()))
        #expect(Dedupe.isLikelyDuplicate(fp(merchant: nil), of: fp()))
        #expect(Dedupe.isLikelyDuplicate(fp(merchant: "EXITO CALLE 80"), of: fp()))
        #expect(Dedupe.isLikelyDuplicate(fp(), of: fp(merchant: "Exito Calle 80")))
        // Prefix must end on a word boundary.
        #expect(!Dedupe.isLikelyDuplicate(fp(merchant: "Exitos"), of: fp()))
    }

    @Test func fromTransaction() {
        let t = Transaction(amount: cop(45_900), date: base, merchant: "Éxito", cardLast4: "1234")
        #expect(DedupeFingerprint(t) == fp())
    }

    @Test func searchRange() {
        let range = Dedupe.searchRange(around: base)
        #expect(range.lowerBound == base.addingTimeInterval(-600))
        #expect(range.upperBound == base.addingTimeInterval(600))
    }
}
