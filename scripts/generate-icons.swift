import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let assets = root.appendingPathComponent("App/Assets.xcassets")
let icons = assets.appendingPathComponent("AppIcon.appiconset")
let menu = assets.appendingPathComponent("MenuIcon.imageset")
let fm = FileManager.default
try fm.createDirectory(at: icons, withIntermediateDirectories: true)
try fm.createDirectory(at: menu, withIntermediateDirectories: true)
// Local, reproducible packaging of the user-approved raster master.
let design = root.appendingPathComponent("Design/Logo")
let source = CGImageSourceCreateWithURL(design.appendingPathComponent("source.png") as CFURL, nil)!
let artwork = CGImageSourceCreateImageAtIndex(source, 0, nil)!
precondition(artwork.width == artwork.height)
for mac in [false, true] {
    let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (mac ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue)!
    context.interpolationQuality = .high
    let frame = mac ? CGRect(x: 64, y: 64, width: 896, height: 896) : CGRect(x: 0, y: 0, width: 1024, height: 1024)
    if mac {
        context.addPath(CGPath(roundedRect: frame, cornerWidth: 203.9808, cornerHeight: 203.9808, transform: nil))
        context.clip()
    }
    context.draw(artwork, in: frame)
    let file = design.appendingPathComponent(mac ? "AppIcon-macOS-1024.png" : "AppIcon-1024.png")
    let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
}
func round(_ rect: NSRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}
func appArtwork() {
    let master = root.appendingPathComponent("Design/Logo/AppIcon-macOS-1024.png")
    guard let image = NSImage(contentsOf: master) else {
        fatalError("Missing reviewed master; run scripts/generate-brand-icons.swift first")
    }
    image.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
}
func renderPNG(size: Int, to url: URL) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    appArtwork()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
var entries: [[String: String]] = []
for point in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let filename = "icon_\(point)_\(scale)x.png"
        try renderPNG(size: point * scale, to: icons.appendingPathComponent(filename))
        entries.append(["idiom": "mac", "size": "\(point)x\(point)", "scale": "\(scale)x", "filename": filename])
    }
}
try JSONSerialization.data(withJSONObject: ["images": entries, "info": ["version": 1, "author": "xcode"]], options: [.prettyPrinted, .sortedKeys]).write(to: icons.appendingPathComponent("Contents.json"))
try JSONSerialization.data(withJSONObject: ["info": ["version": 1, "author": "xcode"]], options: .prettyPrinted).write(to: assets.appendingPathComponent("Contents.json"))

var bounds = CGRect(x: 0, y: 0, width: 18, height: 18)
let pdf = CGContext(menu.appendingPathComponent("MenuIcon.pdf") as CFURL, mediaBox: &bounds, nil)!
pdf.beginPDFPage(nil)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: false)
// Optical 18pt companion to the reviewed stacked cards and embedded spark.
// Use open rear edges instead of white cutouts: template alpha must work in
// both light and dark menu bars. No paperclip or clipboard clamp.
NSColor.black.setStroke(); NSColor.black.setFill()
let rear = NSBezierPath()
rear.move(to: NSPoint(x: 1.5, y: 5)); rear.line(to: NSPoint(x: 1.5, y: 13.5))
rear.curve(to: NSPoint(x: 3.5, y: 15.5), controlPoint1: NSPoint(x: 1.5, y: 14.7), controlPoint2: NSPoint(x: 2.3, y: 15.5))
rear.line(to: NSPoint(x: 12, y: 15.5)); rear.lineWidth = 1.2; rear.lineCapStyle = .round; rear.stroke()
let front = round(NSRect(x: 4, y: 2, width: 12.5, height: 11), 2.2)
front.lineWidth = 1.25; front.stroke()
let spark = NSBezierPath()
spark.move(to: NSPoint(x: 8.2, y: 11.3))
spark.curve(to: NSPoint(x: 10.6, y: 8.8), controlPoint1: NSPoint(x: 8.6, y: 9.6), controlPoint2: NSPoint(x: 9, y: 9.2))
spark.curve(to: NSPoint(x: 8.2, y: 6.3), controlPoint1: NSPoint(x: 9, y: 8.4), controlPoint2: NSPoint(x: 8.6, y: 8))
spark.curve(to: NSPoint(x: 5.8, y: 8.8), controlPoint1: NSPoint(x: 7.8, y: 8), controlPoint2: NSPoint(x: 7.4, y: 8.4))
spark.curve(to: NSPoint(x: 8.2, y: 11.3), controlPoint1: NSPoint(x: 7.4, y: 9.2), controlPoint2: NSPoint(x: 7.8, y: 9.6))
spark.close(); spark.fill()
let content = NSBezierPath(); content.move(to: NSPoint(x: 11.8, y: 6.4)); content.line(to: NSPoint(x: 13.8, y: 6.4))
content.lineWidth = 1.15; content.lineCapStyle = .round; content.stroke()
NSGraphicsContext.restoreGraphicsState(); pdf.endPDFPage(); pdf.closePDF()
let menuInfo: [String: Any] = ["images": [["idiom": "universal", "filename": "MenuIcon.pdf"]],
    "info": ["author": "xcode", "version": 1],
    "properties": ["preserves-vector-representation": true, "template-rendering-intent": "template"]]
try JSONSerialization.data(withJSONObject: menuInfo, options: [.prettyPrinted, .sortedKeys]).write(to: menu.appendingPathComponent("Contents.json"))
print("Packaged reviewed light-blue cards AppIcon and matching template MenuIcon.")

// Public website assets share the same shaped artwork. ICO wraps a native 32px PNG.
let publicAssets = root.appendingPathComponent("website/public/assets")
try renderPNG(size: 256, to: publicAssets.appendingPathComponent("icon.png"))
try Data(contentsOf: publicAssets.appendingPathComponent("icon.png"))
    .write(to: publicAssets.appendingPathComponent("r1-favicon.png"), options: .atomic)
let temporary = fm.temporaryDirectory.appendingPathComponent("r1-icon-\(UUID().uuidString).png")
defer { try? fm.removeItem(at: temporary) }
try renderPNG(size: 32, to: temporary)
let png = try Data(contentsOf: temporary)
var ico = Data([0, 0, 1, 0, 1, 0, 32, 32, 0, 0, 1, 0, 32, 0])
for value in [UInt32(png.count), UInt32(22)] {
    var little = value.littleEndian
    withUnsafeBytes(of: &little) { ico.append(contentsOf: $0) }
}
ico.append(png)
try ico.write(to: publicAssets.appendingPathComponent("r1-favicon.ico"))
