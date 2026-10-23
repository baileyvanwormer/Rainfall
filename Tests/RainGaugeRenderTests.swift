import SwiftUI
import XCTest
@testable import Rainfall

@MainActor
final class RainGaugeRenderTests: XCTestCase {
    /// RF-406: a half-full gauge shows water in its lower half and none at the top.
    func testHalfFullGaugeDrawsWater() throws {
        let gauge = RainGauge(level: 0.5, ticks: [], tint: Palette.cloud)
            .frame(width: 40, height: 100)
            .background(Color.black)
        let renderer = ImageRenderer(content: gauge)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)

        func pixel(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            let data = CFDataGetBytePtr(image.dataProvider!.data)!
            let offset = y * image.bytesPerRow + x * (image.bitsPerPixel / 8)
            return (data[offset], data[offset + 1], data[offset + 2])
        }

        let low = pixel(20, 85)
        let high = pixel(20, 20)
        XCTAssertGreaterThan(Int(low.g), 80, "expected water near the bottom, got \(low)")
        XCTAssertLessThan(Int(high.g), 60, "expected empty glass near the top, got \(high)")
    }
}
