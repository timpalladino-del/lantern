import Foundation
import ActivityKit

/// The outage clocks on the Lock Screen and in the Dynamic Island.
struct OutageActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var fridgeDeadline: Date
        var freezerDeadline: Date
        var freezerIsFull: Bool
    }

    var startedAt: Date
}
