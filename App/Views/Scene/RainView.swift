import SwiftUI

/// Full-screen rainfall drawn over the scene and the UI during Break (RF-403).
/// Thin, translucent streaks so the timer stays readable underneath.
struct RainView: View {
    var amount: Double
    var time: TimeInterval
    var reduceMotion: Bool
    var dropCount = 230

    var body: some View {
        Canvas { context, size in
            guard amount > 0.005 else { return }
            // Reduce Motion: a soft static overlay instead of falling rain.
            let t = reduceMotion ? 0 : time
            let alphaScale = reduceMotion ? 0.55 : 1
            let color = Palette.cloud.color
            let slant = 0.09

            if reduceMotion {
                context.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .color(Palette.mist.color.opacity(0.06 * amount)))
            }

            for i in 0..<dropCount {
                let depth = noise01(i, 11)
                let speed = 620 + depth * 760
                let length = 10 + depth * 24
                let travel = size.height + length
                let y = (t * speed + noise01(i, 12) * travel).truncatingRemainder(dividingBy: travel) - length
                let x = noise01(i, 13) * (size.width + 60) - 30 + y * slant
                var path = Path()
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x - length * slant, y: y - length))
                let alpha = (0.1 + depth * 0.3) * amount * alphaScale
                context.stroke(path, with: .color(color.opacity(alpha)), lineWidth: 0.7 + depth * 0.9)
            }

            guard !reduceMotion else { return }
            // Ripples where drops meet the ground.
            for j in 0..<26 {
                let cycle = t * (0.7 + noise01(j, 21) * 0.6) + noise01(j, 22)
                let phase = cycle - cycle.rounded(.down)
                // Each ripple moves to a new spot only when its cycle restarts.
                let spot = j * 97 + Int(cycle.rounded(.down))
                let x = noise01(spot, 23) * size.width
                let y = size.height * (0.9 + noise01(spot, 24) * 0.08)
                let r = 2 + phase * 11
                let rect = CGRect(x: x - r, y: y - r * 0.3, width: r * 2, height: r * 0.6)
                context.stroke(Path(ellipseIn: rect), with: .color(color.opacity((1 - phase) * 0.22 * amount)), lineWidth: 0.8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
