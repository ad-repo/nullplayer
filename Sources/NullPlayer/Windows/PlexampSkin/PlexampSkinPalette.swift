import AppKit
import Metal

/// A Plexamp skin as the window presents it: the skin, and the style NullPlayer's own windows wear
/// beside it, worked out as it loads (off the main thread, before any view holds the skin).
struct PlexampPresentedSkin {
    let skin: PlexampSkin
    let style: SkinnedSurfaceStyle
    /// What the skin draws without: files it names and doesn't bring, shaders that don't compile. It is worn all the same.
    let problems: [String]

    /// Off the main thread, as the skin loads: its shaders compiled for the window, and its window style.
    init(skin: PlexampSkin) {
        self.skin = skin
        let shaders = MTLCreateSystemDefaultDevice().map { PlexampShaderPipelines.shared.warm(skin, device: $0) } ?? []
        problems = skin.fileProblems() + shaders
        style = PlexampSkinPalette.windowStyle(for: skin)
    }
}

/// The colours NullPlayer's own windows wear beside a Plexamp skin. A skin declares no palette, so
/// they are read from the player it draws, as Audion's are from its drawn face:
///
/// - **ground**: the player's body, the dominant colour at its sides (a flat screen inside a shaded case, the
///   nano's white in its blue, outvotes the case over the whole frame), unless the whole frame's is clearly more
///   vivid (a coloured device on a dark backdrop, GBA SP);
/// - **text / current text**: the colour most of its words are set in, and its largest text's (the title);
/// - **selection**: its most vivid colour (its accent), kept apart from the ground.
///
/// The frame is drawn once at a phone's size with no track, so the cover adds nothing of its own, in the
/// theme the window is in (Light Theme or not).
/// A skin that cannot be drawn gets `neutral`. `SkinnedSurfaceStyle` runs every foreground through
/// `legible`, and the ground wears metal where the drawn player is metal (`MetalFinish`).
enum PlexampSkinPalette {
    static let neutral = SkinnedSurfaceStyle(roles: neutralRoles)

    /// The size the player is drawn at to be read: the phone shape every skin is written for first.
    static let sampleSize = CGSize(width: 390, height: 760)

    static func windowStyle(for skin: PlexampSkin) -> SkinnedSurfaceStyle {
        let stage = PlexampSkinStage(skin: skin)
        // In the theme the window draws it in (`PlexampSkinHost`): Canon's paper is cream only in the light one.
        PlexampSkinHost.applyTheme(to: stage.machine)
        guard let drawn = stage.frame(window: sampleSize, pixelRatio: 1), let scene = stage.lastScene else { return neutral }
        return SkinnedSurfaceStyle(roles: roles(drawn: drawn, scene: scene)).wearing(face: drawn)
    }

    static func roles(drawn: CGImage, scene: PlexampScene) -> SkinnedSurfaceRoles {
        let palette = PlexampArtPalette.compute(drawn)
        let ground = body(of: drawn) ?? color(palette.colors[0])
        var area: [UInt32: CGFloat] = [:]
        var largest: (size: Double, color: UInt32)?
        scene.visit { n in
            guard n.type == "text", !n.textWords.isEmpty, n.textColor >> 24 > 0x40 else { return }
            area[n.textColor, default: 0] += n.frame.width * n.frame.height
            if n.textStyle.size > largest?.size ?? 0 { largest = (n.textStyle.size, n.textColor) }
        }
        let text = area.max { $0.value < $1.value }.map { color($0.key) } ?? neutralRoles.text
        let current = largest.map { color($0.color) } ?? text
        let readable = SkinnedSurfaceStyle.legible(preferring: [current, text], on: ground)
        let selection = SkinnedSurfaceStyle.legible(
            preferring: [color(palette.accent), SkinnedSurfaceStyle.blend(ground, toward: readable, by: 0.35)],
            on: ground, threshold: 1.3)
        return roles(background: ground, text: text, currentText: current, selection: selection)
    }

    /// The ground (see the type's comment): measured over the 47 corpus skins, it changes only the nano (white to
    /// its blue case), CD Player (its dark disc to its silver body), Discovery (its black panels to its pale
    /// console), Haight, Trinitron and Kaleido.
    static func body(of drawn: CGImage) -> NSColor? {
        let whole = SkinnedSurfaceStyle.dominantColor(of: drawn)
        let w = drawn.width, h = drawn.height, side = Int(Double(w) * 0.06)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return whole }
        ctx.draw(drawn, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.clear(CGRect(x: side, y: 0, width: w - 2 * side, height: h))
        guard let sides = ctx.makeImage().flatMap({ SkinnedSurfaceStyle.dominantColor(of: $0) }) else { return whole }
        func chroma(_ c: NSColor) -> CGFloat {
            guard let c = c.usingColorSpace(.sRGB) else { return 0 }
            let v = [c.redComponent, c.greenComponent, c.blueComponent]
            return v.max()! - v.min()!
        }
        guard let whole, chroma(whole) > chroma(sides) + 0.1 else { return sides }
        return whole
    }

    private static func color(_ c: UInt32) -> NSColor {
        let v = PlexampColor.channels(c)
        return NSColor(srgbRed: v.x, green: v.y, blue: v.z, alpha: 1)
    }

    private static let neutralRoles = roles(
        background: NSColor(calibratedWhite: 0.1, alpha: 1), text: NSColor(calibratedWhite: 0.8, alpha: 1),
        currentText: .white, selection: NSColor(calibratedRed: 0.24, green: 0.38, blue: 0.62, alpha: 1))

    private static func roles(background: NSColor, text: NSColor, currentText: NSColor,
                              selection: NSColor) -> SkinnedSurfaceRoles {
        SkinnedSurfaceRoles(background: background, text: text, currentText: currentText,
                            selectionBackground: selection, selectionText: currentText,
                            treeText: text, treeSelection: selection)
    }
}
