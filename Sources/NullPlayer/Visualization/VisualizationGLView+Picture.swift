import AppKit
import OpenGL.GL3

extension VisualizationGLView: GPUPicturedView {
    /// Render thread, context locked, after the engine drew into the back buffer. Read from there and not from a
    /// framebuffer of ours, because projectM 4.1 always draws into framebuffer 0 (`VisualizationGLView+Cast`).
    /// The frame is kept at `frameTap.maxSide`.
    func copyForTap(width: Int, height: Int) {
        guard width > 0, height > 0, let generation = frameTap.admit() else { return }
        let ratio = min(1, Double(frameTap.maxSide) / Double(min(width, height)))
        let w = max(1, Int(Double(width) * ratio)), h = max(1, Int(Double(height) * ratio))
        // Made and deleted here, so nothing is left to delete with the right context current.
        var framebuffer: GLuint = 0, colour: GLuint = 0
        glGenFramebuffers(1, &framebuffer)
        glGenRenderbuffers(1, &colour)
        let scissor = glIsEnabled(GLenum(GL_SCISSOR_TEST))
        glDisable(GLenum(GL_SCISSOR_TEST))
        defer {
            glBindFramebuffer(GLenum(GL_FRAMEBUFFER), 0)
            glDeleteRenderbuffers(1, &colour)
            glDeleteFramebuffers(1, &framebuffer)
            if scissor != 0 { glEnable(GLenum(GL_SCISSOR_TEST)) }
        }
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), colour)
        glRenderbufferStorage(GLenum(GL_RENDERBUFFER), GLenum(GL_RGBA8), GLsizei(w), GLsizei(h))
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), 0)
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), 0)
        glReadBuffer(GLenum(GL_BACK))
        glBindFramebuffer(GLenum(GL_DRAW_FRAMEBUFFER), framebuffer)
        glFramebufferRenderbuffer(GLenum(GL_DRAW_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_RENDERBUFFER), colour)
        guard glCheckFramebufferStatus(GLenum(GL_DRAW_FRAMEBUFFER)) == GLenum(GL_FRAMEBUFFER_COMPLETE) else { return }
        // Turned over on the way: GL's first row is the bottom one.
        glBlitFramebuffer(0, 0, GLint(width), GLint(height), 0, GLint(h), GLint(w), 0,
                          GLbitfield(GL_COLOR_BUFFER_BIT), GLenum(GL_LINEAR))
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), framebuffer)
        var rows = Data(count: w * h * 4)
        rows.withUnsafeMutableBytes {
            glPixelStorei(GLenum(GL_PACK_ALIGNMENT), 4)
            glReadPixels(0, 0, GLsizei(w), GLsizei(h), GLenum(GL_BGRA), GLenum(GL_UNSIGNED_INT_8_8_8_8_REV), $0.baseAddress)
            // An engine may leave any alpha behind; the view is opaque.
            for alpha in stride(from: 3, to: $0.count, by: 4) { $0[alpha] = 255 }
        }
        frameTap.store(rows, width: w, height: h, rowBytes: w * 4, generation: generation)
    }

    func frameNow(pixelWidth: Int, pixelHeight: Int) -> CGImage? {
        guard let picture = renderOffscreenImage(pixelWidth: pixelWidth, pixelHeight: pixelHeight),
              let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // The readback's first row is its bottom one.
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: 1, y: -1)
        context.draw(picture, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        return context.makeImage()
    }
}
