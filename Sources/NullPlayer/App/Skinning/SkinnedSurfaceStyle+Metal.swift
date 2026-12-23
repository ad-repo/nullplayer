import AppKit

extension SkinnedSurfaceStyle {
    /// What a mark must clear where the sheen is brightest or darkest, a narrow band: at the full
    /// `minimumContrast` gunmetal and bronze leave no colour that is also apart from white rows.
    static let sheenContrast: CGFloat = 2.5

    /// The marks a metal ground offers the selected and playing rows, beside the skin's own colours.
    private static let deepBlueInk = NSColor(deviceRed: 0.04, green: 0.16, blue: 0.50, alpha: 1)
    private static let paleBlueInk = NSColor(deviceRed: 0.55, green: 0.82, blue: 1, alpha: 1)
    private static let deepRedInk = NSColor(deviceRed: 0.50, green: 0.06, blue: 0.04, alpha: 1)
    private static let amberInk = NSColor(deviceRed: 1, green: 0.78, blue: 0.30, alpha: 1)

    /// This style on a metal ground: rows in black or white, the skin's own colours marking the
    /// selected and playing ones wherever they can be read along the sheen.
    func wearing(_ finish: MetalFinish) -> SkinnedSurfaceStyle {
        let ground = finish.material.backgroundBase
        let rows = Self.legible(preferring: [], on: ground)
        // The first stop is the lit top edge, above any row.
        let sheen = finish.material.backgroundStops.dropFirst().map(\.color)
        // A mark stays on the rows' side of the ground: an unfocused window blends it toward the rows
        // (`UnfocusedSelection.text`), and from the other side that runs through the metal's own grey.
        func isLight(_ color: NSColor) -> Bool { Self.relativeLuminance(color) > Self.relativeLuminance(ground) }
        func marks(_ colors: [NSColor]) -> [NSColor] {
            colors.filter { color in
                isLight(color) == isLight(rows)
                    && Self.contrastRatio(color, ground) >= Self.minimumContrast
                    && sheen.allSatisfy { Self.contrastRatio(color, $0) >= Self.sheenContrast }
                    && Self.contrastRatio(color, rows) >= Self.distinctFromRows
            }
        }
        // A dark and a light ink each, for a skin whose own colours cannot be read on the metal.
        let selected = marks([selectionBackground, selectionText, Self.deepBlueInk, Self.paleBlueInk])
        let playing = marks([currentText, Self.deepRedInk, Self.amberInk])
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

    /// This style on `finish`, or itself where the skin's face is not metal (nil).
    func wearing(metal finish: MetalFinish?) -> SkinnedSurfaceStyle {
        finish.map(wearing) ?? self
    }

    /// This style on the metal `face` reads as (`MetalFinish.match`), or itself where it reads as none.
    func wearing(face: CGImage?, evidence: MetalFinish.Evidence = .none) -> SkinnedSurfaceStyle {
        wearing(metal: face.flatMap { MetalFinish.match(face: $0, evidence: evidence) })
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
