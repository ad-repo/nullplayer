import AppKit

/// How NullPlayer's *own* AppKit-drawn surfaces look inside somebody else's skin.
///
/// A skin family answers "what colour is a list row"; this answers "what does the whole surface look
/// like". The difference matters because the surfaces we draw ourselves — the library embedded in a
/// `.wal` skin's holder, and the playlist / equalizer / library windows we open beside a skin that
/// declares none — used to be painted by the *classic* renderer: `.wsz` sprite sheets, the 5×6 bitmap
/// font, and `skin.playlistColors` from whatever classic skin happened to be selected. Inside a
/// Winamp 5.x modern skin, or a Windows Media Player one, that is a foreign UI coloured by a skin the
/// user is not even looking at.
///
/// So this type does two jobs:
///
/// 1. **Widens a partial palette into a chrome.** Real skins declare a partial colour set — three
///    roles is common in `.wal`, and 84 of the 180 `.wmz` corpus archives declare no colour at all —
///    so bars, borders, dividers, and pressed states are *derived* by blending the roles a skin does
///    declare, rather than invented.
/// 2. **Replaces the bitmap font.** `font(scale:)` returns the proportional system font at the
///    classic glyph's cap height. The views still lay themselves out as
///    `text.count * SkinElements.TextFont.charWidth * scale`, so that width is a *reservation*, as a
///    Wasabi `forcefixed` is: the string is drawn inside it, shrunk only if it would not fit, and a
///    caller that centres or right-aligns a label measures the drawn run (`drawnWidth`). A
///    monospaced face pinned to the 5px advance used to fill the reservation exactly, at the price
///    of drawing every label a third taller than the bitmap glyph and twice the size of the skin's
///    own text beside it.
///
/// **It is family-neutral by construction**: it is built from `SkinnedSurfaceRoles`, seven colours and
/// nothing else. `WinampModernSurfaceStyle` (a typealias) derives those from a `WasabiPalette`;
/// `WMPSurfacePalette` derives them from the active `.wmz`. Neither family's markup is known here.
///
/// A style is only ever non-nil in a mode that hosts a foreign skin — `winampModern` and `wmp`.
/// Everywhere else `WindowManager.hostedSurfaceStyle` is nil and the views run their existing classic
/// paths unchanged.

/// The seven colours a skin family declares (or derives) for a hosted NullPlayer surface. Everything
/// else in `SkinnedSurfaceStyle` is blended from these.
struct SkinnedSurfaceRoles: Equatable {
    let background: NSColor
    let text: NSColor
    let currentText: NSColor
    let selectionBackground: NSColor
    let selectionText: NSColor
    let treeText: NSColor
    let treeSelection: NSColor
    /// True when the user set that role by hand, in which case the legibility guard below stands
    /// aside rather than overruling a number they were just shown.
    let selectionTextWasChosenByUser: Bool
    let textWasChosenByUser: Bool
    let currentTextWasChosenByUser: Bool
    /// The colours a selected and the playing playlist row may be drawn in, best first, when the
    /// family marks them apart from its row colour (`SkinnedSurfaceStyle.marked`); nil keeps the
    /// classic idiom (white, and `currentText`).
    let playlistMarks: PlaylistMarks?

    struct PlaylistMarks: Equatable {
        let selected: [NSColor]
        let playing: [NSColor]
    }

    init(background: NSColor, text: NSColor, currentText: NSColor,
         selectionBackground: NSColor, selectionText: NSColor,
         treeText: NSColor, treeSelection: NSColor,
         selectionTextWasChosenByUser: Bool = false,
         textWasChosenByUser: Bool = false,
         currentTextWasChosenByUser: Bool = false,
         playlistMarks: PlaylistMarks? = nil) {
        self.background = background
        self.text = text
        self.currentText = currentText
        self.selectionBackground = selectionBackground
        self.selectionText = selectionText
        self.treeText = treeText
        self.treeSelection = treeSelection
        self.selectionTextWasChosenByUser = selectionTextWasChosenByUser
        self.textWasChosenByUser = textWasChosenByUser
        self.currentTextWasChosenByUser = currentTextWasChosenByUser
        self.playlistMarks = playlistMarks
    }
}

struct SkinnedSurfaceStyle: Equatable {
    // Roles taken straight from the skin.
    let background: NSColor
    let text: NSColor
    let currentText: NSColor
    let selectionBackground: NSColor
    let selectionText: NSColor
    let treeText: NSColor
    let treeSelection: NSColor

    /// The text a *selected* row is drawn in — the skin's own choice wherever that can be read on
    /// `selectionBackground`, and only otherwise something else. See `legible(preferring:on:)`.
    let selectedText: NSColor
    /// The family's playlist row marks (`SkinnedSurfaceRoles.playlistMarks`), nil for the classic idiom.
    let playlistMarks: SkinnedSurfaceRoles.PlaylistMarks?

    // Roles derived by blending, so a partial palette still produces a coherent surface.
    /// Toolbars, tab strips, status bars — a step away from the content background.
    let barBackground: NSColor
    /// Window edges and bar separators.
    let border: NSColor
    /// Hairlines between rows and columns.
    let divider: NSColor
    /// Secondary text: counts, hints, disabled labels.
    let dimText: NSColor
    /// A button's fill while it is held down.
    let pressedFill: NSColor

    /// The metal the ground is painted in, where the skin's face is metal (`wearing`); nil: the flat `background`.
    var metalFinish: MetalFinish?

    // MARK: - Derivation

    init(roles: SkinnedSurfaceRoles) {
        background = roles.background
        // Text lands on the content background everywhere a surface draws it — rows, the server and
        // tab bars (a 10% blend away), the status line — so both text roles have to be readable
        // there. A colour theme can darken a skin's text into its own background: cPro-Bento's
        // Bafana theme resolves `wasabi.list.text.current` to 0,0,0 over a 0,9,0 list, and the
        // browser drew its source name, item count and selected tab in it, black on black.
        let text = roles.textWasChosenByUser ? roles.text
            : Self.legible(preferring: [roles.text, roles.currentText, roles.selectionText],
                           on: roles.background)
        self.text = text
        currentText = roles.currentTextWasChosenByUser ? roles.currentText
            : Self.legible(preferring: [roles.currentText, roles.selectionText, text],
                           on: roles.background)
        selectionBackground = roles.selectionBackground
        selectionText = roles.selectionText
        treeText = roles.treeText
        treeSelection = roles.treeSelection

        // Every derived role is background↔text blend, never a fixed grey: on a light skin the
        // chrome has to get *darker* than the content, on a dark one lighter, and only the skin's
        // own two ends know which way that is.
        barBackground = Self.blend(roles.background, toward: text, by: 0.10)
        border = Self.blend(roles.background, toward: text, by: 0.28)
        divider = Self.blend(roles.background, toward: text, by: 0.18)
        dimText = Self.blend(text, toward: roles.background, by: 0.40)
        pressedFill = Self.blend(roles.background, toward: roles.selectionBackground, by: 0.55)

        // A skin resolves every role from its own markup, and neither Wasabi nor a `.wms` ever checks
        // that a foreground and the background it lands on can be seen together — so a skin declaring
        // two colour families gets a mongrel pairing (Big Bento takes its highlight from
        // `studio.list.item.selected` and its row text from `wasabi.list.text.selected`, which is
        // orange under pale blue-grey). Winamp never hits this because its Media Library is a native
        // Win32 list, where the OS guarantees a legible selection. We draw the list ourselves, so the
        // guarantee has to be ours.
        //
        // Unless the user said otherwise (B146). A colour set by hand in the Skin Colors panel is a
        // deliberate choice, not a collision between two families, and the panel shows its contrast
        // against this very bar — so the guard would be overruling a number the user was just shown.
        if roles.selectionTextWasChosenByUser {
            selectedText = roles.selectionText
        } else {
            selectedText = Self.legible(preferring: [roles.currentText, roles.selectionText,
                                                     roles.text, roles.background],
                                        on: roles.selectionBackground)
        }
        playlistMarks = roles.playlistMarks
    }

    /// A selected playlist row's text: the family's pick, or white, the classic idiom, guarded
    /// against the background.
    var playlistSelectedText: NSColor {
        playlistMarks.map { Self.marked($0.selected, apartFrom: text, on: background) } ?? legibleText(.white, on: background)
    }

    /// The playing playlist row's text: the family's pick, or `currentText`.
    var playlistPlayingText: NSColor {
        playlistMarks.map { Self.marked($0.playing, apartFrom: text, on: background) } ?? currentText
    }

    // MARK: - Legibility

    /// How far a marked row's colour must be from the row colour to count as a different one.
    static let distinctFromRows: CGFloat = 1.5

    /// A marked row's colour: the first of `candidates` readable on `background`, never one within
    /// `distinctFromRows` of the `rows` colour. Without the filter `legible`'s walk can end on the row
    /// colour itself, and the marked row looks like every other. `.wal`'s `legibleCurrentRowColor`
    /// guards the same failure but drops only the exact row colour.
    static func marked(_ candidates: [NSColor], apartFrom rows: NSColor, on background: NSColor) -> NSColor {
        legible(preferring: candidates.filter { contrastRatio($0, rows) >= distinctFromRows }, on: background)
    }

    /// The contrast a foreground must clear to count as readable.
    ///
    /// WCAG's large-text bar. The corpus measurement behind this put 23 of 36 skins under **1.5:1**
    /// on a selected row — nine of them at exactly 1.00:1 — so the threshold is not what decides
    /// whether the common case is caught; it decides how much of a skin's own intent survives. 3.0
    /// keeps a deliberately low-contrast-but-readable pairing and rejects the mud.
    static let minimumContrast: CGFloat = 3.0

    /// The first candidate that can be read on `background`, else black or white — whichever of the
    /// two is further from the background.
    ///
    /// Order is the point: candidates are the skin's *own* colours, tried best-intent first, so a
    /// skin that gives us anything usable is never overridden. The black/white fallback only fires
    /// when every colour the skin named would be invisible, and it always clears the threshold — for
    /// any background, one of the two extremes is at least ~4.5:1 away.
    static func legible(preferring candidates: [NSColor], on background: NSColor,
                        threshold: CGFloat = minimumContrast) -> NSColor {
        for candidate in candidates where contrastRatio(candidate, background) >= threshold {
            return candidate
        }
        return contrastRatio(.black, background) >= contrastRatio(.white, background) ? .black : .white
    }

    /// `legible` with this style's own palette appended, for a caller that has one preferred colour
    /// and a background that is not a stored role (a composited fill, a derived bar).
    func legibleText(_ preferred: NSColor, on background: NSColor) -> NSColor {
        Self.legible(preferring: [preferred, text, currentText, selectionText, background],
                     on: background)
    }

    /// A secondary label — an inactive title, a hint — that stays *dimmer than the primary text*
    /// while still clearing the threshold.
    ///
    /// The middle steps are the point. `dimText` is a 40% blend toward the background, so on most
    /// skins it fails the guard outright; going straight from it to full-strength text would erase
    /// the active/inactive distinction across the whole corpus to fix the five skins where the
    /// inactive title is invisible. Backing the blend off in stages keeps the distinction wherever a
    /// weaker dim is still readable.
    func legibleDimText(on background: NSColor) -> NSColor {
        Self.legible(preferring: [dimText,
                                  Self.blend(text, toward: background, by: 0.25),
                                  Self.blend(text, toward: background, by: 0.12),
                                  text, currentText, selectionText],
                     on: background)
    }

    /// WCAG 2.x contrast ratio, 1.0 (identical) … 21.0 (black on white).
    static func contrastRatio(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// WCAG relative luminance. Both inputs come from a skin, so convert before reading components —
    /// `getRed` on a pattern or catalog colour traps.
    static func relativeLuminance(_ color: NSColor) -> CGFloat {
        guard let rgb = color.usingColorSpace(.deviceRGB) else { return 0 }
        func linear(_ c: CGFloat) -> CGFloat {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.redComponent)
            + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
    }

    /// A translucent colour flattened onto what is behind it, so a guard judges the colour a viewer
    /// actually sees rather than the one the fill was written with.
    static func composited(_ color: NSColor, over background: NSColor) -> NSColor {
        guard let front = color.usingColorSpace(.deviceRGB),
              let back = background.usingColorSpace(.deviceRGB) else { return background }
        let t = min(max(front.alphaComponent, 0), 1)
        return NSColor(deviceRed: back.redComponent + (front.redComponent - back.redComponent) * t,
                       green: back.greenComponent + (front.greenComponent - back.greenComponent) * t,
                       blue: back.blueComponent + (front.blueComponent - back.blueComponent) * t,
                       alpha: 1)
    }

    /// Linear RGB blend. Both inputs come from a skin, so both are converted to a known colour space
    /// first — `getRed` on a pattern or catalog colour traps otherwise.
    static func blend(_ from: NSColor, toward to: NSColor, by fraction: CGFloat) -> NSColor {
        guard let a = from.usingColorSpace(.deviceRGB), let b = to.usingColorSpace(.deviceRGB) else {
            return from
        }
        let t = min(max(fraction, 0), 1)
        return NSColor(deviceRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
                       alpha: a.alphaComponent + (b.alphaComponent - a.alphaComponent) * t)
    }

    /// The palette expressed as the `PlaylistColors` the classic views already take, so the recolour
    /// needs no new parameter threaded through drawing code that is 20k lines long in one case.
    var playlistColors: PlaylistColors {
        PlaylistColors(normalText: text,
                       currentText: currentText,
                       normalBackground: background,
                       selectedBackground: selectionBackground,
                       font: .systemFont(ofSize: 8),
                       selectedText: selectedText)
    }

    /// True when the skin's content background is dark, which is what decides whether a hosted
    /// AppKit control (a text field, a menu) should use the dark or light system appearance.
    var prefersDarkAppearance: Bool {
        guard let rgb = background.usingColorSpace(.deviceRGB) else { return true }
        let brightness = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return brightness < 0.5
    }

    // MARK: - Text

    /// The classic bitmap cell the views lay themselves out against.
    static let classicCharWidth = SkinElements.TextFont.charWidth
    static let classicCharHeight = SkinElements.TextFont.charHeight

    /// The bitmap sheet's capitals are 5px of its 6px cell.
    static let classicCapHeight: CGFloat = 5

    /// The proportional system font whose capitals are the classic glyph's height at `scale`.
    static func font(scale: CGFloat) -> NSFont {
        // Memoized: a browser frame draws dozens of strings. Keyed on the rounded scale, of which a
        // frame uses two or three.
        let key = (max(scale, 0.01) * 1000).rounded()
        if let cached = fontCache[key] { return cached }
        let probeSize: CGFloat = 100
        let capHeight = NSFont.systemFont(ofSize: probeSize).capHeight
        let target = classicCapHeight * max(scale, 0.01)
        let size = capHeight > 0 ? probeSize * target / capHeight : target * 1.4
        let font = NSFont.systemFont(ofSize: min(max(size, 1), 256))
        fontCache[key] = font
        return font
    }

    /// Main-thread only, like every other drawing path here.
    private static var fontCache: [CGFloat: NSFont] = [:]

    /// The width a caller reserves for `text`: `count` classic cells.
    static func measuredWidth(_ text: String, scale: CGFloat) -> CGFloat {
        CGFloat(text.count) * classicCharWidth * max(scale, 0.01)
    }

    /// The font `text` is actually drawn in: `font(scale:)`, shrunk only as far as it must be to
    /// stay inside its reservation.
    private static func fittedFont(_ text: String, scale: CGFloat) -> NSFont {
        var font = Self.font(scale: scale)
        let reserved = measuredWidth(text, scale: scale)
        // The system face's tracking changes with its optical size, so width is not linear in point
        // size and one proportional step can land a percent or two wide. Aiming 0.5% under the box
        // makes the next pass exit; a few converge.
        for _ in 0..<4 {
            let width = (text as NSString).size(withAttributes: [.font: font]).width
            guard width > reserved, width > 0 else { break }
            font = font.withSize(font.pointSize * reserved / width * 0.995)
        }
        return font
    }

    /// The width of the run `drawText` draws — never more than `measuredWidth`. A caller that centres
    /// or right-aligns a label lays it out by this.
    static func drawnWidth(_ text: String, scale: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return (text as NSString).size(withAttributes: [.font: fittedFont(text, scale: scale)]).width
    }

    /// Draw a run of text inside a **flipped** (top-left origin) context, the way the classic bitmap
    /// font did.
    ///
    /// `position` is the top-left of the text cell, matching `SkinRenderer.drawSkinText`, and the run
    /// is counter-flipped about its own box so it does not come out mirrored. It is drawn inside its
    /// `measuredWidth` reservation; a caller placing anything after it measures `drawnWidth`.
    static func drawText(_ text: String, at position: NSPoint, scale: CGFloat, color: NSColor,
                         in context: CGContext) {
        guard !text.isEmpty else { return }
        let cellHeight = classicCharHeight * max(scale, 0.01)
        let attributes: [NSAttributedString.Key: Any] = [.font: fittedFont(text, scale: scale),
                                                         .foregroundColor: color]
        let drawn = (text as NSString).size(withAttributes: attributes)

        context.saveGState()
        // Counter-flip about the cell's vertical centre, then centre the glyphs' own line height in
        // the cell — the system face's line is taller than the 6px bitmap cell it replaces.
        let centerY = position.y + cellHeight / 2
        context.translateBy(x: 0, y: centerY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -centerY)
        (text as NSString).draw(at: NSPoint(x: position.x, y: centerY - drawn.height / 2),
                                withAttributes: attributes)
        context.restoreGState()
    }
}

extension SkinnedSurfaceStyle {
    /// The low and high ends of a skin-following visualization gradient: `dimText` → `currentText`.
    /// The low end is the dim text rather than the background so short, quiet bars stay visible.
    /// On metal, the finish's own ramp: its text is dark on light metal, and the wells are black.
    var visualizationLow: NSColor { metalFinish?.material.spectrumLow ?? dimText }
    var visualizationHigh: NSColor { metalFinish?.material.spectrumHigh ?? currentText }

    /// A `count`-step `visualizationLow` → `visualizationHigh` ramp for the spectrum analyzer's
    /// `spectrumColors` override — the hosted counterpart of `ModernSkin.spectrumColors()`, which
    /// `Windows/Spectrum/` cannot import.
    func visualizationRamp(count: Int = 24) -> [NSColor] {
        guard count > 1 else { return [visualizationHigh] }
        return (0..<count).map { i in
            Self.blend(visualizationLow, toward: visualizationHigh, by: CGFloat(i) / CGFloat(count - 1))
        }
    }
}

extension SkinnedSurfaceStyle {
    /// The commonest opaque colour of `image` inside `rect` (image pixels, top-left), or of all of it.
    /// Bucketed at 4 bits a channel rather than averaged: an average of dark chrome and a bright
    /// display is a grey the skin never drew. Audion takes a face's colours with it, AIMP the drawn
    /// playlist's.
    static func dominantColor(of image: CGImage, in rect: CGRect? = nil) -> NSColor? {
        let source = rect.flatMap { image.cropping(to: $0) } ?? image
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .none
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        var counts: [Int: (n: Int, r: Int, g: Int, b: Int)] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 127 {
            let a = Int(pixels[i + 3])
            let r = min(255, Int(pixels[i]) * 255 / a), g = min(255, Int(pixels[i + 1]) * 255 / a)
            let b = min(255, Int(pixels[i + 2]) * 255 / a)
            let key = (r >> 4) << 8 | (g >> 4) << 4 | b >> 4
            let c = counts[key] ?? (0, 0, 0, 0)
            counts[key] = (c.n + 1, c.r + r, c.g + g, c.b + b)
        }
        // Ties go to the higher bucket key: `Dictionary` order is seeded per process, so breaking
        // them by iteration order gave a skin a different palette from one launch to the next.
        guard let top = counts.max(by: { ($0.value.n, $0.key) < ($1.value.n, $1.key) })?.value
        else { return nil }
        return NSColor(srgbRed: CGFloat(top.r) / CGFloat(top.n * 255), green: CGFloat(top.g) / CGFloat(top.n * 255),
                       blue: CGFloat(top.b) / CGFloat(top.n * 255), alpha: 1)
    }
}
