import SwiftUI

/// Motion tokens, defined once and reused everywhere (RF-408).
enum Motion {
    static let quick = Animation.easeInOut(duration: 0.4)
    static let standard = Animation.easeInOut(duration: 0.6)
    static let screen = Animation.smooth(duration: 0.8)
    static let spring = Animation.spring(response: 0.55, dampingFraction: 0.86)
    static let gaugeFill = Animation.easeInOut(duration: 2.8)

    /// RF-402: controls fade after this long without a touch.
    static let controlsIdle: TimeInterval = 4
}

/// The timer's display typeface (RF-404).
enum Typography {
    static func timer(size: CGFloat) -> Font {
        .system(size: size, weight: .ultraLight, design: .rounded).monospacedDigit()
    }
}

extension View {
    /// Screen changes crossfade instead of sliding (RF-408), which also suits Reduce Motion.
    func screenTransition() -> some View {
        transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.985)),
                               removal: .opacity))
    }
}
