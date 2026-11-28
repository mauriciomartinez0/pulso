import Foundation
import Testing
@testable import PulsoCore

@Suite("MessageIntake")
struct MessageIntakeTests {
    @Test func senderNormalization() {
        #expect(MessageIntake.normalizedSender(nil) == nil)
        #expect(MessageIntake.normalizedSender("   ") == nil)
        #expect(MessageIntake.normalizedSender(" 85954 ") == "85954")
        #expect(MessageIntake.normalizedSender(String(repeating: "a", count: 60))?.count == 40)
    }

    @Test func boundedText() {
        #expect(MessageIntake.boundedText("hola") == "hola")
        let long = String(repeating: "a", count: 5_000)
        #expect(MessageIntake.boundedText(long).utf8.count == 1024)
        // Multi-byte characters are never split.
        let accents = String(repeating: "é", count: 600) // 2 bytes each
        let bounded = MessageIntake.boundedText(accents)
        #expect(bounded.utf8.count == 1024 && bounded.count == 512)
    }

    @Test func debounce() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        #expect(MessageIntake.shouldRecord(sender: "Banco", at: t0, previousSender: nil, previousDate: nil))
        #expect(!MessageIntake.shouldRecord(sender: "Banco", at: t0.addingTimeInterval(4.9), previousSender: " Banco", previousDate: t0))
        #expect(MessageIntake.shouldRecord(sender: "Banco", at: t0.addingTimeInterval(5), previousSender: "Banco", previousDate: t0))
        #expect(MessageIntake.shouldRecord(sender: "Nequi", at: t0.addingTimeInterval(1), previousSender: "Banco", previousDate: t0))
        #expect(!MessageIntake.shouldRecord(sender: nil, at: t0.addingTimeInterval(1), previousSender: " ", previousDate: t0))
    }

    @Test func cap() {
        #expect(MessageIntake.overflowAfterInsert(existingCount: 0) == 0)
        #expect(MessageIntake.overflowAfterInsert(existingCount: 199) == 0)
        #expect(MessageIntake.overflowAfterInsert(existingCount: 200) == 1)
        #expect(MessageIntake.overflowAfterInsert(existingCount: 250) == 51)
    }
}
