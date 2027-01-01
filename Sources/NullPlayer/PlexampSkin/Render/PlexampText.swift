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
    /// The kind of face the characters its font lacks are drawn in: `serif`, `mono`, or nil for the system's choice.
    var fallback: String?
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
        "display": ("Orbitron-Variable", "Fonts/Plexamp"), "mono": ("ShareTechMono-Regular", "Fonts/Plexamp"),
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
            // large sizes.
            var axes: [Int: Double] = [:]
            if ["inter", "system"].contains(style.font) { axes[0x7767_6874] = Double(style.weight) } // 'wght'
            if ["inter", "system"].contains(style.font) { axes[0x6F70_737A] = 14 } // 'opsz'
            var attributes: [CFString: Any] = [:]
            if !axes.isEmpty { attributes[kCTFontVariationAttribute] = axes }
            if let cascade = cascade(style.fallback) { attributes[kCTFontCascadeListAttribute] = cascade }
            guard !attributes.isEmpty else { return CTFontCreateWithFontDescriptor(d, size, nil) }
            return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(d, attributes as CFDictionary), size, nil)
        }
        // A missing face is drawn in Inter (skins.md § *Skin files*).
        if style.font != "inter" {
            var inter = style
            inter.font = "inter"
            return font(inter)
        }
        return NSFont.systemFont(ofSize: size, weight: nsWeight(style.weight)) as CTFont
    }

    /// The faces tried for a character the font lacks (skins.md § `text`: `fallback`): the bundled one of that kind, then the Mac's.
    private static func cascade(_ kind: String?) -> [CTFontDescriptor]? {
        let (bundled, system): (String, [String])
        switch kind {
        case "serif": (bundled, system) = ("serif", ["HiraMinProN-W3", "AppleMyungjo", "STSongti-SC-Regular", "TimesNewRomanPSMT"])
        case "mono": (bundled, system) = ("mono", ["Menlo-Regular"])
        default: return nil
        }
        return [bundledDescriptor(bundled)].compactMap { $0 } + system.map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, 0) }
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
    private let tracking: Double

    init(lines: [CTLine], lineHeight: CGFloat, ascent: CGFloat, descent: CGFloat, size: CGSize, tracking: Double, isCut: Bool = false) {
        self.isCut = isCut
        self.tracking = tracking
        self.lines = lines
        self.lineHeight = lineHeight
        self.ascent = ascent
        self.descent = descent
        self.size = size
    }

    /// The first line's baseline, from the text's top.
    var firstBaseline: CGFloat { (lineHeight - ascent - descent) / 2 + ascent }

    /// How wide a line's words are: the spaces it ends with don't count, nor the tracking after its last character (measured in
    /// Plexamp 5.1.0-beta.6), in its box's own width, in whether it fits or in where it is aligned.
    static func width(of line: CTLine, tracking: Double) -> Double {
        CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line) - tracking
    }

    func width(of line: CTLine) -> CGFloat { CGFloat(Self.width(of: line, tracking: tracking)) }

    /// Where a line begins, on its baseline, in a text drawn at `rect`.
    func start(of line: CTLine, number i: Int, in rect: CGRect, align: String) -> CGPoint {
        let inset = Self.cellInset(of: line)
        let width = inset + width(of: line)
        let x = align == "center" ? rect.midX - width / 2 : align == "right" ? rect.maxX - width : rect.minX
        return CGPoint(x: x + inset, y: rect.minY + self.inset(in: rect.height) + CGFloat(i) * lineHeight + firstBaseline)
    }

    /// How far into its cell the line's first character stands (`PlexampText.inCells`).
    static func cellInset(of line: CTLine) -> CGFloat {
        guard let first = (CTLineGetGlyphRuns(line) as? [CTRun])?.first else { return 0 }
        return (CTRunGetAttributes(first) as NSDictionary)[PlexampText.cellInset] as? CGFloat ?? 0
    }

    /// The characters of the text a line shows, without the ellipsis it may be cut with.
    static func words(of line: CTLine) -> Range<Int> {
        let range = CTLineGetStringRange(line), end = range.location + range.length
        let isCut = (CTLineGetGlyphRuns(line) as? [CTRun])?.contains { (CTRunGetAttributes($0) as NSDictionary)[PlexampText.cutMark] != nil } == true
        return range.location..<max(range.location, isCut ? end - 1 : end)
    }

    /// How far down a box `height` tall its lines begin: they stand in its middle, past both its ends in one too short for them
    /// (measured in Plexamp 5.1.0-beta.6). Less than a point is only the layout's rounding.
    func inset(in height: CGFloat) -> CGFloat {
        let spare = (height - size.height) / 2
        return abs(spare) < 0.5 || !spare.isFinite ? 0 : spare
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
        guard style.fallback == "mono" else { return NSAttributedString(string: text, attributes: attributes) }
        return inCells(NSMutableAttributedString(string: text, attributes: attributes), font, tracking: CGFloat(style.tracking))
    }

    /// Half the room a character leaves in its cells, which a line that begins with it begins after.
    static let cellInset = NSAttributedString.Key("PlexampCellInset")

    /// On the ellipsis a line is cut with, which is none of the text's own words.
    static let cutMark = NSAttributedString.Key("PlexampCutMark")

    /// Each character `font` lacks set in whole cells of its figure's width and in their middle, as a terminal sets a kanji in two.
    private static func inCells(_ text: NSMutableAttributedString, _ font: CTFont, tracking: CGFloat) -> NSAttributedString {
        func advance(_ font: CTFont, _ characters: [UniChar]) -> CGFloat? {
            var glyphs = [CGGlyph](repeating: 0, count: characters.count)
            guard CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count) else { return nil }
            return CGFloat(CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, nil, 1))
        }
        guard let cell = advance(font, Array("0".utf16)), cell > 0 else { return text }
        let words = text.string as NSString
        var at = 0, last: (range: NSRange, half: CGFloat)?
        func space(_ next: CGFloat) {
            guard let last, last.half + next > 0 else { return }
            text.addAttribute(NSAttributedString.Key(kCTKernAttributeName as String), value: tracking + last.half + next, range: last.range)
        }
        while at < words.length {
            let range = words.rangeOfComposedCharacterSequence(at: at)
            at = NSMaxRange(range)
            let character = words.substring(with: range), units = Array(character.utf16)
            var half: CGFloat = 0
            if advance(font, units) == nil {
                let face = CTFontCreateForString(font, character as CFString, CFRange(location: 0, length: units.count))
                if let width = advance(face, units), width > 0 { half = ((width / cell).rounded(.up) * cell - width) / 2 }
                text.addAttribute(cellInset, value: half, range: range)
            }
            space(half)
            last = (range, half)
        }
        space(0)
        return text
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
                                         size: CGSize(width: made.size.width, height: full.lineHeight), tracking: plain.tracking, isCut: made.isCut)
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

    /// The line from `start` cut to `width` with an ellipsis, after a space too if that is where it is cut, as Plexamp has it
    /// (`CTLineCreateTruncatedLine` drops the space). The words before it keep their places in the string.
    private static func cut(_ text: NSAttributedString, _ typesetter: CTTypesetter, from start: Int, width: Double, _ style: PlexampTextStyle) -> CTLine {
        let ellipsis = attributed("…", style)
        let room = width - PlexampTextLayout.width(of: CTLineCreateWithAttributedString(ellipsis), tracking: style.tracking)
        let count = room > 0 ? CTTypesetterSuggestClusterBreak(typesetter, start, room) : 0
        let words = NSMutableAttributedString(attributedString: text.attributedSubstring(from: NSRange(location: 0, length: start + count)))
        // Its own room after the last character, not the next one's before it.
        if count > 0, let half = words.attribute(cellInset, at: words.length - 1, effectiveRange: nil) as? CGFloat {
            let last = (words.string as NSString).rangeOfComposedCharacterSequence(at: words.length - 1)
            words.addAttribute(NSAttributedString.Key(kCTKernAttributeName as String), value: CGFloat(style.tracking) + half, range: last)
        }
        words.append(ellipsis)
        words.addAttribute(cutMark, value: true, range: NSRange(location: words.length - 1, length: 1))
        return CTTypesetterCreateLine(CTTypesetterCreateWithAttributedString(words), CFRange(location: start, length: count + 1))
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
            var count = CTTypesetterSuggestLineBreak(typesetter, start, max(width + style.tracking, 1))
            if count <= 0 { count = length - start }
            count = lineEnd(text, from: start, proposed: count, length: length)
            let isLast = lines.count == limit - 1 && start + count < length
            var line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: isLast ? length - start : count))
            let run = PlexampTextLayout.width(of: line, tracking: style.tracking)
            if isLast || (maxWidth != nil && run > width + 0.5) {
                isCut = true
                line = cut(attributed, typesetter, from: start, width: width, style)
            }
            lines.append(line)
            start += count
        }
        if lines.isEmpty { lines = [CTLineCreateWithAttributedString(attributed)] }
        let widest = lines.map { CGFloat(max(0, PlexampTextLayout.width(of: $0, tracking: style.tracking))) }.max() ?? 0
        return PlexampTextLayout(lines: lines, lineHeight: lineHeight, ascent: ascent, descent: descent,
                                 size: CGSize(width: ceil(widest), height: lineHeight * CGFloat(lines.count)),
                                 tracking: style.tracking, isCut: isCut)
    }
}
