import SwiftUI

/// The day-in-a-loop scene: sky, stars, the sun becoming the moon, and distant hills (RF-403).
/// Drawn with Canvas so it holds 60 fps.
struct SkyView: View {
    var moment: SceneMoment

    var body: some View {
        Canvas { context, size in
            drawSky(&context, size)
            drawStars(&context, size)
            drawCelestial(&context, size)
            drawHills(&context, size)
        }
        .accessibilityHidden(true)
    }

    private func drawSky(_ context: inout GraphicsContext, _ size: CGSize) {
        let gradient = Gradient(colors: [moment.palette.skyTop.color, moment.palette.skyBottom.color])
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func drawStars(_ context: inout GraphicsContext, _ size: CGSize) {
        guard moment.starOpacity > 0.01 else { return }
        for i in 0..<70 {
            let x = noise01(i, 1) * size.width
            let y = noise01(i, 2) * size.height * 0.62
            let r = 0.5 + noise01(i, 3) * 1.1
            let twinkle = 0.65 + 0.35 * sin(moment.rainTime * (0.4 + noise01(i, 4)) + noise01(i, 5) * 6)
            let alpha = moment.starOpacity * (0.25 + noise01(i, 6) * 0.55) * twinkle
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(Palette.cloud.color.opacity(alpha)))
        }
    }

    private func drawCelestial(_ context: inout GraphicsContext, _ size: CGSize) {
        guard moment.celestialOpacity > 0.01 else { return }
        let p = moment.arc
        let horizon = size.height * 0.8
        let center = CGPoint(x: size.width * (0.12 + 0.76 * p),
                             y: horizon - size.height * 0.56 * sin(.pi * p))
        let radius = min(size.width, size.height) * 0.072
        let m = moment.moonness
        let body = Palette.sunGold.mixed(with: Palette.moonSilver, m)
        // Warm gold glow cools to silver as the sun becomes the moon.
        let glow = Palette.sunGold.mixed(with: Palette.mist.mixed(with: Palette.moonSilver, 0.5), m)
        let opacity = moment.celestialOpacity

        let glowRadius = radius * (4.2 - 1.4 * m)
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - glowRadius, y: center.y - glowRadius, width: glowRadius * 2, height: glowRadius * 2)),
            with: .radialGradient(
                Gradient(colors: [glow.color.opacity(0.42 * opacity), glow.color.opacity(0.12 * opacity), .clear]),
                center: center, startRadius: radius * 0.6, endRadius: glowRadius))

        let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: disc), with: .color(body.color.opacity(opacity)))

        // Maria appear as it becomes a full moon.
        if m > 0.01 {
            let maria: [(CGFloat, CGFloat, CGFloat)] = [(-0.3, -0.25, 0.28), (0.2, 0.1, 0.22), (-0.1, 0.35, 0.16), (0.35, -0.35, 0.12)]
            for (dx, dy, r) in maria {
                let rect = CGRect(x: center.x + dx * radius - r * radius, y: center.y + dy * radius - r * radius,
                                  width: r * radius * 2, height: r * radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(Palette.dusk.color.opacity(0.13 * m * opacity)))
            }
        }
    }

    private func drawHills(_ context: inout GraphicsContext, _ size: CGSize) {
        func hill(baseline: CGFloat, amplitude: CGFloat, waves: [(Double, Double, Double)]) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            let steps = 48
            for s in 0...steps {
                let x = Double(s) / Double(steps)
                let y = waves.reduce(0) { $0 + sin(x * $1.0 * .pi * 2 + $1.1) * $1.2 }
                path.addLine(to: CGPoint(x: CGFloat(x) * size.width, y: size.height * baseline - CGFloat(y) * size.height * amplitude))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            return path
        }
        context.fill(hill(baseline: 0.81, amplitude: 0.03, waves: [(1.1, 0.6, 1), (2.7, 2.1, 0.45)]),
                     with: .color(moment.palette.hillFar.color))
        context.fill(hill(baseline: 0.885, amplitude: 0.035, waves: [(0.8, 2.4, 1), (2.1, 0.3, 0.5)]),
                     with: .color(moment.palette.hillNear.color))
    }
}

/// Stable pseudo-random value in 0..<1 for particle `i`.
func noise01(_ i: Int, _ salt: Int) -> Double {
    let v = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
    return v - v.rounded(.down)
}
