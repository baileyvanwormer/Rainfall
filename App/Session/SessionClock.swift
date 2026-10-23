import Foundation

/// Wall-clock dates driven by a monotonic clock while the process is alive (RF-102).
///
/// `ContinuousClock` keeps counting through device sleep and ignores changes to the system
/// clock, so a running session can't be corrupted by the user changing the time. Dates are
/// still what gets persisted, since nothing monotonic survives app termination.
final class SessionClock {
    private var anchorDate = Date()
    private var anchorInstant = ContinuousClock.now

    var now: Date {
        anchorDate.addingTimeInterval((ContinuousClock.now - anchorInstant).timeInterval)
    }

    /// How far the wall clock has drifted from monotonic time since the last anchor.
    var drift: TimeInterval { Date().timeIntervalSince(now) }

    /// Re-anchors to the wall clock and returns the jump, so stored dates can be shifted by it.
    @discardableResult
    func rebase() -> TimeInterval {
        let jump = drift
        anchorDate = Date()
        anchorInstant = .now
        return jump
    }
}

extension Duration {
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
