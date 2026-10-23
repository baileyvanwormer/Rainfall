import SwiftUI

/// A cylindrical rain gauge filled with focus time (RF-406, RF-407).
struct RainGauge: View {
    /// Fill 0...1.
    var level: Double
    /// Hour marks as fractions of the gauge height.
    var ticks: [Double]
    var tickLabels: [String] = []
    var tint: RGB
    var lineWidth: CGFloat = 1.2

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let corner = size.width * 0.42
            let glass = RoundedRectangle(cornerRadius: corner, style: .continuous)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                let phase = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                ZStack {
                    glass.fill(tint.color.opacity(0.08))
                    WaterShape(level: level, phase: phase, amplitude: min(3, size.height * 0.012))
                        .fill(LinearGradient(colors: [Palette.mist.color.opacity(0.95), Palette.rainBlue.color.opacity(0.95)],
                                             startPoint: .top, endPoint: .bottom))
                        .clipShape(glass.inset(by: lineWidth * 1.5))
                    ForEach(Array(ticks.enumerated()), id: \.offset) { index, fraction in
                        let y = size.height * (1 - fraction)
                        HStack(spacing: 4) {
                            Rectangle()
                                .fill(tint.color.opacity(0.55))
                                .frame(width: size.width * 0.22, height: max(0.8, lineWidth * 0.8))
                            if index < tickLabels.count {
                                Text(tickLabels[index])
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(tint.color.opacity(0.75))
                                    .fixedSize()
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(width: size.width, alignment: .leading)
                        .position(x: size.width / 2, y: y)
                    }
                    glass.strokeBorder(tint.color.opacity(0.7), lineWidth: lineWidth)
                    // Glass highlight.
                    glass.inset(by: size.width * 0.16)
                        .trim(from: 0.55, to: 0.7)
                        .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: lineWidth * 1.5, lineCap: .round))
                }
            }
        }
    }
}

/// Water with a gently moving surface. `level` animates; `phase` drives the wave.
struct WaterShape: Shape {
    var level: Double
    var phase: Double
    var amplitude: CGFloat

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let level = min(max(level, 0), 1)
        guard level > 0.001 else { return Path() }
        let surface = rect.maxY - rect.height * level
        // Calm the wave when nearly empty or full.
        let amp = amplitude * CGFloat(min(1, level * 8, (1 - level) * 8 + 0.3))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        let steps = 24
        for s in 0...steps {
            let x = rect.minX + rect.width * CGFloat(s) / CGFloat(steps)
            let wave = sin(Double(s) / Double(steps) * .pi * 2 + phase * 1.6) * 0.7
                + sin(Double(s) / Double(steps) * .pi * 4 - phase * 1.1) * 0.3
            path.addLine(to: CGPoint(x: x, y: surface + CGFloat(wave) * amp))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// How a session maps onto the gauge (RF-406, RF-407).
struct GaugeScale {
    var level: Double
    var ticks: [Double]
    var labels: [String]

    /// Timed sessions fill to planned Focus time. Free-range adds hour marks as the level climbs.
    init(focusSeconds: TimeInterval, plannedFocus: TimeInterval?) {
        let hour: TimeInterval = 3600
        if let plannedFocus, plannedFocus > 0 {
            level = min(1, focusSeconds / plannedFocus)
            let hours = Int((plannedFocus / hour).rounded(.up))
            let marks = (1..<max(1, hours + 1)).map { Double($0) * hour / plannedFocus }.filter { $0 < 0.999 }
            ticks = marks
            labels = marks.indices.map { "\($0 + 1)h" }
        } else {
            // The scale grows continuously once the level passes 80%, so marks slide down
            // smoothly instead of the water jumping when a new hour is added (RF-408).
            let hours = focusSeconds / hour
            let top = max(1, hours / 0.8)
            level = hours / top
            ticks = (1..<Int(top.rounded(.up)).advanced(by: 1)).map { Double($0) / top }.filter { $0 < 0.999 }
            labels = ticks.indices.map { "\($0 + 1)h" }
        }
    }
}
