import Foundation

enum Genre: String, Codable, CaseIterable, Identifiable {
    case lofi, jazz, piano, ambient

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .lofi: "Lofi"
        case .jazz: "Chill Jazz"
        case .piano: "Piano"
        case .ambient: "Ambient"
        }
    }

    var symbol: String {
        switch self {
        case .lofi: "headphones"
        case .jazz: "music.quarternote.3"
        case .piano: "pianokeys"
        case .ambient: "cloud.fog"
        }
    }
}

/// A Focus/Break pair (RF-301). Only clean presets exist (RF-302).
struct IntervalPreset: Codable, Hashable, Identifiable {
    let focusMinutes: Int
    let breakMinutes: Int

    var id: String { "\(focusMinutes)/\(breakMinutes)" }
    var label: String { "\(focusMinutes) / \(breakMinutes)" }
    var loopMinutes: Int { focusMinutes + breakMinutes }

    /// RF-302: a loop must divide evenly into an hour so every total is a whole number of loops.
    var isClean: Bool { loopMinutes > 0 && 60 % loopMinutes == 0 }

    static let fiftyTen = IntervalPreset(focusMinutes: 50, breakMinutes: 10)
    static let fortyFiveFifteen = IntervalPreset(focusMinutes: 45, breakMinutes: 15)
    static let twentyFiveFive = IntervalPreset(focusMinutes: 25, breakMinutes: 5)

    static let all: [IntervalPreset] = [.fiftyTen, .fortyFiveFifteen, .twentyFiveFive]
    static let `default` = fiftyTen

    static func preset(id: String) -> IntervalPreset? { all.first { $0.id == id } }
}

/// Total session length (RF-303).
enum SessionLength: Codable, Hashable, Identifiable {
    case hours(Int)
    case freeRange

    static let all: [SessionLength] = (1...10).map { .hours($0) } + [.freeRange]
    static let `default` = SessionLength.hours(2)

    var id: String {
        switch self {
        case .hours(let h): "h\(h)"
        case .freeRange: "free"
        }
    }

    var label: String {
        switch self {
        case .hours(let h): "\(h) hr"
        case .freeRange: "Free-range"
        }
    }

    init?(id: String) {
        if id == "free" {
            self = .freeRange
        } else if id.hasPrefix("h"), let h = Int(id.dropFirst()), (1...10).contains(h) {
            self = .hours(h)
        } else {
            return nil
        }
    }
}

enum BlockKind: String, Codable {
    case focus
    case rest

    var label: String { self == .focus ? "Focus" : "Break" }
}

/// Everything needed to lay out a session's blocks: Focus, Break, Focus, Break…
struct SessionPlan: Codable, Equatable {
    var preset: IntervalPreset
    var length: SessionLength
    var longBreakEnabled = false

    /// RF-303: the optional longer break comes after every 4th loop.
    static let longBreakEvery = 4
    static let longBreakMultiplier = 3

    /// Seconds in one plan minute. Debug builds can shrink this with `-RFSecondsPerMinute 2`
    /// to watch a whole session in a few minutes.
    static var secondsPerMinute: TimeInterval = 60

    var totalLoops: Int? {
        switch length {
        case .hours(let h): h * 60 / preset.loopMinutes
        case .freeRange: nil
        }
    }

    var blockCount: Int? { totalLoops.map { $0 * 2 } }

    func kind(ofBlock index: Int) -> BlockKind { index % 2 == 0 ? .focus : .rest }

    /// 1-based loop number a block belongs to.
    func loop(ofBlock index: Int) -> Int { index / 2 + 1 }

    func isLongBreak(_ index: Int) -> Bool {
        guard longBreakEnabled, kind(ofBlock: index) == .rest else { return false }
        let loop = loop(ofBlock: index)
        guard loop % Self.longBreakEvery == 0 else { return false }
        // The last Break of a timed session ends it on time, so it stays normal.
        if let totalLoops, loop == totalLoops { return false }
        return true
    }

    func duration(ofBlock index: Int) -> TimeInterval {
        let minutes: Int
        switch kind(ofBlock: index) {
        case .focus: minutes = preset.focusMinutes
        case .rest: minutes = isLongBreak(index) ? preset.breakMinutes * Self.longBreakMultiplier : preset.breakMinutes
        }
        return TimeInterval(minutes) * Self.secondsPerMinute
    }

    var focusDuration: TimeInterval { duration(ofBlock: 0) }

    /// Planned Focus time for the whole session; nil for Free-range.
    var plannedFocusSeconds: TimeInterval? {
        totalLoops.map { TimeInterval($0) * focusDuration }
    }

    var totalDuration: TimeInterval? {
        blockCount.map { count in (0..<count).reduce(0) { $0 + duration(ofBlock: $1) } }
    }
}
