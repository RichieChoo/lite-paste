import Foundation

public struct IconRGB: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red; self.green = green; self.blue = blue
    }
    public var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

public struct ClipboardIconPalette: Equatable, Sendable {
    public let header: IconRGB
    public let dominance: Double
    public init(header: IconRGB, dominance: Double = 1) { self.header = header; self.dominance = dominance }
    public static let neutral = Self(header: IconRGB(0.16, 0.18, 0.22))
    public var usesWhiteText: Bool { (1.05 / (header.luminance + 0.05)) >= 4.5 }
    public var body: IconRGB { IconRGB(0.90 + header.red * 0.10, 0.90 + header.green * 0.10, 0.90 + header.blue * 0.10) }
    /// Bounded premultiplied RGBA, square raster when spatial weighting is needed.
    /// Prefer a chromatic emblem over a neutral/dark backing plate. The final
    /// RGB is averaged from real nearby shades, never a preset brand color.
    public static func sample(_ rgba: [UInt8]) -> Self {
        guard !rgba.isEmpty, rgba.count % 4 == 0, rgba.count <= 16_384 else { return .neutral }
        let count = rgba.count / 4
        let side = Int(Double(count).squareRoot())
        let spatial = side >= 4 && side * side == count
        var candidates: [EmblemPixel] = []
        var opaqueCount = 0, opaqueWeight = 0.0
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let alpha = Double(rgba[index + 3]) / 255
            guard alpha >= 0.78 else { continue }
            let red = min(1, Double(rgba[index]) / 255 / alpha)
            let green = min(1, Double(rgba[index + 1]) / 255 / alpha)
            let blue = min(1, Double(rgba[index + 2]) / 255 / alpha)
            let maximum = max(red, green, blue), minimum = min(red, green, blue)
            let chroma = maximum - minimum
            opaqueCount += 1; opaqueWeight += alpha
            guard chroma >= 0.16, maximum >= 0.30, chroma / maximum >= 0.28 else { continue }
            var hue: Double
            if maximum == red { hue = (green - blue) / chroma }
            else if maximum == green { hue = (blue - red) / chroma + 2 }
            else { hue = (red - green) / chroma + 4 }
            hue /= 6
            if hue < 0 { hue += 1 }
            var centerWeight = 1.0
            if spatial {
                let pixel = index / 4
                let x = (Double(pixel % side) + 0.5) * 2 / Double(side) - 1
                let y = (Double(pixel / side) + 0.5) * 2 / Double(side) - 1
                // Keep an edge baseline so off-center symbols remain eligible.
                centerWeight = 0.12 + exp(-(x * x + y * y) / 0.25)
            }
            candidates.append(EmblemPixel(rgb: IconRGB(red, green, blue), hue: hue,
                weight: alpha * centerWeight * pow(chroma, 0.7), alpha: alpha))
        }
        // Do not let a stray colored pixel recolor a monochrome icon.
        guard Double(candidates.count) >= max(3, Double(opaqueCount) * 0.015) else {
            return dominantShade(rgba)
        }
        var bestHue = 0.0, bestScore = -1.0
        for step in 0..<72 {
            let hue = Double(step) / 72
            let score = candidates.reduce(0) { total, pixel in
                total + pixel.weight * max(0, 1 - hueDistance(pixel.hue, hue) / 0.085)
            }
            if score > bestScore { bestHue = hue; bestScore = score }
        }
        var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0, area = 0.0
        for pixel in candidates where hueDistance(pixel.hue, bestHue) < 0.065 {
            red += pixel.rgb.red * pixel.weight
            green += pixel.rgb.green * pixel.weight
            blue += pixel.rgb.blue * pixel.weight
            weight += pixel.weight; area += pixel.alpha
        }
        guard weight > 0 else { return dominantShade(rgba) }
        return Self(header: IconRGB(red / weight, green / weight, blue / weight),
                    dominance: area / opaqueWeight)
    }
    private struct EmblemPixel {
        let rgb: IconRGB
        let hue: Double
        let weight: Double
        let alpha: Double
    }
    private static func hueDistance(_ a: Double, _ b: Double) -> Double {
        min(abs(a - b), 1 - abs(a - b))
    }
    /// Monochrome fallback retains actual black/grey/white rather than inventing a hue.
    private static func dominantShade(_ rgba: [UInt8]) -> Self {
        var weights = [Double](repeating: 0, count: 4096)
        var reds = weights, greens = weights, blues = weights
        var whiteWeight = 0.0, whiteRed = 0.0, whiteGreen = 0.0, whiteBlue = 0.0
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let alpha = Double(rgba[index + 3]) / 255
            guard alpha >= 0.78 else { continue }
            let red = min(1, Double(rgba[index]) / 255 / alpha)
            let green = min(1, Double(rgba[index + 1]) / 255 / alpha)
            let blue = min(1, Double(rgba[index + 2]) / 255 / alpha)
            if min(red, green, blue) >= 0.96 {
                whiteWeight += alpha
                whiteRed += red * alpha; whiteGreen += green * alpha; whiteBlue += blue * alpha
                continue
            }
            let bin = (min(15, Int(red * 16)) << 8) | (min(15, Int(green * 16)) << 4) | min(15, Int(blue * 16))
            weights[bin] += alpha
            reds[bin] += red * alpha; greens[bin] += green * alpha; blues[bin] += blue * alpha
        }
        guard let bin = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[bin] > 0 else {
            guard whiteWeight > 0 else { return .neutral }
            return Self(header: IconRGB(whiteRed / whiteWeight, whiteGreen / whiteWeight, whiteBlue / whiteWeight))
        }
        return Self(header: IconRGB(reds[bin] / weights[bin], greens[bin] / weights[bin], blues[bin] / weights[bin]),
                    dominance: weights[bin] / weights.reduce(0, +))
    }
}
