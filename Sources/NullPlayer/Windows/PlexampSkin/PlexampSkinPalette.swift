import AppKit
import Metal

/// A Plexamp skin as the window presents it: the skin, and the style NullPlayer's own windows wear beside it
/// with no cover, worked out as it loads (off the main thread, before any view holds the skin).
struct PlexampPresentedSkin {
    let skin: PlexampSkin
    let style: SkinnedSurfaceStyle
    /// What the skin draws without: files it names and doesn't bring, shaders that don't compile. It is worn all the same.
    let problems: [String]

    /// Off the main thread, as the skin loads: its shaders compiled for the window, and its window style.
    init(skin: PlexampSkin) {
        self.skin = skin
        let shaders = MTLCreateSystemDefaultDevice().map { PlexampShaderPipelines.shared.warm(skin, device: $0) } ?? []
        problems = (PlexampSkin.laterLevel(skin.json).map { [$0] } ?? []) + skin.fileProblems() + shaders
        style = PlexampSkinPalette.windowStyle(for: skin.package, settings: PlexampSkinSettingsStore(), cover: nil)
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
/// theme the window is in (Light Theme or not). Beside a cover the skin takes colours from, the windows take them too
/// (`windowStyle(for:settings:cover:)`).
/// A skin that cannot be drawn gets `neutral`. `SkinnedSurfaceStyle` runs every foreground through
/// `legible`, and the ground wears metal where the drawn player is metal (`MetalFinish`).
enum PlexampSkinPalette {
    static let neutral = SkinnedSurfaceStyle(roles: neutralRoles)

    /// The size the player is drawn at to be read: the phone shape every skin is written for first.
    static let sampleSize = CGSize(width: 390, height: 760)

    /// The style beside `cover`, with the listener's choices in the skin's settings: what the cover changes of the skin's own
    /// drawing, and not the cover itself, which is only a picture on most (Wheel's white stays white).
    ///
    /// - **ground**: the colour at the player's sides, where the cover moves it (a backdrop made of it);
    /// - **text**: as the skin now sets it;
    /// - **selection**: the most vivid colour with the cover's palette given but the cover not drawn, where that moves it.
    ///
    /// Off the main thread, on machines of its own. A skin that cannot be drawn gets `neutral`, and so does a cancelled task,
    /// whose style is worn by nobody.
    static func windowStyle(for package: PlexampSkinPackage, settings: PlexampSkinSettingsStore, cover: CGImage?) -> SkinnedSurfaceStyle {
        func draw(palette: CGImage?, picture: CGImage?) -> (image: CGImage, scene: PlexampScene)? {
            guard !Task.isCancelled, let skin = try? PlexampSkin(package: package) else { return nil }
            settings.apply(to: skin)
            return render(skin, palette: palette, picture: picture)
        }
        guard let plain = draw(palette: nil, picture: nil) else { return neutral }
        let own = roles(drawn: plain.image, scene: plain.scene)
        guard let cover, let tinted = draw(palette: cover, picture: nil), let whole = draw(palette: cover, picture: cover) else {
            return SkinnedSurfaceStyle(roles: own).wearing(face: plain.image)
        }
        let sides = self.sides(of: whole.image, without: whole.scene)
        let isMoved = differs(self.sides(of: plain.image, without: plain.scene), sides)
        let accent = color(PlexampArtPalette.compute(tinted.image).accent)
        let isAccented = differs(color(PlexampArtPalette.compute(plain.image).accent), accent)
        let worn = roles(drawn: whole.image, scene: whole.scene, ground: isMoved ? sides : own.background,
                         accent: isAccented ? accent : own.selectionBackground)
        // A ground made of the cover is no metal, however grey the cover.
        return isMoved ? SkinnedSurfaceStyle(roles: worn) : SkinnedSurfaceStyle(roles: worn).wearing(face: plain.image)
    }

    /// The frame of `skin` at the sample size, in the theme the window draws it in (`PlexampSkinHost`): Canon's paper is cream
    /// only in the light one.
    private static func render(_ skin: PlexampSkin, palette: CGImage?, picture: CGImage?) -> (image: CGImage, scene: PlexampScene)? {
        let stage = PlexampSkinStage(skin: skin)
        PlexampSkinHost.applyTheme(to: stage.machine)
        stage.machine.inputs["artCurrent"] = .bool(palette != nil)
        stage.machine.inputs["artistArtCurrent"] = .bool(palette != nil)
        stage.content.cover = picture
        stage.applyPalette(of: palette)
        guard let image = stage.frame(window: sampleSize, pixelRatio: 1), let scene = stage.lastScene else { return nil }
        return (image, scene)
    }

    /// Whether two colours are told apart at a glance, against how bright they are: a cover's tint of 0.05 is plain on
    /// Vinyl's dark felt (0.16) and nothing on Raygun's silver (0.79).
    private static func differs(_ a: NSColor?, _ b: NSColor?) -> Bool {
        guard let a = a?.usingColorSpace(.sRGB), let b = b?.usingColorSpace(.sRGB) else { return false }
        let moved = max(abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent), abs(a.blueComponent - b.blueComponent))
        return moved > max(0.02, 0.15 * max(a.brightnessComponent, b.brightnessComponent))
    }

    static func roles(drawn: CGImage, scene: PlexampScene, ground: NSColor? = nil, accent: NSColor? = nil) -> SkinnedSurfaceRoles {
        let palette = PlexampArtPalette.compute(drawn)
        let ground = ground ?? body(of: drawn) ?? color(palette.colors[0])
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
            preferring: [accent ?? color(palette.accent), SkinnedSurfaceStyle.blend(ground, toward: readable, by: 0.35)],
            on: ground, threshold: 1.3)
        return roles(background: ground, text: text, currentText: current, selection: selection)
    }

    /// The ground (see the type's comment): measured over the 47 corpus skins, it changes only the nano (white to
    /// its blue case), CD Player (its dark disc to its silver body), Discovery (its black panels to its pale
    /// console), Haight, Trinitron and Kaleido.
    static func body(of drawn: CGImage) -> NSColor? {
        let whole = SkinnedSurfaceStyle.dominantColor(of: drawn)
        guard let sides = sides(of: drawn) else { return whole }
        func chroma(_ c: NSColor) -> CGFloat {
            guard let c = c.usingColorSpace(.sRGB) else { return 0 }
            let v = [c.redComponent, c.greenComponent, c.blueComponent]
            return v.max()! - v.min()!
        }
        guard let whole, chroma(whole) > chroma(sides) + 0.1 else { return sides }
        return whole
    }

    /// The dominant colour at the player's sides, not counting the artwork the skin sets in front: an `art` node that is
    /// neither shaded, blurred nor absolutely placed (those are backdrops made of the cover).
    private static func sides(of drawn: CGImage, without foreground: PlexampScene? = nil) -> NSColor? {
        let w = drawn.width, h = drawn.height, side = Int(Double(w) * 0.06)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(drawn, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.clear(CGRect(x: side, y: 0, width: w - 2 * side, height: h))
        // The scene's frames are top-left; this context's are bottom-left.
        foreground?.visit { n in
            guard n.type == "art", n.node.properties["shader"] == nil, n.node.properties["blur"] == nil,
                  n.node.style["position"] as? String != "absolute" else { return }
            ctx.clear(CGRect(x: n.frame.minX, y: CGFloat(h) - n.frame.maxY, width: n.frame.width, height: n.frame.height))
        }
        return ctx.makeImage().flatMap { SkinnedSurfaceStyle.dominantColor(of: $0) }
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
