import AppKit
import CoreText

/// How a `text` node sets its words (`skins.md` § `text`).
struct PlexampTextStyle: Hashable {
    var font = "inter"
    var size: Double = 15
    var weight = 400
    /// Points per line, each line's box that tall with the type centred in it; nil for the face's own.
    var lineHeight: Double?
    var tracking: Double = 0
    var align = "left"
    /// At most this many lines, the last cut with an ellipsis.
    var lines = 1
    var textCase: String?
    /// The smallest it is set to show all its words, and whether its lines are made alike (skins.md § `text`).
    var minSize: Double?
    var wrapsEvenly = false
}

/// The faces a skin names (`font`): the open-licensed faces the decision record bundles
/// (`Resources/Fonts/Plexamp`, and the app's Silkscreen and ChicagoKare), and a skin's own
/// `fonts/…` files, each found by its file rather than a family name it might not carry.
enum PlexampFonts {
    private static let lock = NSLock()
    private static var descriptors: [String: CTFontDescriptor] = [:]
    /// The file each skin's own font was made from, so one the skin was edited to change is made again.
    private static var ownFiles: [String: Data] = [:]

    /// The bundled file a built-in name stands for (skins.md § `text`: `font`). Pixel is Silkscreen and
    /// Chicago is ChicagoKare, the app's own remakes, in place of the spec's ChiKareGo2.
    static let bundled: [String: (file: String, folder: String?)] = [
        "inter": ("Inter-Variable", "Fonts/Plexamp"), "system": ("Inter-Variable", "Fonts/Plexamp"),
        "display": ("Inter-Variable", "Fonts/Plexamp"), "mono": ("JetBrainsMono-Variable", "Fonts/Plexamp"),
        "serif": ("InstrumentSerif-Regular", "Fonts/Plexamp"), "italic": ("InstrumentSerif-Italic", "Fonts/Plexamp"),
        "blackletter": ("UnifrakturMaguntia-Book", "Fonts/Plexamp"), "groovy": ("Shrikhand-Regular", "Fonts/Plexamp"),
        "typewriter": ("SpecialElite-Regular", "Fonts/Plexamp"), "heavy": ("BowlbyOne-Regular", "Fonts/Plexamp"),
        "marker": ("PermanentMarker-Regular", "Fonts/Plexamp"),
        "pixel": ("Silkscreen-Regular", "Fonts"), "chicago": ("ChicagoKare-Regular", "Fonts"),
    ]

    private static func bundledDescriptor(_ name: String) -> CTFontDescriptor? {
        guard let entry = bundled[name] else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let hit = descriptors[entry.file] { return hit }
        guard let url = BundleHelper.url(forResource: entry.file, withExtension: "ttf", subdirectory: entry.folder),
              let list = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let first = list.first else { return nil }
        descriptors[entry.file] = first
        return first
    }

    /// A skin's own font file (`fonts/lcd.ttf`), at most 1 MB (the spec's); nil for one that isn't a font.
    static func register(_ data: Data, key: String) {
        lock.lock(); defer { lock.unlock() }
        guard ownFiles[key] != data else { return }
        ownFiles[key] = data
        descriptors[key] = data.count <= 1_024 * 1_024 ? CTFontManagerCreateFontDescriptorFromData(data as CFData) : nil
        PlexampText.forget()
    }

    static func ownDescriptor(_ key: String) -> CTFontDescriptor? {
        lock.lock(); defer { lock.unlock() }
        return descriptors[key]
    }

    static func font(_ style: PlexampTextStyle) -> CTFont {
        let size = CGFloat(max(style.size, 1))
        if let d = bundledDescriptor(style.font) ?? ownDescriptor(style.font) {
            // A variable face takes its weight on its axis; only Inter and system have weights (spec).
            // Inter's optical size is pinned: skins measure its text cut (Delay's digit strips carry its
            // advances in font units), and Core Text would otherwise pick the narrower display cut at
            // large sizes. `display` is that cut.
            var axes: [Int: Double] = [:]
            if ["inter", "system", "display", "mono"].contains(style.font) { axes[0x7767_6874] = Double(style.weight) } // 'wght'
            if ["inter", "system"].contains(style.font) { axes[0x6F70_737A] = 14 } // 'opsz'
            if style.font == "display" { axes[0x6F70_737A] = 32 }
            guard !axes.isEmpty else { return CTFontCreateWithFontDescriptor(d, size, nil) }
            let varied = CTFontDescriptorCreateCopyWithAttributes(d, [kCTFontVariationAttribute: axes] as CFDictionary)
            return CTFontCreateWithFontDescriptor(varied, size, nil)
        }
        // A missing face is drawn in Inter (skins.md § *Skin files*).
        if style.font != "inter" {
            var inter = style
            inter.font = "inter"
            return font(inter)
        }
        return NSFont.systemFont(ofSize: size, weight: nsWeight(style.weight)) as CTFont
    }

    private static func nsWeight(_ w: Int) -> NSFont.Weight {
        switch w {
        case ..<150: return .ultraLight
        case ..<250: return .thin
        case ..<350: return .light
        case ..<450: return .regular
        case ..<550: return .medium
        case ..<650: return .semibold
        case ..<750: return .bold
        case ..<850: return .heavy
        default: return .black
        }
    }
}

/// A text set into lines: what layout measures and the renderer draws.
final class PlexampTextLayout {
    let lines: [CTLine]
    let lineHeight: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    let size: CGSize
    /// Some of its words didn't fit.
    let isCut: Bool

    init(lines: [CTLine], lineHeight: CGFloat, ascent: CGFloat, descent: CGFloat, size: CGSize, isCut: Bool = false) {
        self.isCut = isCut
        self.lines = lines
        self.lineHeight = lineHeight
        self.ascent = ascent
        self.descent = descent
        self.size = size
    }

    /// The first line's baseline, from the text's top.
    var firstBaseline: CGFloat { (lineHeight - ascent - descent) / 2 + ascent }

    /// Where a line begins, on its baseline, in a text drawn at `rect`.
    func start(of line: CTLine, number i: Int, in rect: CGRect, align: String) -> CGPoint {
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
        let x = align == "center" ? rect.midX - width / 2 : align == "right" ? rect.maxX - width : rect.minX
        return CGPoint(x: x, y: rect.minY + CGFloat(i) * lineHeight + firstBaseline)
    }

    /// Whether `words`, set here, are read from right to left, by their first letter.
    func startsAtRight(_ words: String) -> Bool {
        guard let letter = words.firstIndex(where: \.isLetter)?.utf16Offset(in: words), let line = lines.first else { return false }
        return ((CTLineGetGlyphRuns(line) as? [CTRun]) ?? []).contains {
            let range = CTRunGetStringRange($0)
            return CTRunGetStatus($0).contains(.rightToLeft) && (range.location..<range.location + range.length).contains(letter)
        }
    }

    /// Draws into a flipped context (y down) at `rect`, each line aligned in it.
    /// The type takes the context's fill colour.
    func draw(in context: CGContext, rect: CGRect, align: String) {
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (i, line) in lines.enumerated() {
            context.textPosition = start(of: line, number: i, in: rect, align: align)
            CTLineDraw(line, context)
        }
        context.restoreGState()
    }
}

enum PlexampText {
    private static let cacheLock = NSLock()
    private struct Key: Hashable { let string: String; let style: PlexampTextStyle; let width: Int }
    private static var cache: [Key: PlexampTextLayout] = [:]

    /// Lets go of every text set, as a font of one of them has changed.
    static func forget() { cacheLock.withLock { cache.removeAll() } }

    /// `string` as `style` sets it.
    static func shown(_ string: String, _ style: PlexampTextStyle) -> String {
        let text = string.replacingOccurrences(of: "\n", with: " ") // as Plexamp draws it
        return style.textCase == "upper" ? text.uppercased() : style.textCase == "lower" ? text.lowercased() : text
    }

    static func attributed(_ string: String, _ style: PlexampTextStyle) -> NSAttributedString {
        let text = shown(string, style)
        let font = PlexampFonts.font(style)
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        if style.tracking != 0 { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = style.tracking }
        return NSAttributedString(string: text, attributes: attributes)
    }

    /// Whether a line may end before `i`, as Plexamp has it: after a space or beside a Chinese or Japanese character,
    /// never inside a word, nor at its hyphen or slash.
    // ponytail: Thai and Korean weren't tried in Plexamp; they break at their spaces.
    private static func breaks(_ text: NSString, before i: Int) -> Bool {
        func space(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 || c == 0x3000 }
        func wide(_ c: unichar) -> Bool { (0x2E80...0x9FFF).contains(c) || (0xF900...0xFAFF).contains(c) || (0xFF00...0xFFEF).contains(c)
            || (0xD840...0xD8FF).contains(c) } // the first half of a rarer one
        var before = text.character(at: i - 1)
        let after = text.character(at: i)
        if UTF16.isTrailSurrogate(after) { return false }
        if UTF16.isTrailSurrogate(before), i > 1 { before = text.character(at: i - 2) }
        return !space(after) && (space(before) || wide(before) || wide(after))
    }

    /// A line's length from `start`, as the count `proposed` moved to the nearest place a line may break: back within it, or
    /// else on past it, so a word is never split.
    static func lineEnd(_ text: NSString, from start: Int, proposed count: Int, length: Int) -> Int {
        guard start + count < length, !breaks(text, before: start + count) else { return count }
        return ((start + 1)..<(start + count)).last { breaks(text, before: $0) }.map { $0 - start }
            ?? ((start + count)..<length).first { breaks(text, before: $0) }.map { $0 - start } ?? length - start
    }

    /// Sets `string` into lines no wider than `maxWidth` (nil: as wide as it runs). A word wider than that is cut with an
    /// ellipsis on a line of its own, and the words after it go on below.
    static func layout(_ string: String, _ style: PlexampTextStyle, maxWidth: CGFloat?) -> PlexampTextLayout {
        let key = Key(string: string, style: style, width: maxWidth.map { PlexampValue.whole($0 * 4) } ?? -1)
        cacheLock.lock()
        if let hit = cache[key] { cacheLock.unlock(); return hit }
        cacheLock.unlock()
        let result = fitted(string, style, maxWidth: maxWidth) ?? set(string, style, maxWidth: maxWidth)
        cacheLock.lock()
        if cache.count > 4_000 { cache.removeAll() }
        cache[key] = result
        cacheLock.unlock()
        return result
    }

    /// A text with a `minSize` or an even `wrap`, set at the size and the width those give; nil for any other.
    private static func fitted(_ string: String, _ style: PlexampTextStyle, maxWidth: CGFloat?) -> PlexampTextLayout? {
        guard let maxWidth, style.minSize != nil || style.wrapsEvenly else { return nil }
        var plain = style
        (plain.minSize, plain.wrapsEvenly) = (nil, false)
        var made = set(string, plain, maxWidth: maxWidth)
        if let least = style.minSize.map({ max(1, $0) }), made.isCut, least < style.size {  // a font is never under 1 point
            // The largest whole size that shows all of it, or else the smallest (measured in Plexamp 5.1.0-beta.6).
            let height = style.lineHeight.map { $0 / style.size }
            while made.isCut, plain.size > least {
                plain.size = max(least, plain.size.rounded(.up) - 1)
                plain.lineHeight = height.map { $0 * plain.size }
                made = set(string, plain, maxWidth: maxWidth)
            }
            // One line stands where it would at its own size.
            if style.lines <= 1 {
                let full = set(string, style, maxWidth: maxWidth)
                made = PlexampTextLayout(lines: made.lines, lineHeight: full.lineHeight, ascent: full.ascent, descent: full.descent,
                                         size: CGSize(width: made.size.width, height: full.lineHeight), isCut: made.isCut)
            }
        }
        if style.wrapsEvenly, made.lines.count > 1, !made.isCut {
            // The narrowest that takes no more lines.
            var (low, high) = (maxWidth / CGFloat(made.lines.count) * 0.5, maxWidth)
            while high - low > 1 {
                let middle = (low + high) / 2, tried = set(string, plain, maxWidth: middle)
                if tried.lines.count == made.lines.count, !tried.isCut { (high, made) = (middle, tried) } else { low = middle }
            }
        }
        return made
    }

    private static func set(_ string: String, _ style: PlexampTextStyle, maxWidth: CGFloat?) -> PlexampTextLayout {
        let attributed = attributed(string, style)
        let font = PlexampFonts.font(style)
        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font), leading = CTFontGetLeading(font)
        let lineHeight = style.lineHeight.map { CGFloat($0) } ?? ascent + descent + leading
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        var lines: [CTLine] = []
        let length = attributed.length
        var start = 0
        let text = attributed.string as NSString
        let limit = max(style.lines, 1)
        var isCut = false
        while start < length, lines.count < limit {
            let width = maxWidth.map { Double(max($0, 1)) } ?? 1e7
            var count = CTTypesetterSuggestLineBreak(typesetter, start, width)
            if count <= 0 { count = length - start }
            count = lineEnd(text, from: start, proposed: count, length: length)
            let isLast = lines.count == limit - 1 && start + count < length
            var line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: isLast ? length - start : count))
            let run = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
            if isLast || (maxWidth != nil && run > width + 0.5) {
                isCut = true
                let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributed.attributes(at: max(0, length - 1), effectiveRange: nil)))
                line = CTLineCreateTruncatedLine(line, width, .end, ellipsis) ?? line
            }
            lines.append(line)
            start += count
        }
        if lines.isEmpty { lines = [CTLineCreateWithAttributedString(attributed)] }
        let widest = lines.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth($0)) }.max() ?? 0
        return PlexampTextLayout(lines: lines, lineHeight: lineHeight, ascent: ascent, descent: descent,
                                 size: CGSize(width: ceil(widest), height: lineHeight * CGFloat(lines.count)), isCut: isCut)
    }
}
