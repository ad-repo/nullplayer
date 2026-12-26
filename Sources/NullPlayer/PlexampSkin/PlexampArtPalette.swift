import CoreGraphics
import Foundation
import simd

/// The cover's palette, as the inputs `art0`…`art3`, `artAccent` and `artAspect` read it.
enum PlexampArtPalette {
    static func compute(_ image: CGImage?) -> (colors: [UInt32], accent: UInt32, aspect: Double) {
        guard let image else { return ([0xFF20_2020, 0xFF40_4040, 0xFF60_6060, 0xFF80_8080], 0xFF80_8080, 1) }
        let n = 24
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &bytes, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return ([0xFF80_8080], 0xFF80_8080, 1)
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var buckets: [Int: (count: Int, sum: SIMD3<Double>)] = [:]
        for i in 0..<(n * n) {
            let r = Int(bytes[i * 4]), g = Int(bytes[i * 4 + 1]), b = Int(bytes[i * 4 + 2])
            let key = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)
            var e = buckets[key] ?? (0, .zero)
            e.count += 1
            e.sum += SIMD3(Double(r), Double(g), Double(b)) / 255
            buckets[key] = e
        }
        // Ties by the bucket's own key: a dictionary's order changes from one run to the next, and with it
        // the palette a skin read (five skins drew differently on the same code, P34).
        let ranked = buckets.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .map { $0.value.sum / Double($0.value.count) }
        var picked: [SIMD3<Double>] = []
        // The cover's own colours, not its black or white ground (Plexamp's palette for The Cult's Love skips
        // its near-black: ProbeD, `reference/harness.md`).
        let coloured = ranked.filter { c in let v = max(c.x, c.y, c.z), s = v > 0 ? (v - min(c.x, c.y, c.z)) / v : 0
            return v >= 0.12 && !(s < 0.08 && v > 0.88) }
        for c in (coloured.isEmpty ? ranked : coloured) where picked.allSatisfy({ simd_distance($0, c) > 0.18 }) {
            picked.append(c)
            if picked.count == 4 { break }
        }
        while picked.count < 4 { picked.append(picked.last ?? SIMD3(repeating: 0.5)) }
        let colors = picked.map { PlexampColor.pack(SIMD4($0.x, $0.y, $0.z, 1)) }
        let vivid = ranked.prefix(16).max { a, b in
            let ha = PlexampColor.toHSV(SIMD4(a.x, a.y, a.z, 1)), hb = PlexampColor.toHSV(SIMD4(b.x, b.y, b.z, 1))
            return ha.y * ha.z < hb.y * hb.z
        } ?? picked[0]
        var hsv = PlexampColor.toHSV(SIMD4(vivid.x, vivid.y, vivid.z, 1))
        hsv.z = max(hsv.z, 0.55)
        let accent = PlexampColor.hsv(hsv.x, hsv.y, hsv.z)
        return (colors, PlexampColor.pack(SIMD4(accent.x, accent.y, accent.z, 1)), Double(image.width) / Double(max(image.height, 1)))
    }
}
