import Foundation
import SwiftData

/// Spike-only model proving the shared SwiftData store. Replaced by real models in Phase 1.
@Model
final class SpikeEntry {
    var amountMinor: Int64
    var text: String
    var date: Date

    init(amountMinor: Int64, text: String, date: Date) {
        self.amountMinor = amountMinor
        self.text = text
        self.date = date
    }
}
