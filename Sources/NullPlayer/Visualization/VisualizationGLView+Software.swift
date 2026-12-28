import AppKit
import OpenGL.GL3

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

    /// Render thread, `engineLock` held, CGL lock not. True when the surface already has this size;
    /// otherwise asks main to change it, and the caller skips the frame. The software renderer keeps
    /// the old surface until `NSOpenGLContext.update()` (`CGLUpdateContext` is not enough), a
    /// main-thread call, so both happen there under `engineLock`: no frame is drawn between them.
    func softwareSurfaceIsReady(_ size: (width: Int, height: Int), on cgl: CGLContextObj) -> Bool {
        if Self.pinnedSurfaceSize(of: cgl) == [GLint(size.width), GLint(size.height)] { return true }
        DispatchQueue.main.async { [weak self] in
            guard let self, let context = openGLContext, let cgl = context.cglContextObj else { return }
            engineLock.withLock {
                guard Self.pinnedSurfaceSize(of: cgl) != [GLint(size.width), GLint(size.height)] else { return }
                self.pinSurfaceSize(size, on: cgl)
                context.update()
            }
        }
        return false
    }

    private static func pinnedSurfaceSize(of cgl: CGLContextObj) -> [GLint]? {
        var enabled: GLint = 0, size: [GLint] = [0, 0]
        CGLIsEnabled(cgl, kCGLCESurfaceBackingSize, &enabled)
        CGLGetParameter(cgl, kCGLCPSurfaceBackingSize, &size)
        return enabled != 0 ? size : nil
    }

    /// Says why the window is black when the chosen engine cannot be drawn in software.
    func updateGPURequiredNote() {
        guard isSoftwareRendered else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            subviews.filter { $0 is GPURequiredLabel }.forEach { $0.removeFromSuperview() }
            guard currentEngineType.needsGPU else { return }
            let label = GPURequiredLabel()
            label.stringValue = "\(currentEngineType.displayName) needs a graphics processor, and this Mac "
                + "or virtual machine has none.\nRight-click to choose another visualization engine."
            addNote(label)
        }
    }
}

private final class GPURequiredLabel: GLViewNoteLabel {}
