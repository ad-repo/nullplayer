import AppKit

/// The metal finish NullPlayer's own windows wear beside a skin whose face is metal: one of the
/// Original-Metal materials, picked from the pixels the skin drew. Copper is left out: only white
/// reads on it, so a selected or playing row could not be told from the others.
///
/// Family-neutral like `SkinnedSurfaceStyle`: a family draws its skin's face, calls `match` with what it
/// knows of it (`Evidence`), then `SkinnedSurfaceStyle.wearing`. Classic and Original never do.
enum MetalFinish: CaseIterable {
    case brushedSteel, aluminum, gunmetal, anodizedBlack, brass, bronze

    var material: MetalMaterial {
        switch self {
        case .brushedSteel: return .brushedSteel
        case .aluminum: return .aluminum
        case .gunmetal: return .gunmetal
        case .anodizedBlack: return .anodizedBlack
        case .brass: return .brass
        case .bronze: return .bronze
        }
    }

    /// What a family knows of a face besides its pixels.
    enum Evidence {
        /// The skin is a stereo component (AIMP: its deck shows no playlist), so a warm shade is
        /// champagne metal and less of it is enough.
        case component
        /// Nothing: warm shades are as often skin, wood or paper, and near-white ones plastic, so only
        /// neutral metal counts, more of it, and never so bright.
        case none
    }

    /// `Evidence.none`'s share of neutral metal, and the brightest its median may be (of 255). Set on
    /// the drawn faces of 856 Audion, 524 Sonique, 225 `.wmz` and 937 `.wal` skins (2026-12-23), where
    /// about one in seven is metal.
    static let neutralShare = 0.25
    static let brightestMetal = 208.0

    /// The share of a face that must be shaded metal. Set on the 163 of 797 installed AIMP skins whose
    /// deck shows no playlist (2026-12-23): light metal at 0.20 takes the silver and champagne
    /// decks; a dark face is shaded in more skins that are not metal, so black needs 0.40.
    static let lightShare = 0.20
    static let darkShare = 0.40

    /// The most pixels a face is drawn at to be sampled: the renderer's own canvas budget. A larger one is
    /// not drawn, so its skin publishes the flat style rather than allocating the bitmap.
    static let maximumSamplePixels: CGFloat = 16_777_216

    /// Whether a face of `size` points may be drawn to sample (`maximumSamplePixels`).
    static func fitsSample(_ size: CGSize) -> Bool {
        size.width >= 1 && size.height >= 1 && size.width * size.height <= maximumSamplePixels
    }

    /// The finish nearest the metal in `face`, or nil when too little of it is metal.
    static func match(face: CGImage, evidence: Evidence = .none) -> MetalFinish? {
        guard let pixels = Pixels(face), let metal = metalPixels(in: pixels, evidence: evidence) else { return nil }
        let tone = (0..<3).map { Double(pixels.median(of: metal, channel: $0)) / 255 }
        if evidence == .none, tone.reduce(0, +) / 3 * 255 > brightestMetal { return nil }
        return allCases.min { $0.distance(to: tone) < $1.distance(to: tone) }
    }

    /// A face drawn at no more than 192 pixels a side, as RGBA bytes.
    private struct Pixels {
        let bytes: [UInt8]
        let width: Int
        let height: Int

        init?(_ face: CGImage) {
            let scale = min(1, 192 / CGFloat(max(face.width, face.height, 1)))
            let width = max(1, Int(CGFloat(face.width) * scale)), height = max(1, Int(CGFloat(face.height) * scale))
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
                guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .high
                context.draw(face, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { return nil }
            self.bytes = bytes
            self.width = width
            self.height = height
        }

        func at(_ i: Int, _ channel: Int) -> Int { Int(bytes[i + channel]) }

        /// The lightness of the pixel at byte offset `i`: the mean of its channels.
        func lightness(_ i: Int) -> Double { Double(at(i, 0) + at(i, 1) + at(i, 2)) / 3 }

        /// The median of `channel` over the pixels at `indices`: a histogram, one pass.
        func median(of indices: [Int], channel: Int) -> UInt8 {
            var counts = [Int](repeating: 0, count: 256)
            for i in indices { counts[at(i, channel)] += 1 }
            var seen = 0
            for value in 0..<256 {
                seen += counts[value]
                if seen > indices.count / 2 { return UInt8(value) }
            }
            return 0
        }
    }

    /// The byte offsets of the pixels that read as metal, or nil when the face is not metal.
    ///
    /// Metal is grey or warm and *shaded*: neighbouring pixels differ a little (sheen, grain), where a
    /// flat interface's are equal and lettering's edges differ a lot.
    private static func metalPixels(in pixels: Pixels, evidence: Evidence) -> [Int]? {
        var opaque = 0
        var light: [Int] = [], dark: [Int] = [], neutral = 0
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let i = (y * pixels.width + x) * 4
                guard pixels.at(i, 3) > 250 else { continue }
                opaque += 1
                let own = pixels.lightness(i)
                let step = max(x + 1 < pixels.width ? abs(pixels.lightness(i + 4) - own) : 0,
                               y + 1 < pixels.height ? abs(pixels.lightness(i + pixels.width * 4) - own) : 0)
                guard step > 0.6, step < 16 else { continue }
                let r = pixels.at(i, 0), g = pixels.at(i, 1), b = pixels.at(i, 2)
                let high = max(r, g, b), low = min(r, g, b)
                let saturation = Double(high - low) / Double(max(high, 1))
                if own > 70, own < 238 {
                    if saturation < 0.18 {
                        neutral += 1
                        light.append(i)
                    } else if saturation < 0.6, own < 225, r >= g, g > b {
                        light.append(i)
                    }
                } else if own > 20, own <= 70, saturation < 0.25 {
                    dark.append(i)
                }
            }
        }
        let isLight: Bool
        switch evidence {
        case .component: isLight = Double(light.count) >= lightShare * Double(opaque)
        case .none: isLight = Double(neutral) >= neutralShare * Double(opaque)
        }
        if isLight, !light.isEmpty { return light }
        if Double(dark.count) >= darkShare * Double(max(opaque, 1)), !dark.isEmpty { return dark }
        return nil
    }

    private func distance(to tone: [Double]) -> Double {
        guard let base = material.backgroundBase.usingColorSpace(.deviceRGB) else { return .infinity }
        return zip([base.redComponent, base.greenComponent, base.blueComponent], tone)
            .reduce(0) { $0 + pow(Double($1.0) - $1.1, 2) }
    }

    /// The sheen of each finish, built once: its stops run top to bottom.
    private static let sheens: [MetalFinish: CGGradient] = Dictionary(uniqueKeysWithValues: allCases.compactMap { finish in
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                   colors: finish.material.backgroundStops.map(\.color.cgColor) as CFArray,
                   locations: finish.material.backgroundStops.map(\.location)).map { (finish, $0) }
    })

    /// Paints the finish over `rect` in a flipped (top-left) context, its sheen running down `rect`
    /// as the Original-Metal windows' does (`ModernSkinRenderer`'s metal window background).
    func fill(_ rect: CGRect, in context: CGContext) {
        context.saveGState()
        context.clip(to: rect)
        context.setFillColor(material.backgroundBase.cgColor)
        context.fill(rect)
        if let sheen = Self.sheens[self] {
            context.drawLinearGradient(sheen, start: CGPoint(x: rect.midX, y: rect.minY),
                                       end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
        }
        let bright = NSColor.white.withAlphaComponent(material.brushHighlightStrong).cgColor
        let faint = NSColor.white.withAlphaComponent(material.brushHighlightFaint).cgColor
        for (stripe, y) in stride(from: rect.minY, through: rect.maxY, by: 2).enumerated() {
            context.setFillColor(stripe.isMultiple(of: 2) ? bright : faint)
            context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: 0.5))
        }
        context.restoreGState()
    }
}
