import AppKit
import CoreGraphics
import Foundation

/// Colour resolution: the palette and its report, the `gammagroup`/`gammaset` transform
/// applied to a declared colour, the `<gradient>` stop list, and the id-chain dereference
/// behind `resolvedColor`. Split out of `WasabiRenderer.swift`; see
/// `skills/winamp-modern-skin-guide/reference/rendering/colour.md`.
extension WasabiSceneRenderer {
    @discardableResult
    func activateTheme(_ name: String) -> Bool {
        // The coordinator switches once and notifies every subscriber, this renderer included.
        themeCoordinator.activate(name)
    }

    /// Drop only what a **user colour override** can have changed, and repaint (B146).
    ///
    /// The colour half of `themeDidChange` and nothing more: an override recolours the palette and the
    /// chrome derived from it, but it cannot touch a themed bitmap, a warped layer raster or a
    /// prescaled sprite — those come from the skin's images through its `gammaset`, which has not
    /// moved. Dropping them anyway would make every colour change pay for a full re-render of the
    /// scene's artwork, on a panel whose colour well fires continuously while the user drags.
    func paletteOverridesDidChange() {
        paletteCache = nil
        surfaceStyleCache = nil
        invalidateSceneCache()
        loadedSkin.runtime.graph.markAllDirty(.appearance)
    }

    /// Drop this renderer's themed bitmaps and repaint. Called for every renderer of the skin when
    /// any of them switches theme.
    func themeDidChange() {
        resources.invalidateTheme()
        gridBorders.removeAll()   // measured on themed art
        paletteCache = nil
        surfaceStyleCache = nil
        warpSourceCache.removeAll()
        warpedImageCache.removeAll()
        clearPrescaledCache()
        invalidateSceneCache()
        loadedSkin.runtime.graph.markAllDirty(.appearance)
    }

    /// The colours NullPlayer's own surfaces draw with inside this skin, resolved through the very
    /// same resource + gamma path the skin's own drawing uses.
    var palette: WasabiPalette {
        if let paletteCache { return paletteCache }
        // Scoped to the theme that is applied right now (B146). `paletteCache` is already dropped on a
        // theme switch, so switching re-reads that theme's own overrides with no extra plumbing.
        let overrides = WinampModernSkinState.paletteOverrides(theme: themes.activeTheme,
                                                               in: loadedSkin.configuration)
        let palette = WasabiPalette.make(overrides: overrides) { [weak self] identifier in
            self?.paletteColor(identifier)
        }
        paletteCache = palette
        return palette
    }

    /// What one link of a palette chain answers: a declared colour, or for Winamp's list tile its first pixel.
    private func paletteColor(_ identifier: String) -> NSColor? {
        identifier == WasabiPalette.listBackgroundBitmapIdentifier
            ? firstPixel(ofBitmap: identifier) : declaredSkinColor(identifier)
    }

    /// The top-left pixel of a skin bitmap in the active theme, or nil when there is none to see.
    private func firstPixel(ofBitmap identifier: String) -> NSColor? {
        guard let bitmap = resources.bitmap(identifier: identifier),
              let corner = bitmap.image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return nil }
        // Its stored bytes, like a `<color>`'s: a colour-managed read would shift them.
        let space = corner.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpaceCreateDeviceRGB()
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn, pixel[3] > 0 else { return nil }
        return NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                       blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }

    /// The colour a `<color>` resource of this id declares, resolved, or nil when the skin declares
    /// none — where `resolvedColor` would parse the id itself as a colour.
    func declaredSkinColor(_ identifier: String) -> NSColor? {
        guard let definition = loadedSkin.runtime.resources.resolvedColorDefinition(identifier: identifier),
              Self.declaredColor(of: definition) != nil else { return nil }
        return resolvedColor(identifier)
    }

    /// The chrome those same colours widen into — what NullPlayer paints where a skin expected
    /// Winamp's own artwork. Identical to the style the app's fallback windows use, so a hosted
    /// standard frame and the playlist window beside it are the same surface.
    var surfaceStyle: WinampModernSurfaceStyle {
        if let surfaceStyleCache { return surfaceStyleCache }
        let style = WinampModernSurfaceStyle(palette: palette)
        surfaceStyleCache = style
        return style
    }

    /// A line-per-link account of how `palette` resolved, for the `RENDER_PALETTE` probe.
    ///
    /// The palette is the one thing about an embedded surface that *is* observable headlessly — the
    /// harness sets no component host, so nothing is drawn into a holder, but the colours those
    /// surfaces would be painted in resolve exactly as they do in the app. Every link reports why it
    /// answered or did not (missing definition, a bitmap with no `color=`, a value that is not three
    /// numbers), plus the declared value, the gammagroup, and the RGB the gamma left behind — which
    /// is what tells "the skin never declared it" apart from "a colour theme crushed it" (BB2a).
    func paletteResolutionReport() -> [String] {
        var lines: [String] = []
        let palette = palette
        for role in WasabiPalette.Role.allCases {
            let resolved = palette.color(for: role)
            // Leading, because an override means none of the chain lines below it decided anything —
            // reading them as the answer is exactly the misreading this probe exists to prevent.
            if palette.isOverridden(role) {
                lines.append("PALETTE \(role.rawValue) OVERRIDE "
                             + "\(WinampModernSkinState.hexString(resolved)) "
                             + "(user, theme: \(themes.activeTheme))")
            }
            lines.append("PALETTE \(role.rawValue) = \(Self.describe(resolved)) "
                         + "(fallback: \(role.fallbackDescription))")
            for identifier in role.identifiers {
                lines.append("PALETTE   \(identifier): \(describeLink(identifier))")
            }
        }
        // Not roles: the pair `unfocused()` swaps in while the window is not key (#603).
        for identifier in [WasabiPalette.inactiveSelectionTextIdentifier,
                           WasabiPalette.inactiveSelectionBackgroundIdentifier] {
            lines.append("PALETTE unfocused \(identifier): \(describeLink(identifier))")
        }
        return lines
    }

    /// Why one identifier in a role's chain answered, or did not.
    private func describeLink(_ identifier: String) -> String {
        if identifier == WasabiPalette.listBackgroundBitmapIdentifier {
            return paletteColor(identifier).map { "first pixel -> \(Self.describe($0))" } ?? "no bitmap"
        }
        guard let definition = loadedSkin.runtime.resources.resolvedColorDefinition(identifier: identifier) else {
            return "undeclared"
        }
        let origin = "kind=\(definition.kind)"
            + (definition.attributes["file"].map { " file=\($0)" } ?? "")
        guard let declared = Self.declaredColor(of: definition) else {
            // A bitmap that is a real image file carries no colour, so the chain skips it.
            return "\(origin) — no declared colour, skipped"
        }
        let (literal, gammaGroup) = Self.dereference(declared,
                                                     gammaGroup: definition.attributes["gammagroup"],
                                                     resources: loadedSkin.runtime.resources)
        let reference = literal == declared ? "" : " -> \(literal)"
        let gammagroup = gammaGroup.map { " gammagroup=\($0)" } ?? ""
        return "\(origin) value=\(declared)\(reference)\(gammagroup) -> \(Self.describe(resolvedColor(identifier)))"
    }

    /// `r,g,b` in the 0…255 the skin's XML is written in, so a probe line can be compared against the
    /// skin file by eye.
    private static func describe(_ color: NSColor) -> String {
        guard let rgb = color.usingColorSpace(.deviceRGB) else { return "non-RGB" }
        return String(format: "rgb(%.0f,%.0f,%.0f)", rgb.redComponent * 255,
                      rgb.greenComponent * 255, rgb.blueComponent * 255)
    }

    /// The colour an object declares **inline**, with that object's own `gammagroup` applied.
    ///
    /// A named `<color>` resource carries its own gammagroup and `resolvedColor` already applies it;
    /// applying the object's on top would tint the same channels twice.
    func objectColor(_ raw: String, gammaGroup: String?) -> NSColor {
        if let declared = declaredSkinColor(raw) { return declared }
        let base = Self.color(raw)
        guard let gamma = themes.transform(group: gammaGroup), !gamma.isIdentity else { return base }
        let (red, green, blue) = Self.themed(red: base.redComponent, green: base.greenComponent,
                                             blue: base.blueComponent, gamma: gamma)
        return NSColor(red: red, green: green, blue: blue, alpha: base.alphaComponent)
    }

    /// One colour, 0…1 per channel, through a `<gammagroup>` — the same arithmetic the bitmap and
    /// `<color>` paths use.
    static func themed(red: CGFloat, green: CGFloat, blue: CGFloat,
                               gamma: WasabiGammaTransform) -> (CGFloat, CGFloat, CGFloat) {
        func byte(_ channel: CGFloat) -> Int { Int((max(0, min(1, channel)) * 255).rounded()) }
        let out = gamma.apply(red: byte(red), green: byte(green), blue: byte(blue))
        return (CGFloat(out.red) / 255, CGFloat(out.green) / 255, CGFloat(out.blue) / 255)
    }

    /// A row colour that can be read on the bar behind it, for the lists **this renderer** draws
    /// itself — the skin's own playlist panel and colour-theme picker.
    ///
    /// The same guarantee `WinampModernSurfaceStyle` gives NullPlayer's AppKit surfaces (B48), needed
    /// again here because these rows never pass through a style: they read `WasabiPalette` directly,
    /// and the palette resolves each role from an independent id chain with nothing checking that the
    /// pair can be seen together. Big Bento is the measured case — `selectionText` is its pale
    /// blue-grey `color.display` and `selectionBackground` its orange `color.selected.active`, 1.06:1
    /// apart, and a *current* row over that same bar is orange on orange at 1.00:1.
    ///
    /// Unselected rows are returned untouched: they land on the content background, which is a
    /// separate pairing and a separate measurement (the Playlist's is `playlistRowText`).
    func legibleRowColor(_ preferred: NSColor, selected: Bool) -> NSColor {
        guard selected else { return preferred }
        let palette = rowPalette
        // A colour the user set by hand is not a mongrel pairing — it is the answer (B146). The guard
        // rescues what a skin's author never meant to put together; overruling a deliberate pick would
        // make the Skin Colors panel preview a colour the app then refuses to draw.
        guard !palette.isUserChosen(preferred) else { return preferred }
        return WinampModernSurfaceStyle.legible(
            preferring: [preferred, palette.selectionText, palette.currentText, palette.listText,
                         palette.contentBackground],
            on: rowSelectionBackground)
    }

    /// An unselected Playlist row's text, rescued only when it is all but invisible on the plate
    /// (B476): Manutd's white list text on its white list plate drew the Playlist blank, and
    /// Gintama's navy on blue sat at 1.5:1. The 2:1 bar leaves an author's dim-but-readable rows,
    /// and every other list this renderer draws, as the skin made them.
    var playlistRowText: NSColor {
        let palette = rowPalette
        guard !palette.isUserChosen(palette.listText) else { return palette.listText }
        return WinampModernSurfaceStyle.legible(
            preferring: [palette.listText, palette.currentText, palette.selectionText],
            on: palette.contentBackground, threshold: Self.playlistRowRescueContrast)
    }

    /// Below this an unselected Playlist row is all but invisible; above it, dim-but-readable is the
    /// author's choice (Gintama's navy on blue measured 1.5:1).
    static let playlistRowRescueContrast: CGFloat = 2

    /// The bar a selected row is actually **filled** with, which is not always the one the skin
    /// named (B122).
    ///
    /// `selectionBackground` only marks a row when it can be told apart from the plate it sits on.
    /// Firefox declares `studio.list.item.selected` at `7,92,129` — the same value as its
    /// `wasabi.list.background` — so the fill paints the plate onto the plate and nothing appears.
    /// A bar derived from the skin's own two ends, the way `WinampModernSurfaceStyle` derives every
    /// other piece of chrome, is the smallest thing that gives such a skin a visible selection
    /// without inventing a colour from outside its palette. A skin whose bar already differs keeps
    /// it untouched.
    ///
    /// The threshold is deliberately far below `minimumContrast`: this asks "is anything drawn at
    /// all", not "can text be read on it".
    var rowSelectionBackground: NSColor {
        let palette = rowPalette
        // A user who set the selection background gets it, even against a plate it barely differs
        // from — B122's derived bar exists for a skin that collided with itself by accident (B146).
        if palette.isOverridden(.selectionBackground) { return palette.selectionBackground }
        let plate = palette.contentBackground
        guard WinampModernSurfaceStyle.contrastRatio(palette.selectionBackground, plate) < 1.15 else {
            return palette.selectionBackground
        }
        return WinampModernSurfaceStyle.blend(plate, toward: palette.listText, by: 0.35)
    }

    /// The palette the rows this renderer paints draw with: `palette`, or its `unfocused()` projection
    /// while the window is not key (#603). The main view's embedded AppKit surfaces draw with it too
    /// (B267); the fallback windows' style is built from `palette` itself.
    var rowPalette: WasabiPalette { isWindowActive ? palette : palette.unfocused() }

    /// The playing row's colour, which has to stay distinguishable from an ordinary row's.
    ///
    /// `legible` walks to the skin's *other* colours when the preferred one cannot be read, and on a
    /// skin whose current colour is unreadable that walk ends on `listText` — the very colour every
    /// other row is drawn in. The guard that made the row readable also made it anonymous, which is
    /// how Firefox's playlist ended up with no marker on the playing track at all. Dropping the plain
    /// colour from the candidates leaves the black/white extreme as the last resort, which always
    /// clears the threshold and can never collide with the row colour it exists to differ from.
    ///
    /// Only called when the skin actually named a current colour; a skin that named none is marked by
    /// its selection bar, as Winamp marks it.
    func legibleCurrentRowColor(on background: NSColor, plain: NSColor) -> NSColor {
        let palette = rowPalette
        if palette.isOverridden(.currentText) { return palette.currentText }
        let candidates = [palette.currentText, palette.selectionText].filter { $0 != plain }
        return WinampModernSurfaceStyle.legible(preferring: candidates, on: background)
    }

    /// The `r,g,b` a resource declares, or `nil` when it declares no colour at all.
    ///
    /// Two kinds carry one. A `<color>` obviously does — and a **generated solid bitmap**
    /// (`<bitmap file="$solid" color="8,9,10">`) does too: it *is* a colour, with the pixels
    /// synthesized from it. cPro-Bento declares `wasabi.list.background` as both, and the bitmap wins
    /// the registry, so insisting on `kind == "color"` sent the name down the literal-parsing path,
    /// where it is not three numbers and became the **white** fallback — a white slab across the tab
    /// strip and behind the SUI list surfaces of a near-black skin.
    private static func declaredColor(of definition: WalResourceDefinition) -> String? {
        if definition.kind == "color" { return definition.attributes["value"] ?? "255,255,255" }
        guard definition.kind == "bitmap",
              definition.attributes["file"]?.hasPrefix("$") == true else { return nil }
        return definition.attributes["color"]
    }

    /// Follow a `<color>` whose value names another colour resource until a literal triple is
    /// reached, carrying the first `gammagroup` seen along the chain.
    ///
    /// Bounded and cycle-guarded like the alias walk in the registry: a skin can write
    /// `value="<id>"` pointing anywhere, including at itself.
    private static func dereference(_ declared: String, gammaGroup: String?,
                                    resources: WalResourceRegistry) -> (value: String, gammaGroup: String?) {
        var value = declared
        var group = gammaGroup
        var visited: Set<String> = []
        for _ in 0..<16 {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            // A literal (`r,g,b` or `#rrggbb`) ends the walk; anything else may be an id to follow.
            if channels(of: trimmed) != nil { return (value, group) }
            guard visited.insert(trimmed.lowercased()).inserted,
                  let next = resources.resolvedColorDefinition(identifier: trimmed),
                  let nextDeclared = declaredColor(of: next), nextDeclared != value else {
                return (value, group)
            }
            value = nextDeclared
            group = group ?? next.attributes["gammagroup"]
        }
        return (value, group)
    }

    private static func color(_ raw: String) -> NSColor {
        // A skin writes an inline colour two ways. `r,g,b` is the common one; **`#rrggbb` is not
        // rare** — Big Bento Modern writes all 22 of its analyzer colours that way
        // (`colorband1="#5a5490"` … `colorband16="#bda4fc"`, plus `colorbandpeak` and `colorosc1..5`),
        // and with only the triple parsed every one of them fell through to `unparseableColor`. That
        // is white, so the skin's purple analyzer drew as white slabs wherever it appeared.
        if let hex = hexColor(raw) { return hex }
        // A bare `black` is a third way, and it means black: -MfS3- writes `color="black"` on all of
        // its ~100 texts and its analyzer over white art (its options page carries a CPU tip the
        // author plainly read), and Moonkore, Freeform_Simpsons, G2 and ZDL do the same on light
        // panels. Through `unparseableColor` every one drew white on white. `white` needs no entry:
        // the fallback already is white, the reading BLAKK's and Nebular's `color="white"` rely on.
        if raw.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("black") == .orderedSame {
            return NSColor(red: 0, green: 0, blue: 0, alpha: 1)
        }
        let values = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard values.count >= 3 else { return unparseableColor }
        return NSColor(red: max(0, min(255, values[0])) / 255,
                       green: max(0, min(255, values[1])) / 255,
                       blue: max(0, min(255, values[2])) / 255,
                       alpha: 1)
    }

    /// The 0…255 channels a **declared** colour value spells out, either as `r,g,b` or as `#rrggbb`,
    /// or `nil` for a value that is neither.
    ///
    /// Only the colour-*resource* path uses this. A `<color value="#800000">` cannot be anything but
    /// a literal — Enkera declares its whole palette that way, and every one of those roles was
    /// resolving to `unparseableColor`, i.e. white text on a white list (BB2a). The inline-attribute
    /// path in `color(_:)` keeps its own rules, where a bare token may still be a resource id.
    private static func channels(of declared: String) -> [CGFloat]? {
        if let hex = hexColor(declared), let rgb = hex.usingColorSpace(.deviceRGB) {
            return [rgb.redComponent * 255, rgb.greenComponent * 255, rgb.blueComponent * 255]
        }
        let values = declared.split(separator: ",")
            .map { CGFloat(Double($0.trimmingCharacters(in: .whitespaces)) ?? 255) }
        return values.count >= 3 ? values : nil
    }

    /// `#rrggbb` or the three-digit shorthand, or `nil` for anything that is not one. Deliberately
    /// strict: a bare `abcdef` with no `#` stays a resource identifier, which is what the caller
    /// already tried it as.
    private static func hexColor(_ raw: String) -> NSColor? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return nil }
        let digits = trimmed.dropFirst()
        guard digits.count == 3 || digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        let expanded = digits.count == 3 ? String(digits.flatMap { [$0, $0] }) : String(digits)
        guard let value = UInt32(expanded, radix: 16) else { return nil }
        return NSColor(red: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    func resolvedColor(_ raw: String) -> NSColor {
        Self.resolvedColor(raw, resources: loadedSkin.runtime.resources, themes: themes)
    }

    /// The identifier → RGB resolution, without a renderer.
    ///
    /// Split out for `ColorMgr.getColor(name)`, which the script runtime answers and which has to
    /// resolve exactly as the drawing does — same reference-following, same gammagroup, same theme —
    /// or a widget that colours itself from the skin's palette disagrees with the palette.
    static func resolvedColor(_ raw: String, resources: WalResourceRegistry,
                              themes: WasabiColorThemeCatalog) -> NSColor {
        guard let definition = resources.resolvedColorDefinition(identifier: raw),
              let declared = Self.declaredColor(of: definition) else { return Self.color(raw) }
        // A `<color>`'s value may name **another colour resource** rather than spell out a triple,
        // and Big Bento Modern writes nearly every one of its list colours that way
        // (`wasabi.list.text` = `color.display`, `wasabi.list.background` = `color.window.bg`).
        // Without following the reference the value is not three numbers, so it became
        // `unparseableColor` — white — and the whole skin's list palette came out white-on-black
        // (BB2a). The gammagroup taken is the *referring* declaration's where it has one, so the
        // channels are tinted once, by the group the id that was actually asked for names.
        let (base, gammaGroup) = Self.dereference(declared,
                                                  gammaGroup: definition.attributes["gammagroup"],
                                                  resources: resources)
        guard let values = Self.channels(of: base) else { return Self.unparseableColor }
        let gamma = themes.transform(group: gammaGroup) ?? .identity
        let (red, green, blue) = Self.themed(red: values[0] / 255, green: values[1] / 255,
                                             blue: values[2] / 255, gamma: gamma)
        return NSColor(red: red, green: green, blue: blue, alpha: 1)
    }
}
