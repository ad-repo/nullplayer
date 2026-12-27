import CoreGraphics
import Foundation

/// The default missing-art picture: the data side of a CD, shaded pixel by pixel. It is part
/// transparent, and clear around the disc and through its hole, so it sits on a light or a dark skin.
enum MissingArtDisc {
    static let image: CGImage? = render(side: 400)

    /// Radii as fractions of the disc's own.
    private static let hole = 0.125, plasticEnd = 0.31, dataStart = 0.38, dataEnd = 0.975
    /// How strongly the whole disc shows over the skin.
    private static let opacity = 0.62

    static func render(side: Int) -> CGImage? {
        let center = Double(side) / 2, radius = Double(side) * 0.45
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let dx = Double(x) + 0.5 - center, dy = center - Double(y) - 0.5
                let distance = (dx * dx + dy * dy).squareRoot()
                // One pixel of antialiasing at the rim and at the hole.
                let coverage = min(1, max(0, radius - distance + 0.5)) * min(1, max(0, distance - radius * hole + 0.5))
                guard coverage > 0 else { continue }
                let shade = shade(r: distance / radius, angle: atan2(dy, dx))
                let alpha = shade.alpha * coverage * opacity
                let offset = (y * side + x) * 4
                pixels[offset] = byte(shade.red * alpha)
                pixels[offset + 1] = byte(shade.green * alpha)
                pixels[offset + 2] = byte(shade.blue * alpha)
                pixels[offset + 3] = byte(alpha)
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func byte(_ value: Double) -> UInt8 { UInt8(min(1, max(0, value)) * 255 + 0.5) }

    private static func shade(r: Double, angle: Double) -> (red: Double, green: Double, blue: Double, alpha: Double) {
        // Two lights, each reflected as a streak right across the disc.
        let main = angle - 2.2, second = angle - 0.75
        let glare = 0.22 * pow(abs(cos(main)), 14) + 0.09 * pow(abs(cos(second)), 22)
        let edge = 0.5 - 0.5 * cos(2 * (angle - 2.2))   // darkest a quarter turn from the main light

        if r < plasticEnd {
            // Clear plastic, with the moulded stacking ring.
            let ring = exp(-pow((r - 0.255) / 0.008, 2))
            let rim = exp(-pow((r - hole) / 0.012, 2))
            let grey = 0.70 + glare + 0.15 * ring
            return (grey, grey, grey * 1.01, min(1, 0.30 + 0.35 * ring + 0.45 * rim + glare * 0.5))
        }
        if r < dataStart {
            // The mirror band inside the data area.
            let grey = 0.60 + glare - 0.10 * edge
            return (grey, grey, grey * 1.02, 0.92)
        }
        if r > dataEnd {
            let grey = 0.58 + glare * 0.6
            return (grey, grey, grey, 0.75)
        }
        // The data area: silver, with the tracks splitting each streak's flanks into a spectrum.
        let grey = 0.64 + glare - 0.13 * edge
        var tint = (red: 0.0, green: 0.0, blue: 0.0)
        for (offset, strength) in [(main, 0.09), (second, 0.05)] {
            let turn = atan(tan(offset))                       // the angle from the streak, either end
            let fan = exp(-pow((abs(turn) - 0.42) / 0.26, 2)) * strength
            let phase = 2 * Double.pi * (abs(turn) * 1.15 + r * 0.55)
            tint.red += fan * cos(phase)
            tint.green += fan * cos(phase - 2 * Double.pi / 3)
            tint.blue += fan * cos(phase + 2 * Double.pi / 3)
        }
        return (grey + tint.red, grey + tint.green, grey + tint.blue, 1)
    }
}
