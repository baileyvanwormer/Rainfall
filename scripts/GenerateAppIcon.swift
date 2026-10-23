// Renders the placeholder app icon (RF-1001 will replace it): a dusk sky, the sun-to-moon arc,
// and rain. Usage: swift scripts/GenerateAppIcon.swift App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import AppKit
import CoreGraphics

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let s = CGFloat(size)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Sky: Deep Night at the top to Dusk / Rain Blue at the horizon. CG's origin is bottom-left.
let sky = CGGradient(colorsSpace: space, colors: [rgb(0x1F8AA6), rgb(0x134D66), rgb(0x0D2A3A)] as CFArray,
                     locations: [0, 0.45, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: s), options: [])

// The arc the sun travels.
ctx.setStrokeColor(rgb(0xF2EFE9, 0.18))
ctx.setLineWidth(6)
ctx.setLineDash(phase: 0, lengths: [2, 26])
ctx.setLineCap(.round)
ctx.addArc(center: CGPoint(x: s / 2, y: s * 0.26), radius: s * 0.36, startAngle: .pi * 0.06, endAngle: .pi * 0.94, clockwise: false)
ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])

// Moon with a warm-to-silver glow, high on the arc.
let moon = CGPoint(x: s * 0.66, y: s * 0.58)
let glow = CGGradient(colorsSpace: space, colors: [rgb(0xE8C27E, 0.45), rgb(0xDDE5EA, 0.12), rgb(0xDDE5EA, 0)] as CFArray,
                      locations: [0, 0.45, 1])!
ctx.drawRadialGradient(glow, startCenter: moon, startRadius: s * 0.05, endCenter: moon, endRadius: s * 0.32, options: [])
ctx.setFillColor(rgb(0xEFE7D6))
ctx.fillEllipse(in: CGRect(x: moon.x - s * 0.105, y: moon.y - s * 0.105, width: s * 0.21, height: s * 0.21))
ctx.setFillColor(rgb(0x134D66, 0.12))
for (dx, dy, r) in [(-0.03, 0.03, 0.03), (0.035, -0.015, 0.024), (-0.01, -0.045, 0.018)] as [(CGFloat, CGFloat, CGFloat)] {
    ctx.fillEllipse(in: CGRect(x: moon.x + dx * s - r * s, y: moon.y + dy * s - r * s, width: r * s * 2, height: r * s * 2))
}

// Hills.
func hill(_ base: CGFloat, _ amp: CGFloat, _ phase: CGFloat, _ color: CGColor) {
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 0, y: 0))
    for i in 0...64 {
        let x = CGFloat(i) / 64
        ctx.addLine(to: CGPoint(x: x * s, y: s * (base + amp * sin(x * .pi * 2.2 + phase))))
    }
    ctx.addLine(to: CGPoint(x: s, y: 0))
    ctx.closePath()
    ctx.setFillColor(color)
    ctx.fillPath()
}
hill(0.24, 0.03, 0.8, rgb(0x134D66))
hill(0.15, 0.025, 2.4, rgb(0x0D2A3A))

// Rain.
ctx.setLineCap(.round)
var seed: UInt64 = 7
func rand() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
}
for _ in 0..<70 {
    let x = rand() * s, y = rand() * s * 0.85 + s * 0.12, len = 30 + rand() * 50
    ctx.setStrokeColor(rgb(0xF2EFE9, 0.12 + rand() * 0.22))
    ctx.setLineWidth(3 + rand() * 3)
    ctx.move(to: CGPoint(x: x, y: y))
    ctx.addLine(to: CGPoint(x: x - len * 0.09, y: y - len))
    ctx.strokePath()
}

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let png = rep.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("wrote \(CommandLine.arguments[1])")
