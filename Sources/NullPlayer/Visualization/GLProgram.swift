import Foundation
import OpenGL.GL3

/// Compiles and links a GLSL program for the GL engines that draw with their own shaders
/// (Geiss, NullPlayer-Fractal, NullPlayer-Fluid). Failures are logged under `label` and return nil.
/// Also the full-screen triangle and the texture-binding helper those engines share.
enum GLProgram {
    /// A full-screen triangle from `gl_VertexID`; drawn with an empty VAO.
    static let fullScreenVertex = """
    #version 330 core
    void main() {
        vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
        gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
    }
    """

    /// Binds `texture` to `unit` and points the sampler `name` at that unit.
    static func bind(_ texture: GLuint, unit: Int32, to name: String, in program: GLuint) {
        glActiveTexture(GLenum(GL_TEXTURE0 + unit))
        glBindTexture(GLenum(GL_TEXTURE_2D), texture)
        glUniform1i(glGetUniformLocation(program, name), unit)
    }

    static func make(vertex: String, fragment: String, label: String) -> GLuint? {
        guard let vs = compile(GLenum(GL_VERTEX_SHADER), vertex, label: label) else { return nil }
        guard let fs = compile(GLenum(GL_FRAGMENT_SHADER), fragment, label: label) else {
            glDeleteShader(vs)
            return nil
        }
        let prog = glCreateProgram()
        glAttachShader(prog, vs)
        glAttachShader(prog, fs)
        glLinkProgram(prog)
        glDeleteShader(vs)
        glDeleteShader(fs)
        var status: GLint = 0
        glGetProgramiv(prog, GLenum(GL_LINK_STATUS), &status)
        guard status == GL_FALSE else { return prog }
        var logLen: GLint = 0
        glGetProgramiv(prog, GLenum(GL_INFO_LOG_LENGTH), &logLen)
        var log = [GLchar](repeating: 0, count: Int(max(logLen, 1)))
        glGetProgramInfoLog(prog, GLsizei(log.count), nil, &log)
        NSLog("%@: program link failed: %@", label, String(cString: log))
        glDeleteProgram(prog)
        return nil
    }

    private static func compile(_ type: GLenum, _ source: String, label: String) -> GLuint? {
        let shader = glCreateShader(type)
        guard shader != 0 else { return nil }
        source.withCString { cString in
            var pointer: UnsafePointer<GLchar>? = cString
            var length = GLint(strlen(cString))
            glShaderSource(shader, 1, &pointer, &length)
        }
        glCompileShader(shader)
        var status: GLint = 0
        glGetShaderiv(shader, GLenum(GL_COMPILE_STATUS), &status)
        guard status == GL_FALSE else { return shader }
        var logLen: GLint = 0
        glGetShaderiv(shader, GLenum(GL_INFO_LOG_LENGTH), &logLen)
        var log = [GLchar](repeating: 0, count: Int(max(logLen, 1)))
        glGetShaderInfoLog(shader, GLsizei(log.count), nil, &log)
        NSLog("%@: shader compile failed: %@", label, String(cString: log))
        glDeleteShader(shader)
        return nil
    }
}
