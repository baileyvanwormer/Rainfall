import SwiftUI

/// An sRGB color that can be mixed smoothly and checked for contrast.
/// Palette changes interpolate in linear light so they never band or jump (RF-408).
struct RGB: Hashable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    var color: Color { Color(red: r, green: g, blue: b) }

    func mixed(with other: RGB, _ t: Double) -> RGB {
        let t = min(max(t, 0), 1)
        func mix(_ a: Double, _ b: Double) -> Double {
            Self.encode(Self.decode(a) + (Self.decode(b) - Self.decode(a)) * t)
        }
        return RGB(r: mix(r, other.r), g: mix(g, other.g), b: mix(b, other.b))
    }

    /// WCAG relative luminance.
    var luminance: Double {
        0.2126 * Self.decode(r) + 0.7152 * Self.decode(g) + 0.0722 * Self.decode(b)
    }

    func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private static func decode(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func encode(_ c: Double) -> Double {
        let c = min(max(c, 0), 1)
        return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
    }
}

/// The Rainfall palette (RF-404), defined once and used everywhere.
enum Palette {
    static let deepNight = RGB(hex: 0x0D2A3A)
    static let dusk = RGB(hex: 0x134D66)
    static let rainBlue = RGB(hex: 0x1F8AA6)
    static let mist = RGB(hex: 0xA9D8D6)
    static let cloud = RGB(hex: 0xF2EFE9)

    /// The sun's glow: the palette's only warm accent (RF-403).
    static let sunGold = RGB(hex: 0xE8C27E)
    static let moonSilver = RGB(hex: 0xDDE5EA)
}
