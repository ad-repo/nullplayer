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

    /// The finish nearest the metal in `face`, or nil when too little of it is metal.
    ///
    /// Metal is grey or warm and *shaded*: neighbouring pixels differ a little (sheen, grain), where a
    /// flat interface's are equal and lettering's edges differ a lot.
    static func match(face: CGImage, evidence: Evidence = .none) -> MetalFinish? {
        let scale = min(1, 192 / CGFloat(max(face.width, face.height, 1)))
        let width = max(1, Int(CGFloat(face.width) * scale)), height = max(1, Int(CGFloat(face.height) * scale))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(face, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        func lightness(_ i: Int) -> Double { Double(Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])) / 3 }
        var opaque = 0
        var light: [Int] = [], dark: [Int] = [], neutral = 0
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                guard pixels[i + 3] > 250 else { continue }
                opaque += 1
                let own = lightness(i)
                let step = max(x + 1 < width ? abs(lightness(i + 4) - own) : 0,
                               y + 1 < height ? abs(lightness(i + width * 4) - own) : 0)
                guard step > 0.6, step < 16 else { continue }
                let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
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
        let metal: [Int]
        if isLight, !light.isEmpty { metal = light }
        else if Double(dark.count) >= darkShare * Double(max(opaque, 1)), !dark.isEmpty { metal = dark }
        else { return nil }
        let tone = (0..<3).map { channel in Double(metal.map { pixels[$0 + channel] }.sorted()[metal.count / 2]) / 255 }
        if evidence == .none, tone.reduce(0, +) / 3 * 255 > brightestMetal { return nil }
        return allCases.min { $0.distance(to: tone) < $1.distance(to: tone) }
    }

    private func distance(to tone: [Double]) -> Double {
        guard let base = material.backgroundBase.usingColorSpace(.deviceRGB) else { return .infinity }
        return zip([base.redComponent, base.greenComponent, base.blueComponent], tone)
            .reduce(0) { $0 + pow(Double($1.0) - $1.1, 2) }
    }

    /// Paints the finish over `rect` in a flipped (top-left) context, its sheen running down `rect`
    /// as the Original-Metal windows' does (`ModernSkinRenderer`'s metal window background).
    func fill(_ rect: CGRect, in context: CGContext) {
        let material = material
        context.saveGState()
        context.clip(to: rect)
        context.setFillColor(material.backgroundBase.cgColor)
        context.fill(rect)
        if let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: material.backgroundStops.map(\.color.cgColor) as CFArray,
                                  locations: material.backgroundStops.map(\.location)) {
            context.drawLinearGradient(sheen, start: CGPoint(x: rect.midX, y: rect.minY),
                                       end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
        }
        for (stripe, y) in stride(from: rect.minY, through: rect.maxY, by: 2).enumerated() {
            let alpha = stripe.isMultiple(of: 2) ? material.brushHighlightStrong : material.brushHighlightFaint
            context.setFillColor(NSColor.white.withAlphaComponent(alpha).cgColor)
            context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: 0.5))
        }
        context.restoreGState()
    }
}

extension SkinnedSurfaceStyle {
    /// What a mark must clear where the sheen is brightest or darkest, a narrow band: at the full
    /// `minimumContrast` gunmetal and bronze leave no colour that is also apart from white rows.
    static let sheenContrast: CGFloat = 2.5

    /// This style on a metal ground: rows in black or white, the skin's own colours marking the
    /// selected and playing ones wherever they can be read along the sheen.
    func wearing(_ finish: MetalFinish) -> SkinnedSurfaceStyle {
        let ground = finish.material.backgroundBase
        let rows = Self.legible(preferring: [], on: ground)
        // The first stop is the lit top edge, above any row.
        let sheen = finish.material.backgroundStops.dropFirst().map(\.color)
        func marks(_ colors: [NSColor]) -> [NSColor] {
            colors.filter { color in
                Self.contrastRatio(color, ground) >= Self.minimumContrast
                    && sheen.allSatisfy { Self.contrastRatio(color, $0) >= Self.sheenContrast }
                    && Self.contrastRatio(color, rows) >= Self.distinctFromRows
            }
        }
        // A dark and a light ink each, for a skin whose own colours cannot be read on the metal.
        let selected = marks([selectionBackground, selectionText,
                              NSColor(deviceRed: 0.04, green: 0.16, blue: 0.50, alpha: 1),
                              NSColor(deviceRed: 0.55, green: 0.82, blue: 1, alpha: 1)])
        let playing = marks([currentText,
                             NSColor(deviceRed: 0.50, green: 0.06, blue: 0.04, alpha: 1),
                             NSColor(deviceRed: 1, green: 0.78, blue: 0.30, alpha: 1)])
        let selection = Self.legible(preferring: [selectionBackground, Self.blend(ground, toward: rows, by: 0.35)],
                                     on: ground, threshold: 1.3)
        var style = SkinnedSurfaceStyle(roles: SkinnedSurfaceRoles(
            background: ground, text: rows,
            currentText: playing.first ?? rows,
            selectionBackground: selection, selectionText: selectionText,
            treeText: rows, treeSelection: selection,
            playlistMarks: .init(selected: selected, playing: playing)))
        style.metalFinish = finish
        return style
    }

    /// Fills `rect` with the ground, metal or flat, in a flipped (top-left) context.
    func fillGround(_ rect: CGRect, in context: CGContext) {
        if let metalFinish {
            metalFinish.fill(rect, in: context)
        } else {
            context.setFillColor(background.cgColor)
            context.fill(rect)
        }
    }
}

extension SkinnedSurfaceStyle {
    /// A `.wal` palette on `finish`, unless the user set a colour by hand, which that ground would overrule.
    init(palette: WasabiPalette, on finish: MetalFinish?) {
        self.init(palette: palette)
        if let finish, palette.overriddenRoles.isEmpty { self = wearing(finish) }
    }
}
