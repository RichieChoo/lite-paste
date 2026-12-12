import XCTest
@testable import R1Core

final class ClipboardIconPaletteTests: XCTestCase {
    private func icon(_ pixel: (Int, Int) -> [UInt8]) -> [UInt8] {
        (0..<32).flatMap { y in (0..<32).flatMap { x in pixel(x, y) } }
    }
    func testColoredForegroundWinsOverGrayBackingPlate() {
        let pixels = icon { x, y in
            (12...19).contains(x) && (8...23).contains(y) ? [165, 190, 50, 255] : [202, 201, 197, 255]
        }
        let color = ClipboardIconPalette.sample(pixels).header
        XCTAssertGreaterThan(color.green - color.blue, 0.4)
        XCTAssertGreaterThan(color.red - color.blue, 0.3)
    }
    func testCentralBlueEmblemWinsOverMulticoloredOuterSegments() {
        let pixels = icon { x, y in
            let dx = Double(x) - 15.5, dy = Double(y) - 15.5
            let radius = dx * dx + dy * dy
            if radius < 25 { return [15, 120, 238, 255] }
            if radius > 196 { return [255, 255, 255, 255] }
            let angle = atan2(dy, dx)
            if angle < -Double.pi / 3 { return [238, 40, 30, 255] }
            if angle < Double.pi / 3 { return [254, 185, 1, 255] }
            return [20, 170, 70, 255]
        }
        let color = ClipboardIconPalette.sample(pixels).header
        XCTAssertGreaterThan(color.blue, 0.85)
        XCTAssertLessThan(color.red, 0.15)
    }
    func testBrightGlyphWinsOverDarkChromaticBackground() {
        let pixels = icon { x, y in
            (11...20).contains(x) && (7...24).contains(y) ? [230, 100, 120, 255] : [34, 38, 58, 255]
        }
        let color = ClipboardIconPalette.sample(pixels).header
        XCTAssertGreaterThan(color.red, 0.8)
        XCTAssertGreaterThan(color.red - color.blue, 0.3)
    }
    func testOneStrayColoredPixelDoesNotRecolorMonochromeIcon() {
        let pixels = icon { x, y in x == 15 && y == 15 ? [255, 0, 0, 255] : [100, 100, 100, 255] }
        let color = ClipboardIconPalette.sample(pixels).header
        XCTAssertEqual(color.red, 100.0/255, accuracy: 1e-10)
        XCTAssertEqual(color.green, 100.0/255, accuracy: 1e-10)
        XCTAssertEqual(color.blue, 100.0/255, accuracy: 1e-10)
    }
    func testNearbyBlueShadesKeepActualRGBInsteadOfReturningPresetBlue() {
        let pixels = icon { x, _ in x < 16 ? [40, 130, 210, 255] : [50, 140, 220, 255] }
        let color = ClipboardIconPalette.sample(pixels).header
        XCTAssertEqual(color.red, 45.0/255, accuracy: 2.0/255)
        XCTAssertEqual(color.green, 135.0/255, accuracy: 2.0/255)
        XCTAssertEqual(color.blue, 215.0/255, accuracy: 2.0/255)
    }
    func testIconColorWinsOverTransparentPixelsAndWhiteMargins() {
        let colored: [UInt8] = [240, 96, 24, 255]
        let white: [UInt8] = [255, 255, 255, 255]
        let transparent: [UInt8] = [0, 0, 255, 0]
        let pixels = Array(repeating: white, count: 60).flatMap { $0 }
            + Array(repeating: colored, count: 25).flatMap { $0 }
            + Array(repeating: transparent, count: 15).flatMap { $0 }
        let palette = ClipboardIconPalette.sample(pixels)
        XCTAssertGreaterThan(palette.header.red, 0.8)
        XCTAssertGreaterThan(palette.header.green, 0.25)
        XCTAssertLessThan(palette.header.blue, 0.2)
        XCTAssertGreaterThan(palette.body.red, 0.9)
    }
    func testDominantBlueClusterBeatsSmallOrangeAccent() {
        let blue: [UInt8] = [40, 100, 230, 255]
        let orange: [UInt8] = [240, 90, 20, 255]
        let pixels = Array(repeating: blue, count: 70).flatMap { $0 }
            + Array(repeating: orange, count: 30).flatMap { $0 }
        let palette = ClipboardIconPalette.sample(pixels)
        XCTAssertGreaterThan(palette.header.blue, 0.8)
        XCTAssertLessThan(palette.header.red, 0.3)
        XCTAssertTrue(palette.usesWhiteText)
    }
    func testBlackAndWhiteIconsKeepTheirRealBaseColor() {
        XCTAssertEqual(ClipboardIconPalette.sample([0, 0, 0, 255]).header, IconRGB(0, 0, 0))
        XCTAssertEqual(ClipboardIconPalette.sample([255, 255, 255, 255]).header, IconRGB(1, 1, 1))
    }
    func testInvalidSamplesUseNeutralFallback() {
        XCTAssertEqual(ClipboardIconPalette.sample([]), .neutral)
        XCTAssertEqual(ClipboardIconPalette.sample([10, 20, 30]), .neutral)
    }
    func testBrightYellowUsesDarkTextForContrast() {
        let palette = ClipboardIconPalette.sample([245, 195, 40, 255])
        XCTAssertFalse(palette.usesWhiteText)
    }
    func testMulticolorIconDoesNotPretendToHaveOneDominantBrandColor() {
        let red: [UInt8] = [250, 50, 50, 255]
        let green: [UInt8] = [50, 250, 50, 255]
        let blue: [UInt8] = [50, 50, 250, 255]
        let pixels = Array(repeating: red + green + blue, count: 20).flatMap { $0 }
        XCTAssertLessThan(ClipboardIconPalette.sample(pixels).dominance, 0.42)
    }
}
