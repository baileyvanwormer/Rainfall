import XCTest
@testable import Rainfall

/// RF-406: the rain gauge appears only while it rains.
final class BreakGaugeTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let plan = SessionPlan(preset: .fiftyTen, length: .hours(4)) // 4 loops of 50/10

    private func moment(_ s: ActiveSession, _ at: TimeInterval, reduceMotion: Bool = false) -> SceneMoment {
        SceneMoment.make(session: s, now: t0 + at, reduceMotion: reduceMotion)
    }

    /// Advanced to the first Break, which starts at 3000 s.
    private func inFirstBreak() -> ActiveSession {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 3000)
        return s
    }

    func testHiddenForTheWholeFirstFocus() {
        let s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        for at in [0.0, 1, 600, 2999] {
            XCTAssertEqual(moment(s, at).gauge, 0, "at \(at)")
        }
    }

    func testFadesInOverAboutOneSecondAtBreakStart() {
        let s = inFirstBreak()
        XCTAssertEqual(moment(s, 3000).gauge, 0)
        XCTAssertEqual(moment(s, 3000.5).gauge, 0.5, accuracy: 0.01)
        XCTAssertEqual(moment(s, 3001).gauge, 1)
        XCTAssertEqual(moment(s, 3300).gauge, 1, "stays for the rest of the Break")
    }

    func testFillsFromPreviousLevelInTimeWithTheRain() {
        let s = inFirstBreak()
        let pour = SceneMoment.Gauge.pour
        XCTAssertEqual(moment(s, 3000).gaugeFocus, 0, "starts at the earlier loops' level")
        XCTAssertEqual(moment(s, 3000 + pour / 2).gaugeFocus, 1500, accuracy: 1)
        XCTAssertEqual(moment(s, 3000 + pour).gaugeFocus, 3000, "full credit once the rain is in")
    }

    func testSecondBreakStartsAtFirstLoopLevel() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 6600) // second Break
        XCTAssertEqual(moment(s, 6600).gaugeFocus, 3000)
        XCTAssertEqual(moment(s, 6600 + 60).gaugeFocus, 6000)
    }

    func testFadesOutAsTheNextFocusBegins() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 3600)
        XCTAssertEqual(moment(s, 3600).gauge, 1)
        XCTAssertLessThan(moment(s, 3600.5).gauge, 1)
        XCTAssertEqual(moment(s, 3601).gauge, 0)
        XCTAssertEqual(moment(s, 3600.5).gaugeFocus, 3000, "keeps its level while fading")
    }

    func testPauseFreezesTheFill() {
        var s = inFirstBreak()
        s.pause(at: t0 + 3002)
        let frozen = moment(s, 3002).gaugeFocus
        XCTAssertEqual(moment(s, 3500).gaugeFocus, frozen)
        s.resume(at: t0 + 3500)
        XCTAssertEqual(moment(s, 3500).gaugeFocus, frozen, accuracy: 0.001)
        XCTAssertGreaterThan(moment(s, 3501).gaugeFocus, frozen, "continues after resume")
    }

    func testOpeningMidBreakShowsItAlreadyFilled() {
        // App opened (or restored) 2 minutes into the Break.
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 3120)
        XCTAssertEqual(moment(s, 3120).gauge, 1)
        XCTAssertEqual(moment(s, 3120).gaugeFocus, 3000)
    }

    func testReduceMotionCrossfadesInAtTheNewLevel() {
        let s = inFirstBreak()
        XCTAssertEqual(moment(s, 3000, reduceMotion: true).gaugeFocus, 3000)
        XCTAssertEqual(moment(s, 3000.5, reduceMotion: true).gauge, 0.5, accuracy: 0.01)
    }

    func testSessionProgressSummary() {
        let s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        XCTAssertEqual(s.progressSummary(at: t0 + 600), "Loop 1 of 4 · 3 hr 50 min left")
        let free = ActiveSession.start(plan: SessionPlan(preset: .fiftyTen, length: .freeRange), genre: .lofi, at: t0)
        XCTAssertEqual(free.progressSummary(at: t0 + 600), "Loop 1 · 10 min focused")
    }
}
