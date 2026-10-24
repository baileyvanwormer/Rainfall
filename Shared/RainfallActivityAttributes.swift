import ActivityKit
import Foundation

/// The Live Activity model shared by the app and the widget extension (RF-502).
struct RainfallActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var isFocus: Bool
        var blockLabel: String
        var blockStart: Date
        var blockEnd: Date
        /// Set while paused; the countdown then shows this frozen value.
        var pausedRemaining: TimeInterval?
        var loop: Int
        /// Nil for a Free-range session.
        var totalLoops: Int?
        /// When the whole session ends; nil for Free-range or while paused (RF-406).
        var sessionEnd: Date?
        /// Time left in the whole session while paused.
        var pausedSessionRemaining: TimeInterval?

        var loopText: String {
            if let totalLoops { return "Loop \(loop) of \(totalLoops)" }
            return "Loop \(loop)"
        }
    }

    var genreName: String
    var intervalLabel: String
}
