import SwiftUI

/// The one strong call to action on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    var fill: RGB = Palette.deepNight
    var text: RGB = Palette.cloud

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(text.color)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(fill.color, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: RGB = Palette.deepNight

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.medium))
            .foregroundStyle(tint.color)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().strokeBorder(tint.color.opacity(0.35), lineWidth: 1))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// Round translucent control used on the session screen.
struct GlassCircleButtonStyle: ButtonStyle {
    var tint: RGB
    var size: CGFloat = 60

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.32, weight: .light))
            .foregroundStyle(tint.color)
            .frame(width: size, height: size)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(tint.color.opacity(0.25), lineWidth: 0.8))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}
