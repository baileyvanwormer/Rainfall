import Foundation

enum SessionPhase: Equatable {
    case idle, focus, rest, paused, complete
}

enum SessionEvent: Equatable {
    /// A Focus block ran to its end. `countsRainfall` is true the first time in a session (RF-1202).
    case focusCompleted(seconds: TimeInterval, countsRainfall: Bool)
    /// Focus time credited from a block that was skipped or ended early.
    case focusPartial(seconds: TimeInterval)
    case blockChanged(to: BlockKind, at: Date)
    case completed
}

/// A running session, computed entirely from stored timestamps (Epic 1).
///
/// Nothing ticks: remaining time is always `blockEndsAt - now`, and `advance(to:)` catches the
/// session up to any moment, which is what makes background, lock, and termination safe
/// (RF-102, RF-103, RF-105).
struct ActiveSession: Codable, Equatable, Identifiable {
    enum Ending: String, Codable {
        case finished, endedEarly
    }

    var id = UUID()
    var plan: SessionPlan
    var genre: Genre
    var startedAt: Date
    var blockIndex = 0
    var blockStartedAt: Date
    var blockEndsAt: Date
    var pausedAt: Date?
    /// Focus time credited so far, Focus blocks only (RF-407).
    var focusSeconds: TimeInterval = 0
    /// The most recent credit, poured into the gauge during the following Break (RF-406).
    var lastFocusCredit: TimeInterval = 0
    /// Focus blocks that ran to completion (RF-103 cycle counter).
    var loopsCompleted = 0
    var countedRainfall = false
    var endedAt: Date?
    var ending: Ending?

    static func start(plan: SessionPlan, genre: Genre, at now: Date) -> ActiveSession {
        ActiveSession(plan: plan, genre: genre, startedAt: now, blockStartedAt: now,
                      blockEndsAt: now.addingTimeInterval(plan.duration(ofBlock: 0)))
    }

    // MARK: State

    var kind: BlockKind { plan.kind(ofBlock: blockIndex) }
    var isPaused: Bool { pausedAt != nil && ending == nil }
    var isComplete: Bool { ending != nil }
    var loop: Int { plan.loop(ofBlock: blockIndex) }
    var blockDuration: TimeInterval { plan.duration(ofBlock: blockIndex) }
    var isLongBreak: Bool { plan.isLongBreak(blockIndex) }

    var phase: SessionPhase {
        if isComplete { return .complete }
        if isPaused { return .paused }
        return kind == .focus ? .focus : .rest
    }

    var blockLabel: String { isLongBreak ? "Long Break" : kind.label }

    func remaining(at now: Date) -> TimeInterval {
        guard !isComplete else { return 0 }
        let reference = pausedAt ?? now
        return min(blockDuration, max(0, blockEndsAt.timeIntervalSince(reference)))
    }

    func elapsed(at now: Date) -> TimeInterval { blockDuration - remaining(at: now) }

    func progress(at now: Date) -> Double {
        guard blockDuration > 0 else { return 1 }
        return elapsed(at: now) / blockDuration
    }

    /// Time left in the whole session, nil for Free-range (RF-303).
    func sessionRemaining(at now: Date) -> TimeInterval? {
        guard let count = plan.blockCount else { return nil }
        guard !isComplete else { return 0 }
        let later = ((blockIndex + 1)..<max(blockIndex + 1, count)).reduce(0) { $0 + plan.duration(ofBlock: $1) }
        return remaining(at: now) + later
    }

    /// e.g. "Loop 2 of 4 · 1 hr 40 min left", or "Loop 3 · 2 hr 10 min focused" for Free-range (RF-303).
    func progressSummary(at now: Date) -> String {
        if let total = plan.totalLoops, let left = sessionRemaining(at: now) {
            return "Loop \(loop) of \(total) · \(Format.duration(left)) left"
        }
        let focused = focusSeconds + (kind == .focus ? elapsed(at: now) : 0)
        return "Loop \(loop) · \(Format.duration(focused)) focused"
    }

    func estimatedEnd(at now: Date) -> Date? {
        sessionRemaining(at: now).map { now.addingTimeInterval($0) }
    }

    /// Focus time for the rain gauge: during a Break the latest credit pours in (RF-406).
    func gaugeFocusSeconds(at now: Date, pourDuration: TimeInterval) -> TimeInterval {
        guard !isComplete, kind == .rest, lastFocusCredit > 0 else { return focusSeconds }
        let pour = min(1, elapsed(at: now) / max(1, min(pourDuration, blockDuration)))
        return focusSeconds - lastFocusCredit * (1 - pour)
    }

    // MARK: Transitions

    /// Rolls the session forward through every block boundary up to `now` (RF-103, RF-105).
    mutating func advance(to now: Date) -> [SessionEvent] {
        guard !isComplete, pausedAt == nil else { return [] }
        var events: [SessionEvent] = []
        while !isComplete, now >= blockEndsAt {
            if kind == .focus {
                let seconds = blockDuration
                focusSeconds += seconds
                lastFocusCredit = seconds
                loopsCompleted += 1
                let counts = !countedRainfall
                countedRainfall = true
                events.append(.focusCompleted(seconds: seconds, countsRainfall: counts))
            }
            events += moveToNextBlock(startingAt: blockEndsAt)
        }
        return events
    }

    /// RF-104: freezes remaining time.
    mutating func pause(at now: Date) {
        guard !isComplete, pausedAt == nil else { return }
        pausedAt = now
    }

    /// RF-104: picks up exactly where the pause left off.
    mutating func resume(at now: Date) {
        guard !isComplete, let pausedAt else { return }
        let delta = max(0, now.timeIntervalSince(pausedAt))
        blockStartedAt.addTimeInterval(delta)
        blockEndsAt.addTimeInterval(delta)
        self.pausedAt = nil
    }

    /// RF-104: jumps to the next block. Focus time already spent in a skipped block still counts.
    mutating func skip(at now: Date) -> [SessionEvent] {
        guard !isComplete else { return [] }
        if isPaused { resume(at: now) }
        var events: [SessionEvent] = []
        if kind == .focus {
            let spent = elapsed(at: now)
            if spent >= 1 {
                focusSeconds += spent
                lastFocusCredit = spent
                events.append(.focusPartial(seconds: spent))
            } else {
                lastFocusCredit = 0
            }
        }
        return events + moveToNextBlock(startingAt: now)
    }

    /// RF-104 / RF-407: ends early, crediting the partial Focus block (RF-1202).
    mutating func end(at now: Date) -> [SessionEvent] {
        guard !isComplete else { return [] }
        var events: [SessionEvent] = []
        if kind == .focus {
            let spent = elapsed(at: now)
            if spent >= 1 {
                focusSeconds += spent
                lastFocusCredit = spent
                events.append(.focusPartial(seconds: spent))
            }
        }
        pausedAt = nil
        ending = .endedEarly
        endedAt = now
        return events + [.completed]
    }

    /// Moves every stored date when the wall clock jumps, so monotonic progress is kept (RF-102).
    mutating func shift(by delta: TimeInterval) {
        startedAt.addTimeInterval(delta)
        blockStartedAt.addTimeInterval(delta)
        blockEndsAt.addTimeInterval(delta)
        pausedAt?.addTimeInterval(delta)
        endedAt?.addTimeInterval(delta)
    }

    private mutating func moveToNextBlock(startingAt start: Date) -> [SessionEvent] {
        let next = blockIndex + 1
        if let count = plan.blockCount, next >= count {
            ending = .finished
            endedAt = start
            return [.completed]
        }
        blockIndex = next
        blockStartedAt = start
        blockEndsAt = start.addingTimeInterval(plan.duration(ofBlock: next))
        return [.blockChanged(to: kind, at: start)]
    }
}
