import AppKit
import OpenGL.GL3

/// What the render thread does with one frame: draw it at this pixel size, or skip it while a
/// software surface change waits for main.
enum FrameTarget {
    case skip
    case draw(width: Int, height: Int)
}

/// Drawing without a GPU. A macOS guest in VMware and most other virtual machines has no
/// accelerated renderer, so the accelerated pixel format does not exist there and the view used to
/// fail to create, leaving a black window. Apple's software renderer offers the same GL 4.1 core
/// profile on the CPU, where the cost is the pixels drawn.
extension VisualizationGLView {
    /// Hidden default for testing the software path on a Mac with a GPU.
    static let forceSoftwareRendererKey = "viz.forceSoftwareRenderer"

    /// The accelerated pixel format, or the software renderer's when the machine has no GPU.
    static func makePixelFormat() -> (format: NSOpenGLPixelFormat, isSoftware: Bool)? {
        // projectM requires OpenGL 3.3+ core (the 3.2 core profile gives 4.1) and a stencil buffer.
        let surface: [NSOpenGLPixelFormatAttribute] = [
            UInt32(NSOpenGLPFADoubleBuffer),
            UInt32(NSOpenGLPFAColorSize), 24,
            UInt32(NSOpenGLPFAAlphaSize), 8,
            UInt32(NSOpenGLPFADepthSize), 24,
            UInt32(NSOpenGLPFAStencilSize), 8,
            UInt32(NSOpenGLPFAOpenGLProfile), UInt32(NSOpenGLProfileVersion3_2Core),
            0
        ]
        if !UserDefaults.standard.bool(forKey: forceSoftwareRendererKey),
           let format = NSOpenGLPixelFormat(attributes: [UInt32(NSOpenGLPFAAccelerated)] + surface) {
            return (format, false)
        }
        let software = [UInt32(NSOpenGLPFARendererID), UInt32(kCGLRendererGenericFloatID)]
        return NSOpenGLPixelFormat(attributes: software + surface).map { ($0, true) }
    }

    /// Render thread, the only one that touches the pacer. True when software pacing rests this tick.
    func softwareRestsFrame() -> Bool {
        isSoftwareRendered && !softwarePacer.shouldDraw(at: CACurrentMediaTime())
    }

    /// Render thread, `engineLock` and the CGL lock held. Pins the surface to what this frame draws at:
    /// a cast's size, or software drawing's. Software waits for main to apply a size change first.
    func frameTarget(encoder: VisualizationCastEncoder?, backing: (width: Int, height: Int),
                     on cgl: CGLContextObj) -> FrameTarget {
        let cast = encoder.map { (width: $0.quality.width, height: $0.quality.height) }
        guard isSoftwareRendered else {
            pinSurfaceSize(cast, on: cgl)
            return .draw(width: cast?.width ?? backing.width, height: cast?.height ?? backing.height)
        }
        let size = cast ?? softwarePacer.surfaceSize(width: backing.width, height: backing.height)
        if softwareSurfaceMatches(size, on: cgl) { return .draw(width: size.width, height: size.height) }
        requestSoftwareSurface(size)
        return .skip
    }

    /// Render thread, after a software frame was drawn. Counts its time for the pacer; `glFinish`
    /// makes that time the render, not the swap's vsync wait.
    func finishSoftwareFrame(since start: Double) {
        glFinish()
        let level = softwarePacer.level
        softwarePacer.drew(from: start, to: CACurrentMediaTime())
        if softwarePacer.level != level {
            NSLog("VisualizationGLView: %@ is slow in software; drawing smaller", currentEngineType.displayName)
        }
    }

    /// Render thread, CGL lock held. True when the surface's backing already has this size.
    func softwareSurfaceMatches(_ size: (width: Int, height: Int), on cgl: CGLContextObj) -> Bool {
        Self.pinnedSurfaceSize(of: cgl) == [GLint(size.width), GLint(size.height)]
    }

    /// Render thread, `engineLock` held. Queues the size change on main: the software renderer keeps
    /// the old surface until `NSOpenGLContext.update()`, a main-thread call. Only the first request
    /// queues a block; later ones just replace the size it applies.
    func requestSoftwareSurface(_ size: (width: Int, height: Int)) {
        let queued = pendingSoftwareSurface != nil
        pendingSoftwareSurface = size
        guard !queued else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.engineLock.withLock {
                let size = self.pendingSoftwareSurface
                self.pendingSoftwareSurface = nil
                guard let size, let context = self.openGLContext, let cgl = context.cglContextObj else { return }
                CGLLockContext(cgl)
                let stale = !self.softwareSurfaceMatches(size, on: cgl)
                if stale { self.pinSurfaceSize(size, on: cgl) }
                CGLUnlockContext(cgl)
                if stale { context.update() }
            }
        }
    }

    private static func pinnedSurfaceSize(of cgl: CGLContextObj) -> [GLint]? {
        var enabled: GLint = 0, size: [GLint] = [0, 0]
        CGLIsEnabled(cgl, kCGLCESurfaceBackingSize, &enabled)
        CGLGetParameter(cgl, kCGLCPSurfaceBackingSize, &size)
        return enabled != 0 ? size : nil
    }

    /// Pixels per point for an offscreen frame: one on the software renderer, which costs per pixel.
    func offscreenScale(in window: NSWindow?) -> CGFloat {
        isSoftwareRendered ? 1 : (window?.backingScaleFactor ?? 2)
    }

    /// Says why the window is black when the chosen engine cannot be drawn in software.
    func updateGPURequiredNote() {
        guard isSoftwareRendered else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            gpuNote?.removeFromSuperview()
            guard currentEngineType.needsGPU else { return }
            let label = GLViewNoteLabel()
            label.stringValue = "\(currentEngineType.displayName) needs a graphics processor, and this Mac "
                + "or virtual machine has none.\nRight-click to choose another visualization engine."
            addNote(label, top: true)
            gpuNote = label
        }
    }
}
