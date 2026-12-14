import ActivityKit
import Foundation

/// De lopende timer op het vergrendelscherm en in het eiland (Live Activity). De app zet hem neer en werkt hem bij.
struct TimerActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var client: String
        var title: String
        /// Het moment waarop de klok op 0:00 stond (het begin van dit stuk min wat er al op stond).
        var zero: Date
        /// Hoeveel andere timers er ook lopen.
        var others: Int
    }
}
