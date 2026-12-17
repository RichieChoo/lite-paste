import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let design = root.appendingPathComponent("Design/Logo")
let icons = root.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset")
let menu = root.appendingPathComponent("App/Assets.xcassets/MenuIcon.imageset")
let publicAssets = root.appendingPathComponent("website/public/assets")
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: colorSpace, components: [
        CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255,
        CGFloat(hex & 255) / 255, alpha
    ])!
}

func rgba(_ size: Int, opaque: Bool = false) -> CGContext {
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    return CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                     space: colorSpace, bitmapInfo: alpha.rawValue)!
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// 01 叠页: match the approved 128-unit color study, with an 8-unit macOS inset.
func tile(_ inset: CGFloat = 0) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 42, y: 8 + inset))
    p.addLine(to: CGPoint(x: 86, y: 8 + inset))
    p.addCurve(to: CGPoint(x: 120 - inset, y: 42), control1: CGPoint(x: 110 - inset, y: 8 + inset), control2: CGPoint(x: 120 - inset, y: 18 + inset))
    p.addLine(to: CGPoint(x: 120 - inset, y: 86))
    p.addCurve(to: CGPoint(x: 86, y: 120 - inset), control1: CGPoint(x: 120 - inset, y: 110 - inset), control2: CGPoint(x: 110 - inset, y: 120 - inset))
    p.addLine(to: CGPoint(x: 42, y: 120 - inset))
    p.addCurve(to: CGPoint(x: 8 + inset, y: 86), control1: CGPoint(x: 18 + inset, y: 120 - inset), control2: CGPoint(x: 8 + inset, y: 110 - inset))
    p.addLine(to: CGPoint(x: 8 + inset, y: 42))
    p.addCurve(to: CGPoint(x: 42, y: 8 + inset), control1: CGPoint(x: 8 + inset, y: 18 + inset), control2: CGPoint(x: 18 + inset, y: 8 + inset))
    p.closeSubpath()
    return p
}

func gradient(_ context: CGContext, _ from: UInt32, _ to: UInt32, in rect: CGRect, dx: CGFloat) {
    let colors = [color(from), color(to)] as CFArray
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1])!
    // SVG objectBoundingBox gradients are measured in the shape's local coordinates.
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.minY)
    context.scaleBy(x: rect.width, y: rect.height)
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: dx, y: 1),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}

func strokes(_ context: CGContext, _ lines: [(CGFloat, CGFloat, CGFloat)], width: CGFloat) {
    context.setLineWidth(width)
    context.setLineCap(.round)
    for (x1, x2, y) in lines {
        context.move(to: CGPoint(x: x1, y: y))
        context.addLine(to: CGPoint(x: x2, y: y))
    }
    context.strokePath()
}

func renderMaster(fullBleed: Bool) -> CGImage {
    let c = rgba(1024, opaque: fullBleed)
    c.translateBy(x: 0, y: 1024)
    c.scaleBy(x: 1, y: -1)
    let unit: CGFloat = fullBleed ? 1024 / 112 : 8
    c.scaleBy(x: unit, y: unit)
    if fullBleed {
        c.translateBy(x: -8, y: -8)
    } else {
        c.addPath(tile())
        c.clip()
    }
    gradient(c, 0xEDF7FF, 0xABCFFF, in: CGRect(x: 8, y: 8, width: 112, height: 112), dx: 0.86)
    c.setFillColor(color(0x2470DD))
    c.addPath(rounded(29, 29, 63, 53, 14))
    c.fillPath()
    let front = rounded(43, 44, 59, 55, 13)
    c.saveGState()
    c.addPath(front)
    c.clip()
    gradient(c, 0xFFFFFF, 0xE6F2FF, in: CGRect(x: 43, y: 44, width: 59, height: 55), dx: 0.7)
    c.restoreGState()
    c.setStrokeColor(color(0x115CCA))
    c.setLineWidth(4)
    c.addPath(front)
    c.strokePath()
    c.setStrokeColor(color(0x176DE5))
    strokes(c, [(61, 84, 65), (61, 75, 78)], width: 6)
    if !fullBleed {
        c.setStrokeColor(color(0x244367, alpha: 0.17))
        c.setLineWidth(1.2)
        c.addPath(tile(0.6))
        c.strokePath()
    }
    return c.makeImage()!
}

func png(_ image: CGImage) -> Data {
    let data = NSMutableData()
    let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(output, image, nil)
    precondition(CGImageDestinationFinalize(output))
    return data as Data
}

let fullBleed = png(renderMaster(fullBleed: true))
try fullBleed.write(to: design.appendingPathComponent("source.png"))
try fullBleed.write(to: design.appendingPathComponent("AppIcon-1024.png"))
let master = renderMaster(fullBleed: false)
try png(master).write(to: design.appendingPathComponent("AppIcon-macOS-1024.png"))

func appPNG(_ size: Int) -> Data {
    if size == master.width { return png(master) }
    let c = rgba(size)
    c.interpolationQuality = .high
    c.draw(master, in: CGRect(x: 0, y: 0, width: size, height: size))
    return png(c.makeImage()!)
}

// Keep the existing AppIcon asset manifest; direct and store builds share it.
var rasters: [Int: Data] = [:]
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let data = rasters[pixels] ?? appPNG(pixels)
        rasters[pixels] = data
        try data.write(to: icons.appendingPathComponent("icon_\(points)_\(scale)x.png"))
    }
}

let webIcon = rasters[256]!
try webIcon.write(to: publicAssets.appendingPathComponent("icon.png"))
try webIcon.write(to: publicAssets.appendingPathComponent("lite-paste-favicon.png"))

// Both native browser-tab sizes use the exact same art as the app.
let faviconSizes = [16, 32]
var ico = Data([0, 0, 1, 0, UInt8(faviconSizes.count), 0])
var offset = 6 + 16 * faviconSizes.count
for size in faviconSizes {
    let data = rasters[size]!
    ico.append(contentsOf: [UInt8(size), UInt8(size), 0, 0, 1, 0, 32, 0])
    for value in [data.count, offset] {
        var little = UInt32(value).littleEndian
        withUnsafeBytes(of: &little) { ico.append(contentsOf: $0) }
    }
    offset += data.count
}
for size in faviconSizes { ico.append(rasters[size]!) }
try ico.write(to: publicAssets.appendingPathComponent("lite-paste-favicon.ico"))

// 18 pt template: open the rear card where it overlaps the front card so
// the gaps stay transparent on both menu-bar appearances.
var bounds = CGRect(x: 0, y: 0, width: 18, height: 18)
let pdf = CGContext(menu.appendingPathComponent("MenuIcon.pdf") as CFURL, mediaBox: &bounds, nil)!
pdf.beginPDFPage(nil)
pdf.translateBy(x: 0, y: 18)
pdf.scaleBy(x: 1, y: -1)
pdf.setStrokeColor(color(0x000000))
pdf.setLineWidth(1.25)
pdf.setLineCap(.round)
pdf.move(to: CGPoint(x: 4.5, y: 11.6))
pdf.addCurve(to: CGPoint(x: 2.25, y: 9.2), control1: CGPoint(x: 3, y: 11.6), control2: CGPoint(x: 2.25, y: 10.7))
pdf.addLine(to: CGPoint(x: 2.25, y: 4.35))
pdf.addCurve(to: CGPoint(x: 4.6, y: 2), control1: CGPoint(x: 2.25, y: 3.05), control2: CGPoint(x: 3.3, y: 2))
pdf.addLine(to: CGPoint(x: 11.35, y: 2))
pdf.strokePath()
pdf.addPath(rounded(6.25, 5.5, 9.5, 10.5, 2.2))
pdf.strokePath()
strokes(pdf, [(8.9, 13.1, 9.55), (8.9, 11.6, 12.1)], width: 1.15)
pdf.endPDFPage()
pdf.closePDF()

print("Generated 01 Stacked Pages: AppIcon, MenuIcon and website icons.")
