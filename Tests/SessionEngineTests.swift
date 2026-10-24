import XCTest
@testable import Rainfall

final class SessionPlanTests: XCTestCase {
    // RF-302
    func testEveryPresetIsClean() {
        for preset in IntervalPreset.all {
            XCTAssertTrue(preset.isClean, preset.id)
        }
        XCTAssertTrue(IntervalPreset(focusMinutes: 20, breakMinutes: 10).isClean)
        XCTAssertTrue(IntervalPreset(focusMinutes: 40, breakMinutes: 20).isClean)
        XCTAssertFalse(IntervalPreset(focusMinutes: 35, breakMinutes: 10).isClean)
    }

    // RF-303
    func testLoopCounts() {
        XCTAssertEqual(SessionPlan(preset: .fiftyTen, length: .hours(3)).totalLoops, 3)
        XCTAssertEqual(SessionPlan(preset: .twentyFiveFive, length: .hours(2)).totalLoops, 4)
        XCTAssertEqual(SessionPlan(preset: .fortyFiveFifteen, length: .hours(10)).totalLoops, 10)
        XCTAssertNil(SessionPlan(preset: .fiftyTen, length: .freeRange).totalLoops)
    }

    // RF-303: every total from 1 to 10 hr ends exactly on time.
    func testEveryTotalEndsExactlyOnTime() {
        for preset in IntervalPreset.all {
            for hours in 1...10 {
                let plan = SessionPlan(preset: preset, length: .hours(hours))
                XCTAssertEqual(plan.totalDuration, TimeInterval(hours * 3600), "\(preset.id) \(hours)h")
            }
        }
    }

    func testLongBreakAfterEveryFourthLoopButNotTheLast() {
        let plan = SessionPlan(preset: .twentyFiveFive, length: .hours(4), longBreakEnabled: true) // 8 loops
        XCTAssertEqual(plan.duration(ofBlock: 1), 300)
        XCTAssertEqual(plan.duration(ofBlock: 7), 900) // after loop 4
        XCTAssertEqual(plan.duration(ofBlock: 15), 300) // last break stays normal
        XCTAssertFalse(SessionPlan(preset: .twentyFiveFive, length: .hours(4)).isLongBreak(7))
    }

    func testLengthIDsRoundTrip() {
        for length in SessionLength.all {
            XCTAssertEqual(SessionLength(id: length.id), length)
        }
    }
}

final class ActiveSessionTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let plan = SessionPlan(preset: .fiftyTen, length: .hours(2))

    // RF-101
    func testStartBeginsFocus() {
        let s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        XCTAssertEqual(s.phase, .focus)
        XCTAssertEqual(s.blockEndsAt, t0 + 3000)
        XCTAssertEqual(s.remaining(at: t0 + 10), 2990)
    }

    // RF-102: a full locked block, then unlock.
    func testRemainingAfterLongGap() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        let events = s.advance(to: t0 + 3000.4)
        XCTAssertEqual(s.phase, .rest)
        XCTAssertEqual(s.remaining(at: t0 + 3000.4), 599.6, accuracy: 0.001)
        XCTAssertEqual(events, [.focusCompleted(seconds: 3000, countsRainfall: true), .blockChanged(to: .rest, at: t0 + 3000)])
    }

    // RF-103
    func testFocusRollsIntoBreakAndBack() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 3000)
        XCTAssertEqual(s.kind, .rest)
        let events = s.advance(to: t0 + 3600)
        XCTAssertEqual(s.kind, .focus)
        XCTAssertEqual(s.loop, 2)
        XCTAssertEqual(s.loopsCompleted, 1)
        XCTAssertEqual(events, [.blockChanged(to: .focus, at: t0 + 3600)])
    }

    // RF-104
    func testPauseFreezesAndResumeRestores() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        s.pause(at: t0 + 100)
        XCTAssertEqual(s.phase, .paused)
        XCTAssertEqual(s.remaining(at: t0 + 5000), 2900)
        XCTAssertEqual(s.advance(to: t0 + 5000), [])
        s.resume(at: t0 + 5000)
        XCTAssertEqual(s.remaining(at: t0 + 5000), 2900)
        XCTAssertEqual(s.blockEndsAt, t0 + 7900)
    }

    func testSkipCreditsSpentFocus() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        let events = s.skip(at: t0 + 600)
        XCTAssertEqual(s.kind, .rest)
        XCTAssertEqual(s.focusSeconds, 600)
        XCTAssertEqual(s.loopsCompleted, 0)
        XCTAssertEqual(events, [.focusPartial(seconds: 600), .blockChanged(to: .rest, at: t0 + 600)])
        XCTAssertEqual(s.blockEndsAt, t0 + 1200)
    }

    func testSkippingLastBreakCompletes() {
        var s = ActiveSession.start(plan: SessionPlan(preset: .fiftyTen, length: .hours(1)), genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 3000)
        let events = s.skip(at: t0 + 3100)
        XCTAssertEqual(events, [.completed])
        XCTAssertEqual(s.ending, .finished)
    }

    // RF-407 / RF-1202
    func testEndEarlyCreditsPartialFocus() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 3600)
        let events = s.end(at: t0 + 3600 + 1200)
        XCTAssertEqual(s.focusSeconds, 4200)
        XCTAssertEqual(s.ending, .endedEarly)
        XCTAssertEqual(events, [.focusPartial(seconds: 1200), .completed])
    }

    func testEndWhilePausedCreditsUpToPause() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        s.pause(at: t0 + 500)
        _ = s.end(at: t0 + 9000)
        XCTAssertEqual(s.focusSeconds, 500)
    }

    // RF-105
    func testRestoreFinishedWhileKilled() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        let events = s.advance(to: t0 + 99_999)
        XCTAssertTrue(s.isComplete)
        XCTAssertEqual(s.endedAt, t0 + 7200)
        XCTAssertEqual(s.focusSeconds, 6000)
        XCTAssertEqual(events.filter { if case .focusCompleted = $0 { true } else { false } }.count, 2)
        XCTAssertEqual(events.last, .completed)
    }

    func testRainfallCountsOncePerSession() {
        var s = ActiveSession.start(plan: SessionPlan(preset: .twentyFiveFive, length: .hours(2)), genre: .lofi, at: t0)
        let counts = s.advance(to: t0 + 7200).compactMap { event -> Bool? in
            if case .focusCompleted(_, let counts) = event { return counts }
            return nil
        }
        XCTAssertEqual(counts, [true, false, false, false])
    }

    func testFreeRangeRunsUntilEnded() {
        var s = ActiveSession.start(plan: SessionPlan(preset: .fiftyTen, length: .freeRange), genre: .piano, at: t0)
        _ = s.advance(to: t0 + 36_000 + 1)
        XCTAssertFalse(s.isComplete)
        XCTAssertEqual(s.loop, 11)
        XCTAssertNil(s.sessionRemaining(at: t0))
    }

    // RF-303
    func testSessionRemainingAndEndTime() {
        let s = ActiveSession.start(plan: SessionPlan(preset: .twentyFiveFive, length: .hours(2)), genre: .lofi, at: t0)
        XCTAssertEqual(s.sessionRemaining(at: t0), 7200)
        XCTAssertEqual(s.estimatedEnd(at: t0 + 60), t0 + 7200)
    }

    // RF-406
    func testGaugePoursDuringBreak() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        _ = s.advance(to: t0 + 3000)
        XCTAssertEqual(s.gaugeFocusSeconds(at: t0 + 3000, pourDuration: 40), 0)
        XCTAssertEqual(s.gaugeFocusSeconds(at: t0 + 3020, pourDuration: 40), 1500)
        XCTAssertEqual(s.gaugeFocusSeconds(at: t0 + 3100, pourDuration: 40), 3000)
    }

    // RF-102: clock changes shift stored dates without changing remaining time.
    func testShiftKeepsRemaining() {
        var s = ActiveSession.start(plan: plan, genre: .lofi, at: t0)
        let before = s.remaining(at: t0 + 100)
        s.shift(by: 3600)
        XCTAssertEqual(s.remaining(at: t0 + 3700), before)
    }

    func testCodableRoundTrip() throws {
        var s = ActiveSession.start(plan: plan, genre: .jazz, at: t0)
        s.pause(at: t0 + 3)
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(ActiveSession.self, from: data), s)
    }
}

final class ProfileTests: XCTestCase {
    func testNameRules() {
        XCTAssertNil(ProfileStore.sanitized("   "))
        XCTAssertNil(ProfileStore.sanitized(""))
        XCTAssertEqual(ProfileStore.sanitized(" Bailey "), "Bailey")
        XCTAssertEqual(ProfileStore.sanitized(String(repeating: "a", count: 40))?.count, 24)
    }

    // RF-1204: Skip stores no name, and clearing a name removes it.
    func testSkipAndClearMeanNoName() {
        let defaults = UserDefaults(suiteName: "test.\(UUID())")!
        let profile = ProfileStore(defaults: defaults)
        profile.finishOnboarding(name: nil)
        XCTAssertNil(profile.name)
        profile.setName("Bailey")
        XCTAssertEqual(ProfileStore(defaults: defaults).name, "Bailey")
        profile.setName("  ")
        XCTAssertNil(profile.name)
        XCTAssertNil(ProfileStore(defaults: defaults).name)
    }

    func testLegacySkippedNameBecomesNoName() {
        let defaults = UserDefaults(suiteName: "test.\(UUID())")!
        defaults.set("Raindrop", forKey: "profile.name")
        XCTAssertNil(ProfileStore(defaults: defaults).name)
        XCTAssertNil(defaults.string(forKey: "profile.name"))
    }

    func testTotalsPersist() {
        let defaults = UserDefaults(suiteName: "test.\(UUID())")!
        let profile = ProfileStore(defaults: defaults)
        profile.addFocus(seconds: 7200)
        profile.addRainfall()
        let reloaded = ProfileStore(defaults: defaults)
        XCTAssertEqual(reloaded.lifetimeFocusSeconds, 7200)
        XCTAssertEqual(reloaded.summary, "2 hr studied · 1 rainfall")
    }
}

final class ShuffleQueueTests: XCTestCase {
    private func track(_ id: String) -> Track {
        Track(id: id, title: id, artist: "A", genre: .lofi, duration: 100, file: "tracks/\(id).m4a",
              sha256: "", license: "test", bundled: true)
    }

    // RF-201: loops the catalog without the same track twice in a row.
    func testNeverRepeatsBackToBack() {
        var queue = ShuffleQueue(genre: .lofi, tracks: ["a", "b", "c"].map(track))
        var previous: Track?
        for _ in 0..<300 {
            let next = queue.next()
            XCTAssertNotEqual(next, previous)
            previous = next
        }
    }

    func testPlaysEveryTrackBeforeRepeating() {
        var queue = ShuffleQueue(genre: .lofi, tracks: ["a", "b", "c"].map(track))
        XCTAssertEqual(Set((0..<3).compactMap { _ in queue.next()?.id }), ["a", "b", "c"])
    }

    func testSingleTrackStillPlays() {
        var queue = ShuffleQueue(genre: .lofi, tracks: [track("a")])
        XCTAssertEqual(queue.next()?.id, "a")
        XCTAssertEqual(queue.next()?.id, "a")
    }
}

final class GaugeScaleTests: XCTestCase {
    func testTimedSessionFillsToPlannedFocus() {
        let scale = GaugeScale(focusSeconds: 5 * 3600, plannedFocus: 10 * 3600)
        XCTAssertEqual(scale.level, 0.5)
        XCTAssertEqual(scale.ticks.count, 9)
    }

    // RF-406: Free-range marks extend smoothly with no jump in level.
    func testFreeRangeLevelIsContinuous() {
        var last = 0.0
        for minute in stride(from: 1, through: 600, by: 1) {
            let level = GaugeScale(focusSeconds: TimeInterval(minute * 60), plannedFocus: nil).level
            XCTAssertLessThan(abs(level - last), 0.02, "jump at \(minute) min")
            last = level
        }
    }
}
