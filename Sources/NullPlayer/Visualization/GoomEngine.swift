import AppKit
import OpenGL.GL3
import CGoomCore

/// Goom (the `goom-port` skill) as a `VisualizationEngine`: the C core renders an RGBA frame on
/// the CPU, which is uploaded and blitted, scaled to fill, into the host's bound framebuffer.
///
/// Goom is held on the chosen effect: it never picks its own, so the host's preset cycler
/// (`VisualizationPresetCycler`) and the user are the only things that change it. The exception
/// is 2k4, whose core picks its own zoom effects whatever the hold (`skills/goom-port`). Inkblot's
/// colour scheme is its own menu item, `Inkblot Colors`.
final class GoomEngine: NSObject, VisualizationEngine {
    /// Upstream's desktop canvas: half the drawable, at most this wide (`GoomWidget.cpp`).
    private static let maxRenderWidth = 1024
    private static let minRenderSide = 16
    /// Goom advances one cycle per update and its motion is tuned to upstream's 30 per second.
    private static let updateInterval = 1.0 / 30.0

    /// The held effect's index.
    static let heldEffectKey = "goom.heldEffect"
    /// Inkblot's colour scheme's index.
    static let inkSchemeKey = "goom.inkScheme"

    let displayName = "Goom"
    private(set) var isAvailable = false

    /// Guards `core` and `pcm`: audio thread, render thread and main's menu all reach them. The
    /// render thread holds it for a whole frame, so menu reads go through `settingsLock`, taken
    /// inside it (never the reverse).
    private let lock = NSLock()
    /// Guards `heldEffect` and `inkScheme`, so the menu never waits on a frame.
    private let settingsLock = NSLock()
    private var core: OpaquePointer?
    /// The effect Goom is held on, applied again to every new core (a resize makes one).
    private var heldEffect = (UserDefaults.standard.object(forKey: GoomEngine.heldEffectKey) as? Int)
        .flatMap { (0..<GoomEngine.effectCount).contains($0) ? $0 : nil } ?? 0
    /// Inkblot's colour scheme, applied again to every new core.
    private var inkScheme = (UserDefaults.standard.object(forKey: GoomEngine.inkSchemeKey) as? Int)
        .flatMap { (0..<GoomEngine.inkSchemeCount).contains($0) ? $0 : nil } ?? 0
    /// 512 left then 512 right frames, as `GoomCore_update` reads them.
    private var pcm = [Int16](repeating: 0, count: 1024)

    // Render thread only.
    private var viewport = (width: 1, height: 1)
    private var coreSize = (width: 0, height: 0)
    private var texture: GLuint = 0
    private var framebuffer: GLuint = 0
    private var lastUpdate: CFTimeInterval = 0

    init(width: Int, height: Int) {
        super.init()
        viewport = (max(1, width), max(1, height))
        glGenTextures(1, &texture)
        glGenFramebuffers(1, &framebuffer)
        isAvailable = true
    }

    /// Called on the render thread with the GL context current.
    func cleanup() {
        guard isAvailable else { return }
        isAvailable = false
        lock.withLock {
            GoomCore_destroy(core)
            core = nil
        }
        if framebuffer != 0 { glDeleteFramebuffers(1, &framebuffer); framebuffer = 0 }
        if texture != 0 { glDeleteTextures(1, &texture); texture = 0 }
    }

    // MARK: - VisualizationEngine

    func setViewportSize(width: Int, height: Int) {
        viewport = (max(1, width), max(1, height))
    }

    func addPCMMono(_ samples: [Float]) {
        lock.withLock {
            for i in 0..<512 {
                let s = i < samples.count ? Int16(max(-1, min(1, samples[i])) * 32767) : 0
                pcm[i] = s
                pcm[512 + i] = s
            }
        }
    }

    private(set) var drewLastFrame = true

    func renderFrame() {
        guard isAvailable else { return }
        let width = min(max(viewport.width / 2, 1), Self.maxRenderWidth)
        let height = max(width * viewport.height / viewport.width, 1)
        // Upstream bounds-checks with unsigned `x < screen.width - 2`: a core narrower than 2 wraps
        // that to ~4 billion, and `pointFilter` wrote ~16 GB before its buffer (a crash with a `.wmz`
        // effects pane collapsed to a few points mid-layout). Too small to show anything anyway.
        // Said so, so the host neither swaps nor casts the undrawn buffer.
        drewLastFrame = width >= Self.minRenderSide && height >= Self.minRenderSide
        guard drewLastFrame else { return }

        let now = CACurrentMediaTime()
        if coreSize != (width, height) || now - lastUpdate >= Self.updateInterval {
            lastUpdate = now
            update(width: width, height: height)
        }

        // Blit into the host's framebuffer, flipped: Goom row 0 is the top.
        var previousRead: GLint = 0
        glGetIntegerv(GLenum(GL_READ_FRAMEBUFFER_BINDING), &previousRead)
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), framebuffer)
        glFramebufferTexture2D(GLenum(GL_READ_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0),
                               GLenum(GL_TEXTURE_2D), texture, 0)
        glBlitFramebuffer(0, 0, GLint(width), GLint(height),
                          0, GLint(viewport.height), GLint(viewport.width), 0,
                          GLbitfield(GL_COLOR_BUFFER_BIT), GLenum(GL_LINEAR))
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), GLuint(previousRead))
    }

    /// Runs one Goom cycle and uploads it. A new canvas size starts a new core: upstream's
    /// `goom_set_resolution` does not resize the zoom filter's own buffers.
    private func update(width: Int, height: Int) {
        glBindTexture(GLenum(GL_TEXTURE_2D), texture)
        lock.withLock {
            if coreSize != (width, height) {
                GoomCore_destroy(core)
                core = GoomCore_create(Int32(width), Int32(height))
                coreSize = (width, height)
                if let core {
                    let (effect, scheme) = settingsLock.withLock { (heldEffect, inkScheme) }
                    GoomCore_forceEffect(core, Int32(effect))
                    GoomCore_setHold(core, 1)
                    GoomCore_setInkScheme(core, Int32(scheme))
                }
                // RGB8 storage drops Goom's alpha byte, which it leaves unset.
                glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGB8, GLsizei(width), GLsizei(height), 0,
                             GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), nil)
            }
            guard let core,
                  let frame = pcm.withUnsafeBufferPointer({ GoomCore_update(core, $0.baseAddress) }) else { return }
            glTexSubImage2D(GLenum(GL_TEXTURE_2D), 0, 0, 0, GLsizei(width), GLsizei(height),
                            GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), frame)
        }
        glBindTexture(GLenum(GL_TEXTURE_2D), 0)
    }

    // MARK: - Effects

    static let effectCount = Int(GOOM_CORE_EFFECT_COUNT)

    var presetCount: Int { Self.effectCount }
    var presetIndex: Int? { settingsLock.withLock { heldEffect } }

    func presetName(at index: Int) -> String { String(cString: GoomCore_effectName(Int32(index))) }

    func selectPreset(at index: Int, hardCut: Bool) { select { _ in index } }
    func stepPreset(forward: Bool, hardCut: Bool) { select { ($0 + (forward ? 1 : Self.effectCount - 1)) % Self.effectCount } }

    func randomPreset(hardCut: Bool) {
        select { current in
            var index = current
            while index == current { index = Int.random(in: 0..<Self.effectCount) }
            return index
        }
    }

    /// Holds the effect `pick` chooses from the held one, read and applied under one lock so the
    /// render thread cannot change it in between.
    private func select(_ pick: (_ held: Int) -> Int) {
        lock.withLock {
            let effect = settingsLock.withLock { () -> Int in
                heldEffect = pick(heldEffect)
                return heldEffect
            }
            if let core {
                GoomCore_forceEffect(core, Int32(effect))
                GoomCore_setHold(core, 1)
            }
            UserDefaults.standard.set(effect, forKey: Self.heldEffectKey)
        }
    }

    // MARK: - Menu (main thread)

    static let inkSchemeCount = Int(GOOM_CORE_INK_SCHEME_COUNT)

    /// Inkblot's colour schemes, each with a swatch of its paper, ink and line colours; only while
    /// Inkblot is the effect showing, since they colour nothing else.
    func addMenuItems(to menu: NSMenu) {
        let (effect, current) = settingsLock.withLock { (heldEffect, inkScheme) }
        guard effect == Int(GOOM_CORE_INKBLOT_EFFECT) else { return }
        let submenu = NSMenu()
        for index in 0..<Self.inkSchemeCount {
            let item = NSMenuItem(title: String(cString: GoomCore_inkSchemeName(Int32(index))),
                                  action: #selector(inkSchemeAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = index == current ? .on : .off
            item.image = Self.swatch(GoomCore_inkSchemeColors(Int32(index)))
            submenu.addItem(item)
        }
        let item = NSMenuItem(title: "Inkblot Colors", action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }

    @objc private func inkSchemeAction(_ sender: NSMenuItem) {
        lock.withLock {
            settingsLock.withLock { inkScheme = sender.tag }
            if let core { GoomCore_setInkScheme(core, Int32(sender.tag)) }
        }
        UserDefaults.standard.set(sender.tag, forKey: Self.inkSchemeKey)
    }

    /// Paper with a band of ink and a stripe of line colour across it.
    private static func swatch(_ colors: GoomCoreInkColors) -> NSImage {
        func color(_ rgb: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
                    blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
        }
        let size = NSSize(width: 28, height: 12)
        return NSImage(size: size, flipped: false) { rect in
            color(colors.paper).setFill()
            rect.fill()
            color(colors.ink).setFill()
            NSRect(x: 9, y: 0, width: 8, height: rect.height).fill()
            color(colors.line).setFill()
            NSRect(x: 20, y: 0, width: 2, height: rect.height).fill()
            NSColor.black.withAlphaComponent(0.25).setStroke()
            NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
            return true
        }
    }
}
