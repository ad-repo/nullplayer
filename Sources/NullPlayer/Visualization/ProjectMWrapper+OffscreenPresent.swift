import Foundation
import OpenGL.GL3

extension ProjectMWrapper {
    /// libprojectM 4.1 presents every frame into framebuffer 0. When the host had its own framebuffer
    /// bound (`target`, an offscreen readback's, read *before* `projectm_opengl_render_frame`, which
    /// leaves 0 bound), this copies the first `width` x `height` pixels from 0 into it and leaves it
    /// bound, so the dancer drawn after it and the readback both see the frame.
    ///
    /// ponytail: delete when libprojectM 4.2's `projectm_opengl_render_frame_fbo` is adopted; it renders
    /// into the bound target directly, so this copy goes.
    func present(into target: GLint, width: Int, height: Int) {
        guard target != 0 else { return }
        let w = GLint(width)
        let h = GLint(height)
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), 0)
        glBindFramebuffer(GLenum(GL_DRAW_FRAMEBUFFER), GLuint(target))
        glBlitFramebuffer(0, 0, w, h, 0, 0, w, h, GLbitfield(GL_COLOR_BUFFER_BIT), GLenum(GL_NEAREST))
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), GLuint(target))
    }
}
