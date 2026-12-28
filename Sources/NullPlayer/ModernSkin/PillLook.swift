import AppKit

/// The soft "pill" look of the Original and Metal Compact Window. Every pill radius and metric lives
/// here; the renderer and the library browser ask it for values. Only a floating Compact Window passes
/// `pill` as true, so every other window keeps its own shapes.
enum PillLook {
    /// Base-space window corner radius, before `sizeMultiplier`.
    static let windowRadius: CGFloat = 20
    /// Base-space inset of the Library|Playlist footer, so the window's round corners do not cut its ends.
    static let footerInset: CGFloat = 8
    /// The thumb's diameter as a multiple of the track height, so it covers the fill's round end.
    static let thumbScale: CGFloat = 1.6

    /// The window's corner radius: the skin's own, or at least the pill radius.
    static func windowCornerRadius(for skin: ModernSkin, pill: Bool) -> CGFloat {
        let own = skin.config.window.cornerRadius ?? 0
        return pill ? max(own, windowRadius * ModernSkinElements.sizeMultiplier) : own
    }

    /// The radius that makes a rect a capsule (its short side's half).
    static func capsuleRadius(for rect: NSRect) -> CGFloat {
        min(rect.width, rect.height) / 2
    }

    /// Base-space x inset of the title-bar close button, from the window's right edge.
    static func closeButtonInset(pill: Bool) -> CGFloat {
        pill ? 20 : 14
    }

    /// Base-space width of the close button's hit area, from the window's right edge.
    static func closeButtonHitWidth(pill: Bool) -> CGFloat {
        pill ? 28 : 20
    }
}
