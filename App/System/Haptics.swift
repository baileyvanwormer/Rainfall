import UIKit

/// RF-404 / RF-408: soft and sparing — start, block change, end.
@MainActor
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)

    static func gentle() {
        soft.impactOccurred(intensity: 0.55)
    }

    static func selection() {
        soft.impactOccurred(intensity: 0.3)
    }
}
