import CoreGraphics
import CoreText
import Foundation

/// Text as AIMP sets it, for the painter that draws it and the layout that sizes displays by it.
enum AIMPSkinText {
    /// `text` broken into lines no wider than `width` (and at its own line breaks, a Windows `\r\n`
    /// one), as a display with `WordWrap` or a `MultiLine` layout shows it. Markup is read over the
    /// whole text first: a `[U]` runs on past a line break to its `[/U]`.
    static func lines(_ text: String, font: AIMPSkinFont, width: CGFloat, shelf: AIMPSkinFonts.Shelf?) -> [CTLine] {
        let whole = Self.styled(text.replacingOccurrences(of: "\r\n", with: "\n"), font: font, shelf: shelf)
        let string = whole.string as NSString
        var paragraphs: [NSAttributedString] = [], from = 0
        while true {
            let rest = NSRange(location: from, length: string.length - from)
            let stop = string.rangeOfCharacter(from: .newlines, options: [], range: rest)
            guard stop.location != NSNotFound else { paragraphs.append(whole.attributedSubstring(from: rest)); break }
            paragraphs.append(whole.attributedSubstring(from: NSRange(location: from, length: stop.location - from)))
            from = stop.location + stop.length
        }
        return paragraphs.flatMap { styled -> [CTLine] in
            guard styled.length > 0 else { return [CTLineCreateWithAttributedString(styled)] }
            let typesetter = CTTypesetterCreateWithAttributedString(styled)
            var lines: [CTLine] = [], start = 0
            while start < styled.length {
                let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(max(1, width))))
                lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count)))
                start += count
            }
            return lines
        }
    }

    /// Whether `font`, asked for bold, is a regular face Windows would embolden: one the skin ships
    /// (not one Windows has a bold of), or a stand-in with no bold (`standIn`, decided where the face
    /// was made: `AIMPSkinFont.drawn`; CMD's bold Lucida Console rows, Andale Mono here, as its catalogue
    /// screenshot draws them bold). `shelf` is nil for a skin with no fonts of its own, which a stand-in
    /// still is emboldened in.
    static func emboldens(_ font: CTFont, shelf: AIMPSkinFonts.Shelf?, standIn: Bool) -> Bool {
        let family = CTFontCopyFamilyName(font) as String
        let shipped = shelf?.font(named: family) != nil && !AIMPSkinFont.windowsBold.contains(family.lowercased())
        guard shipped || standIn else { return false }
        if CTFontGetSymbolicTraits(font).contains(.traitBold) { return false }
        let weight = (CTFontCopyTraits(font) as? [CFString: Any])?[kCTFontWeightTrait] as? CGFloat ?? 0
        return weight <= 0.2
    }

    /// One line's height in `font`.
    static func lineHeight(_ font: AIMPSkinFont, shelf: AIMPSkinFonts.Shelf?) -> CGFloat {
        let ctFont = font.ctFont(on: shelf)
        return (CTFontGetAscent(ctFont) + CTFontGetDescent(ctFont) + CTFontGetLeading(ctFont)).rounded(.up)
    }

    /// How wide `text` draws in `font`.
    static func width(_ text: String, font: AIMPSkinFont, shelf: AIMPSkinFonts.Shelf?) -> CGFloat {
        let line = CTLineCreateWithAttributedString(Self.styled(text, font: font, shelf: shelf))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// How wide the widest of `text`'s lines (its own line breaks) draws in `font`, measured as
    /// `lines` breaks it: a bold or coloured run that opens on one line and closes on a later one
    /// carries over into that later line.
    static func widestLine(_ text: String, font: AIMPSkinFont, shelf: AIMPSkinFonts.Shelf?) -> CGFloat {
        lines(text, font: font, width: AIMPSkinPolicy.unwrapped, shelf: shelf)
            .map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }.max() ?? 0
    }

    /// `text` in `font`, through the markup AIMP's templates allow (Dark v1.7's title line):
    /// `[COLOR=#rrggbb]` (or `rrggbb`: Telos's, Analogue's), `[B]`, `[I]`, `[U]` and their closing
    /// tags; `[URL=…]` and `[/URL]` leave their text plain (Kantaris-Teyp's web page line). An
    /// unknown tag stays text.
    static func styled(_ text: String, font: AIMPSkinFont, shelf: AIMPSkinFonts.Shelf?) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var colors = [color(font.color)], bold = font.bold, italic = font.italic, underline = font.underline
        func append(_ run: Substring) {
            guard !run.isEmpty else { return }
            var face = font
            face.bold = bold
            let drawn = face.drawn(on: shelf)
            var ctFont = drawn.font
            if italic { ctFont = CTFontCreateCopyWithSymbolicTraits(ctFont, 0, nil, .traitItalic, .traitItalic) ?? ctFont }
            var attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): colors.last!,
            ]
            if underline { attributes[NSAttributedString.Key(kCTUnderlineStyleAttributeName as String)] = CTUnderlineStyle.single.rawValue }
            if font.strikeout { attributes[strikeout] = true }
            // Bold asked of a face the skin ships, or a stand-in, with no bold of its own (`AIMPSkinFont.face`):
            // emboldened as Windows does, by about a pixel, its outline stroked in its own colour and
            // each letter a pixel further on (iMac Dark Mod's Droid Serif header, Karo Block's
            // handwriting in AIMP 5.40).
            if bold, Self.emboldens(ctFont, shelf: shelf, standIn: drawn.standIn) {
                attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = -100 / max(CTFontGetSize(ctFont), 1)
                attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = colors.last!
                attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = 1
            }
            out.append(NSAttributedString(string: String(run), attributes: attributes))
        }
        var rest = text[...]
        while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
            let tag = rest[rest.index(after: open)..<close].uppercased()
            let hex = tag.hasPrefix("COLOR=") ? tag.dropFirst(6).drop { $0 == "#" } : ""
            let rgb = hex.count == 6 ? UInt32(hex, radix: 16) : nil
            let link = tag.hasPrefix("URL=") || tag == "/URL"
            guard ["B", "/B", "I", "/I", "U", "/U", "/COLOR"].contains(tag) || rgb != nil || link else {
                append(rest[...close])
                rest = rest[rest.index(after: close)...]
                continue
            }
            append(rest[..<open])
            rest = rest[rest.index(after: close)...]
            switch tag {
            case "B", "/B": bold = tag == "B" || font.bold
            case "I", "/I": italic = tag == "I" || font.italic
            case "U", "/U": underline = tag == "U" || font.underline
            case "/COLOR": if colors.count > 1 { colors.removeLast() }
            default: if let rgb { colors.append(color(0xFF00_0000 | rgb)) }
            }
        }
        append(rest)
        return out
    }

    /// Marks a run AIMP strikes out: Core Text draws no strikethrough, so the canvas rules it
    /// (`AIMPSkinCanvas.strike`).
    static let strikeout = NSAttributedString.Key("AIMPStrikeout")

    /// An ARGB colour.
    static func color(_ argb: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat(argb >> 16 & 0xFF) / 255, green: CGFloat(argb >> 8 & 0xFF) / 255,
                blue: CGFloat(argb & 0xFF) / 255, alpha: CGFloat(argb >> 24) / 255)
    }
}
