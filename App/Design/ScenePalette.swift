import SwiftUI

/// The colors of one moment in the scene (RF-403, RF-404).
///
/// Each loop plays like a day: dawn Mist/Cloud, day Rain Blue, dusk Dusk, night Deep Night.
/// Everything is interpolated, so the palette never jumps (RF-408).
struct ScenePalette: Equatable {
    var skyTop: RGB
    var skyBottom: RGB
    var hillFar: RGB
    var hillNear: RGB
    /// Text over the middle of the sky (timer, labels).
    var text: RGB
    /// Text near the bottom, over the hills (credit, controls).
    var groundText: RGB

    var skyMid: RGB { skyTop.mixed(with: skyBottom, 0.5) }

    // MARK: Stops

    private struct Stop {
        let at: Double
        let top: RGB
        let bottom: RGB
    }

    /// Kept muted and low-saturation even at midday so it's never harsh in a dark room.
    private static let stops: [Stop] = [
        Stop(at: 0.00, top: Palette.mist.mixed(with: Palette.rainBlue, 0.12), bottom: Palette.cloud.mixed(with: Palette.mist, 0.3)),
        Stop(at: 0.35, top: Palette.rainBlue.mixed(with: Palette.dusk, 0.38), bottom: Palette.mist.mixed(with: Palette.rainBlue, 0.42)),
        Stop(at: 0.72, top: Palette.dusk, bottom: Palette.dusk.mixed(with: Palette.rainBlue, 0.4)),
        Stop(at: 1.00, top: Palette.deepNight, bottom: Palette.deepNight.mixed(with: Palette.dusk, 0.55)),
    ]

    /// Focus progress 0 (dawn) → 1 (night).
    static func day(_ progress: Double) -> ScenePalette {
        let p = min(max(progress, 0), 1)
        var lower = stops[0], upper = stops[stops.count - 1]
        for (a, b) in zip(stops, stops.dropFirst()) where p >= a.at && p <= b.at {
            lower = a
            upper = b
            break
        }
        let span = max(0.0001, upper.at - lower.at)
        let t = smoothstep((p - lower.at) / span)
        return make(top: lower.top.mixed(with: upper.top, t), bottom: lower.bottom.mixed(with: upper.bottom, t))
    }

    static let night = day(1)
    static let dawn = day(0)

    func mixed(with other: ScenePalette, _ t: Double) -> ScenePalette {
        ScenePalette.make(top: skyTop.mixed(with: other.skyTop, t), bottom: skyBottom.mixed(with: other.skyBottom, t))
    }

    private static func make(top: RGB, bottom: RGB) -> ScenePalette {
        // Hills stay in the blue family: a slate between Deep Night and Dusk.
        let slate = Palette.deepNight.mixed(with: Palette.dusk, 0.6)
        let far = bottom.mixed(with: slate, 0.28)
        let near = bottom.mixed(with: slate, 0.5)
        return ScenePalette(skyTop: top, skyBottom: bottom, hillFar: far, hillNear: near,
                            text: readableText(on: top.mixed(with: bottom, 0.5)),
                            groundText: readableText(on: near))
    }

    /// Light or dark text by background luminance, blended across a narrow band so the switch
    /// itself is smooth. A scrim (below) covers the band so contrast stays at WCAG AA.
    static func readableText(on background: RGB) -> RGB {
        let darkContrast = Palette.deepNight.contrast(with: background)
        let lightContrast = Palette.cloud.contrast(with: background)
        // Ratio of the two contrasts in log space; 0 means equal.
        let balance = log(lightContrast / darkContrast)
        let t = smoothstep((balance + 0.25) / 0.5)
        return Palette.deepNight.mixed(with: Palette.cloud, t)
    }

    /// How much of the opposite tone to lay behind text so it reaches `target` contrast.
    static func scrim(for text: RGB, on background: RGB, target: Double = 4.5) -> (color: RGB, opacity: Double) {
        let lightness = Palette.deepNight.contrast(with: text) / (Palette.deepNight.contrast(with: text) + Palette.cloud.contrast(with: text))
        let tone = Palette.deepNight.mixed(with: Palette.cloud, 1 - lightness)
        var opacity = 0.0
        while opacity < 0.9, text.contrast(with: background.mixed(with: tone, opacity)) < target {
            opacity += 0.02
        }
        return (tone, opacity)
    }
}

func smoothstep(_ x: Double) -> Double {
    let x = min(max(x, 0), 1)
    return x * x * (3 - 2 * x)
}

func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    smoothstep((x - edge0) / (edge1 - edge0))
}
