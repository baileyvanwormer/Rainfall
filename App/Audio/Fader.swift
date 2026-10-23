import AVFoundation
import QuartzCore

/// Ramps player-node volumes over time (RF-203, RF-408).
///
/// Fades use equal-power curves so a crossfade between music and rain keeps constant loudness.
/// Driven from the main queue, which keeps running while background audio plays.
@MainActor
final class Fader {
    private struct Ramp {
        let node: AVAudioPlayerNode
        let from: Float
        let to: Float
        let start: CFTimeInterval
        let duration: TimeInterval
        let completion: (() -> Void)?
    }

    private var ramps: [ObjectIdentifier: Ramp] = [:]
    private var timer: DispatchSourceTimer?

    /// Starts a ramp from the node's current volume. A new ramp on the same node replaces the old one.
    func ramp(_ node: AVAudioPlayerNode, to target: Float, duration: TimeInterval, completion: (() -> Void)? = nil) {
        guard duration > 0 else {
            node.volume = target
            ramps[ObjectIdentifier(node)] = nil
            completion?()
            return
        }
        ramps[ObjectIdentifier(node)] = Ramp(node: node, from: node.volume, to: target,
                                             start: CACurrentMediaTime(), duration: duration, completion: completion)
        startTimer()
    }

    func cancelAll() {
        ramps.removeAll()
        stopTimer()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.resume()
        self.timer = timer
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        var finished: [(() -> Void)?] = []
        for (key, ramp) in ramps {
            let x = Float(min(1, (now - ramp.start) / ramp.duration))
            // Equal-power: rising follows sin, falling follows 1 - cos.
            let shaped = ramp.to >= ramp.from ? sin(x * .pi / 2) : 1 - cos(x * .pi / 2)
            ramp.node.volume = ramp.from + (ramp.to - ramp.from) * shaped
            if x >= 1 {
                ramps[key] = nil
                finished.append(ramp.completion)
            }
        }
        if ramps.isEmpty { stopTimer() }
        finished.forEach { $0?() }
    }
}
