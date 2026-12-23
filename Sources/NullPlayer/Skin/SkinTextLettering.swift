import AppKit

extension SkinElements.TextFont {
    /// What text in this font is drawn on: the marquee's display it is authored for, or a ground of another
    /// colour, where the font's own background may show as a box.
    enum Ground: Hashable {
        case marquee
        /// The skin's list background, `PlaylistColors.normalBackground`.
        case list
        /// The dark plate `SkinRenderer` draws behind the title of the windows a skin has no artwork for.
        case titlePlate
        /// A display of the app's own, filled with this colour: the Equalizer Studio's profile name, the compact
        /// player bar.
        case display(NSColor)

        static let titlePlateColor = NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.18, alpha: 1.0)

        fileprivate func color(in colors: PlaylistColors) -> NSColor? {
            switch self {
            case .marquee: return nil
            case .list: return colors.normalBackground
            case .titlePlate: return Self.titlePlateColor
            case .display(let color): return color
            }
        }
    }
}

/// TEXT.BMP for a ground other than its marquee display: the sheet with the font's own background made
/// transparent, where that background would show as a box behind the text.
final class UnboxedTextSheets {
    /// The lettering in the font's own colours, or `color` where those can't be read without the box. Nil
    /// where the font's background can't be told from the ground: the skin's own sheet shows no box there.
    let plain: NSImage?
    /// The lettering in white, or in a playlist colour where white can't be read.
    let white: NSImage
    /// The colour of `plain`'s lettering, nil with it.
    let color: NSColor?
    /// The colour of `white`'s: white, or what stands in for it.
    let whiteColor: NSColor

    /// What was made of one text image; nil for a ground looked at with nothing to remove.
    private final class Made { var sheets: [SkinElements.TextFont.Ground: UnboxedTextSheets?] = [:] }
    private static var key: UInt8 = 0

    /// `skin`'s sheets for `ground`, or nil when its own sheet is to be drawn as authored. Kept with the text
    /// image, so every renderer of the skin shares them: a view that makes one per draw would
    /// otherwise hand `smoothPixelArt`, which magnifies them, new ones each time.
    static func sheets(for skin: Skin, on ground: SkinElements.TextFont.Ground) -> UnboxedTextSheets? {
        guard let text = skin.text, let color = ground.color(in: skin.playlistColors) else { return nil }
        let made = objc_getAssociatedObject(text, &key) as? Made ?? Made()
        if let known = made.sheets[ground] { return known }
        let sheets = UnboxedTextSheets(text: text, ground: color, colors: skin.playlistColors)
        made.sheets[ground] = .some(sheets)
        objc_setAssociatedObject(text, &key, made, .OBJC_ASSOCIATION_RETAIN)
        return sheets
    }

    private init?(text: NSImage, ground: NSColor, colors: PlaylistColors) {
        guard let sheet = text.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let lettering = SkinElements.TextFont.lettering(of: sheet, on: ground, colors: colors) else { return nil }
        plain = lettering.plain.map { NSImage(cgImage: $0, size: .zero) }
        white = NSImage(cgImage: lettering.white, size: .zero)
        color = lettering.color
        whiteColor = lettering.whiteColor
    }
}

extension SkinElements.TextFont {
    /// The cells of `sheet` with the font's own background made transparent, for text on `ground`:
    /// in the font's own colours (`color` is their main one) and in white, each replaced by a playlist
    /// text colour, or black or white, if any of it can't be read there without the box. `plain` is nil when the
    /// font's background looks like `ground`: there is no box. All of it is nil when the background is already
    /// transparent, or visibly patterned, and so can't be told from the lettering. The space cell decides for the whole sheet: in a letter's cell a
    /// pattern can't be told from shading or a halo, and what is left of them in Sony Esprit and Zelda
    /// Amp 3 is, on average, fainter than the box.
    static func lettering(of sheet: CGImage, on ground: NSColor,
                          colors: PlaylistColors) -> (plain: CGImage?, white: CGImage, color: NSColor?, whiteColor: NSColor)? {
        // Only the cells: a skin's sheet can be any size, and this runs during a draw.
        guard let sheet = sheet.cropping(to: cellBounds) else { return nil }
        let width = sheet.width, height = sheet.height
        let space = CGColorSpaceCreateDeviceRGB(), layout = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let seen = ground.usingColorSpace(.deviceRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: layout) else { return nil }
        context.draw(sheet, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let pixels = [UInt8](UnsafeBufferPointer(start: data, count: width * height * 4))
        func rgba(_ index: Int) -> [Int] { (0..<4).map { Int(pixels[index * 4 + $0]) } }
        func distance(_ a: [Int], _ b: [Int]) -> Int { (0..<3).reduce(0) { $0 + abs(a[$1] - b[$1]) } }

        let blank = character(" ")
        guard Int(blank.maxX) <= width, Int(blank.maxY) <= height else { return nil }
        let own = rgba(Int(blank.minY) * width + Int(blank.minX))
        func differs(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).contains { abs($0 - $1) > visibleDifference } }
        let isFlat = (Int(blank.minY)..<Int(blank.maxY)).allSatisfy { y in
            (Int(blank.minX)..<Int(blank.maxX)).allSatisfy { !differs(rgba(y * width + $0), own) }
        }
        let target = [seen.redComponent, seen.greenComponent, seen.blueComponent].map { Int(($0 * 255).rounded()) }
        guard isFlat, own[3] == 255 else { return nil }
        let showsBox = differs(Array(own.prefix(3)), target)

        let letter = Array((glyphColor(in: sheet).components ?? [0, 1, 0]).prefix(3))
        let ink = letter.map { Int(($0 * 255).rounded()) }
        guard differs(ink, own) else { return nil }
        let span = distance(ink, own)
        /// How far `pixel` is, in its furthest channel, from the nearest mix of the background and `shade`.
        func distance(of pixel: [Int], fromMixesWith shade: [Double]) -> Double {
            let line = (0..<3).map { shade[$0] - Double(own[$0]) }, offset = (0..<3).map { Double(pixel[$0] - own[$0]) }
            let along = zip(line, offset).reduce(0) { $0 + $1.0 * $1.1 } / max(line.reduce(0) { $0 + $1 * $1 }, 1)
            return (0..<3).map { abs(offset[$0] - min(max(along, 0), 1) * line[$0]) }.max() ?? 0
        }
        let shades = stride(from: 0.0, through: 1, by: 0.125).map { shade in ink.map { Double($0) * shade } }

        func share(_ pixel: [Int]) -> Double { min(1, Double(distance(pixel, own)) / Double(span)) }
        func isAnotherColour(_ pixel: [Int]) -> Bool {
            pixel[3] > 0 && differs(pixel, own) && share(pixel) >= minimumShareOfAColour
                && shades.allSatisfy { distance(of: pixel, fromMixesWith: $0) >= anotherColour }
        }
        // A colour of its own makes up most of some letter. One that only ever trims the letters' colour is a
        // soft corner, however far off: Modern Stereo Amplifier's tell its R from its A.
        var otherColours: Set<[Int]> = []
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        // Letters and digits only: Zelda Amp 3 has a symbol in colours of its own. A short sheet lacks the last
        // cells, or part of them.
        let letters = cells.keys.filter { $0.isLetter || $0.isNumber }
        for cell in Set(letters.map { character($0).intersection(bounds) }) where !cell.isEmpty {
            let inCell = (Int(cell.minY)..<Int(cell.maxY)).flatMap { y in
                (Int(cell.minX)..<Int(cell.maxX)).map { rgba(y * width + $0) }
            }
            let main = inCell.filter { !differs($0, ink) }.count
            for (colour, count) in Dictionary(grouping: inCell, by: { $0 }).mapValues(\.count)
            where count > main && count >= smallestLetter && isAnotherColour(colour) {
                otherColours.insert(colour)
            }
        }

        /// How much of the pixel is lettering. A soft edge is a mix of the background and the letters' colour,
        /// or a darker shade of it; a letter in another colour is solid.
        func coverage(_ pixel: [Int]) -> Double {
            guard pixel[3] > 0, differs(pixel, own) else { return 0 }
            return otherColours.contains(pixel) ? 1 : share(pixel)
        }
        // Device RGB, as the sheet is drawn: `glyphColor`'s own space would shift the contrast.
        let letterColor = NSColor(deviceRed: letter[0], green: letter[1], blue: letter[2], alpha: 1)
        // Of a font that is soft all over, no pixel has a colour's full contrast: test what most have.
        let coverages = (0..<width * height).map { coverage(rgba($0)) }
        let strokes = coverages.filter { $0 >= minimumShareOfAColour }.sorted()
        let typical = strokes.isEmpty ? 1 : strokes[strokes.count / 2]
        func isLegible(_ color: NSColor, strength: Double) -> Bool {
            guard let drawn = seen.blended(withFraction: strength, of: color) else { return false }
            return SkinnedSurfaceStyle.contrastRatio(drawn, ground) >= minimumContrast
        }
        func legible(_ candidates: NSColor...) -> NSColor {
            candidates.first { isLegible($0, strength: typical) } ?? SkinnedSurfaceStyle.legible(preferring: [], on: ground)
        }

        /// The lettering in `ink`, or with the font's own shading.
        func drawn(in ink: NSColor?) -> CGImage? {
            let flat = ink?.usingColorSpace(.deviceRGB).map {
                [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Double($0 * 255) }
            }
            var out = pixels
            for index in 0..<width * height {
                let pixel = rgba(index)
                guard pixel[3] > 0 else { continue }
                let coverage = coverages[index]
                for channel in 0..<3 {
                    let value = flat.map { $0[channel] * coverage }
                        ?? Double(pixel[channel]) - Double(own[channel]) * (1 - coverage)
                    out[index * 4 + channel] = UInt8(min(max(value, 0), 255 * coverage).rounded())
                }
                out[index * 4 + 3] = UInt8((255 * coverage).rounded())
            }
            return CGDataProvider(data: Data(out) as CFData).flatMap {
                CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                        space: space, bitmapInfo: CGBitmapInfo(rawValue: layout), provider: $0, decode: nil,
                        shouldInterpolate: false, intent: .defaultIntent)
            }
        }

        let whiteColor = legible(.white, colors.currentText, colors.normalText)
        guard let white = drawn(in: whiteColor) else { return nil }
        guard showsBox else { return (nil, white, nil, whiteColor) }
        let keepsItsColours = isLegible(letterColor, strength: typical) && otherColours.allSatisfy {
            isLegible(NSColor(deviceRed: CGFloat($0[0]) / 255, green: CGFloat($0[1]) / 255, blue: CGFloat($0[2]) / 255,
                              alpha: 1), strength: 1)
        }
        let color = keepsItsColours ? letterColor : legible(colors.normalText, colors.currentText)
        guard let plain = drawn(in: keepsItsColours ? nil : color) else { return nil }
        return (plain, white, color, whiteColor)
    }

    /// Every character's cell, from the sheet's top left.
    private static let cellBounds = cells.keys.reduce(CGRect.null) { $0.union(character($1)) }

    /// How far apart, in one channel of 255, two backgrounds must be for the box to be seen.
    private static let visibleDifference = 16

    /// How far, in one channel of 255, a pixel must be from every soft edge the letters' colour can have to be
    /// another letter colour. Santamp's salmon is 41 off, the dark green in Pip Boy 2000's letters 26.
    private static let anotherColour = 33.0
    /// Fainter than this it is a glow round the letters, whatever its colour: Sony Esprit's navy is 0.26 of
    /// the way to the letters' colour, Santamp's salmon 0.44.
    private static let minimumShareOfAColour = 1.0 / 3
    /// The fewest pixels that make a letter; fewer are a dot, or noise.
    private static let smallestLetter = 4

    /// Below `SkinnedSurfaceStyle.minimumContrast`: skins write their own playlist text at 2.6:1.
    private static let minimumContrast: CGFloat = 2.5
}
