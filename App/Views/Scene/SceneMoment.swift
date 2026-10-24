import Foundation

/// Everything the scene draws at one instant, derived from the timer engine (RF-403).
///
/// It's computed from the session's timestamps, never animated on its own, so it's in sync
/// after locking and freezes in place while paused.
struct SceneMoment {
    var palette: ScenePalette
    /// Position along the arc: 0 bottom-left (dawn) → 1 bottom-right (night).
    var arc: Double
    var celestialOpacity: Double
    var starOpacity: Double
    /// Rain coverage 0...1.
    var rain: Double
    /// A continuous clock for rain motion that never jumps between blocks and stops when paused.
    var rainTime: TimeInterval
    /// RF-406: the rain gauge shows only while it rains. 0 hidden, 1 fully shown.
    var gauge: Double = 0
    /// Focus time the gauge shows: earlier loops, plus the block just finished as it pours in.
    var gaugeFocus: TimeInterval = 0

    /// RF-406 timing. The gauge fades in with the bell at Break start, fills in time with the
    /// rain fading in, and fades out as the rain clears at the next dawn.
    enum Gauge {
        static let fadeIn: TimeInterval = 1
        static let fadeOut: TimeInterval = 1
        static let pour = AudioEngine.crossfadeDuration
    }

    /// Sun turns into the moon over the second half of the arc.
    var moonness: Double { smoothstep(0.5, 1, arc) }

    static let home = SceneMoment(palette: .dawn, arc: 0.035, celestialOpacity: 1, starOpacity: 0, rain: 0, rainTime: 0)

    static func make(session: ActiveSession, now: Date, reduceMotion: Bool) -> SceneMoment {
        let fade = AudioEngine.crossfadeDuration
        let elapsed = session.elapsed(at: now)
        let before = (0..<session.blockIndex).reduce(0) { $0 + session.plan.duration(ofBlock: $1) }
        let rainTime = before + elapsed

        switch session.kind {
        case .focus:
            var arc = session.progress(at: now)
            // Reduce Motion: the sun steps instead of gliding.
            if reduceMotion { arc = (arc * 48).rounded(.down) / 48 }
            let day = ScenePalette.day(arc)
            // After a Break, dawn returns as the rain clears with the crossfade.
            let dawn = session.blockIndex == 0 ? 1 : smoothstep(elapsed / fade)
            return SceneMoment(
                palette: ScenePalette.night.mixed(with: day, dawn),
                arc: arc,
                celestialOpacity: dawn,
                starOpacity: max(smoothstep(0.78, 1, arc), 1 - dawn) * 0.9,
                rain: 1 - dawn,
                rainTime: rainTime,
                gauge: session.blockIndex == 0 ? 0 : 1 - smoothstep(elapsed / Gauge.fadeOut),
                gaugeFocus: session.focusSeconds
            )
        case .rest:
            let rain = smoothstep(elapsed / fade)
            return SceneMoment(
                palette: .night,
                arc: 1,
                celestialOpacity: 1 - 0.55 * rain,
                starOpacity: 0.9 - 0.6 * rain,
                rain: rain,
                rainTime: rainTime,
                gauge: smoothstep(elapsed / Gauge.fadeIn),
                // Reduce Motion: no fill animation; the gauge crossfades in at its new level.
                gaugeFocus: reduceMotion ? session.focusSeconds
                    : session.gaugeFocusSeconds(at: now, pourDuration: Gauge.pour)
            )
        }
    }
}
