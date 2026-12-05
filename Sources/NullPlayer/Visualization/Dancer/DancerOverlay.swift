import ImageIO
import OpenGL.GL3
import QuartzCore

/// Draws the shared dancer (`DancerSession`) over a `VisualizationGLView`'s engine: a lit, textured
/// mesh drawn into the framebuffer the engine drew into, after a depth clear (the on-screen surface
/// and the offscreen target both have a depth buffer). One per view, because the views' GL contexts
/// are not shared. Render thread, with the view's context current and CGL-locked.
///
/// Blended (the default), the figure is lit by the visualization: the engine's frame is copied to a
/// mipmapped texture, and the figure takes its shading from the model and its color from the frame
/// around it, partly see-through, so it sits in the picture rather than on it.
///
/// Engines share their view's context and expect the state they left (`resetSharedGLState`), so
/// every piece of state this touches is put back.
final class DancerOverlay {
    private var program: GLuint = 0
    private var vao: GLuint = 0
    private var buffers = [GLuint](repeating: 0, count: 4)  // positions, normals, UVs, indices
    private var texture: GLuint = 0
    /// The engine's frame, copied before the figure is drawn, and its size.
    private var scene: GLuint = 0
    private var sceneSize = (0, 0)
    private var indexCount: GLsizei = 0
    private var generation = -1
    private var loadGeneration = -1
    private var uniforms: (scale: GLint, offset: GLint, aspect: GLint, color: GLint, size: GLint, blend: GLint,
                           paint: GLint) = (-1, -1, -1, -1, -1, -1, -1)

    /// The framebuffer the engine is about to draw into, read before it draws: an engine may leave
    /// its own bound.
    static func currentTarget() -> GLint {
        var target: GLint = 0
        glGetIntegerv(GLenum(GL_DRAW_FRAMEBUFFER_BINDING), &target)
        return target
    }

    /// Renders `engine`'s frame, then the dancer over it, in the framebuffer the engine drew into. The
    /// target is read before the engine draws, since an engine may leave its own bound.
    func render(_ engine: VisualizationEngine, width: Int, height: Int) {
        let target = Self.currentTarget()
        engine.renderFrame()
        guard engine.drewLastFrame else { return }
        draw(target: target, width: width, height: height)
    }

    private func draw(target: GLint, width: Int, height: Int) {
        guard width > 0, height > 0,
              DancerSession.shared.advance(now: CACurrentMediaTime()) else { return }
        let saved = SavedGLState()
        defer { saved.restore() }
        DancerSession.shared.withMesh { mesh in
            if mesh.loadGeneration != loadGeneration { cleanup() }  // another character
            guard setUp(mesh) else { return }
            glUseProgram(program)
            glBindVertexArray(vao)
            if mesh.generation != generation {
                glBindBuffer(GLenum(GL_ARRAY_BUFFER), buffers[0])
                glBufferSubData(GLenum(GL_ARRAY_BUFFER), 0, mesh.vertexCount * 12, mesh.positions)
                glBindBuffer(GLenum(GL_ARRAY_BUFFER), buffers[1])
                glBufferSubData(GLenum(GL_ARRAY_BUFFER), 0, mesh.vertexCount * 12, mesh.normals)
                generation = mesh.generation
            }
            glUniform1f(uniforms.scale, mesh.scale)
            glUniform3f(uniforms.offset, mesh.offset.0, mesh.offset.1, mesh.offset.2)
            glUniform1f(uniforms.aspect, Float(width) / Float(height))
            glUniform4f(uniforms.color, mesh.baseColor.0, mesh.baseColor.1, mesh.baseColor.2, mesh.baseColor.3)

            let blend = DancerSession.shared.isBlended
            glUniform2f(uniforms.size, Float(width), Float(height))
            glUniform1f(uniforms.blend, blend ? 1 : 0)
            let paint = DancerSession.shared.paint
            glUniform4f(uniforms.paint, paint ?? 0, paint ?? 0, paint ?? 0, paint == nil ? 0 : 1)
            glBindFramebuffer(GLenum(GL_FRAMEBUFFER), GLuint(target))
            glViewport(0, 0, GLsizei(width), GLsizei(height))
            if blend { copyScene(width: width, height: height) }
            glDisable(GLenum(GL_SCISSOR_TEST))
            glColorMask(GLboolean(GL_TRUE), GLboolean(GL_TRUE), GLboolean(GL_TRUE), GLboolean(GL_TRUE))
            glDepthMask(GLboolean(GL_TRUE))
            glClearDepth(1)
            glClear(GLbitfield(GL_DEPTH_BUFFER_BIT))
            glEnable(GLenum(GL_DEPTH_TEST))
            glDepthFunc(GLenum(GL_LESS))
            glDisable(GLenum(GL_BLEND))
            glDisable(GLenum(GL_CULL_FACE))
            glActiveTexture(GLenum(GL_TEXTURE0))
            glBindTexture(GLenum(GL_TEXTURE_2D), texture)
            glDrawElements(GLenum(GL_TRIANGLES), indexCount, GLenum(GL_UNSIGNED_INT), nil)
        }
    }

    /// The engine's frame into `scene` (unit 1), with mipmaps: the figure samples a blurred level
    /// for the light around it. The target is bound for reading; nothing here is multisampled.
    private func copyScene(width: Int, height: Int) {
        glActiveTexture(GLenum(GL_TEXTURE1))
        if scene == 0 { glGenTextures(1, &scene) }
        glBindTexture(GLenum(GL_TEXTURE_2D), scene)
        if sceneSize != (width, height) {
            glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA8, GLsizei(width), GLsizei(height), 0,
                         GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), nil)
            glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MIN_FILTER), GL_LINEAR_MIPMAP_LINEAR)
            glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MAG_FILTER), GL_LINEAR)
            glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_S), GL_CLAMP_TO_EDGE)
            glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_T), GL_CLAMP_TO_EDGE)
            sceneSize = (width, height)
        }
        glCopyTexSubImage2D(GLenum(GL_TEXTURE_2D), 0, 0, 0, 0, 0, GLsizei(width), GLsizei(height))
        glGenerateMipmap(GLenum(GL_TEXTURE_2D))
        glActiveTexture(GLenum(GL_TEXTURE0))
    }

    /// Creates the program, buffers and texture on first use. False when the program does not link.
    private func setUp(_ mesh: DancerMesh) -> Bool {
        if program != 0 { return true }
        guard let prog = GLProgram.make(vertex: Self.vertexShader, fragment: Self.fragmentShader,
                                        label: "DancerOverlay") else { return false }
        program = prog
        uniforms = (glGetUniformLocation(prog, "uScale"), glGetUniformLocation(prog, "uOffset"),
                    glGetUniformLocation(prog, "uAspect"), glGetUniformLocation(prog, "uColor"),
                    glGetUniformLocation(prog, "uSize"), glGetUniformLocation(prog, "uBlend"),
                    glGetUniformLocation(prog, "uPaint"))
        glUseProgram(prog)
        glUniform1i(glGetUniformLocation(prog, "uTex"), 0)
        glUniform1i(glGetUniformLocation(prog, "uScene"), 1)

        glGenVertexArrays(1, &vao)
        glBindVertexArray(vao)
        glGenBuffers(GLsizei(buffers.count), &buffers)
        let attributes: [(name: String, data: UnsafePointer<Float>, size: Int, usage: Int32)] = [
            ("aPos", mesh.positions, 3, GL_DYNAMIC_DRAW), ("aNrm", mesh.normals, 3, GL_DYNAMIC_DRAW),
            ("aUV", mesh.uvs, 2, GL_STATIC_DRAW),
        ]
        for (i, attribute) in attributes.enumerated() {
            glBindBuffer(GLenum(GL_ARRAY_BUFFER), buffers[i])
            glBufferData(GLenum(GL_ARRAY_BUFFER), mesh.vertexCount * attribute.size * 4, attribute.data,
                         GLenum(attribute.usage))
            let location = GLuint(glGetAttribLocation(prog, attribute.name))
            glEnableVertexAttribArray(location)
            glVertexAttribPointer(location, GLint(attribute.size), GLenum(GL_FLOAT), GLboolean(GL_FALSE), 0, nil)
        }
        glBindBuffer(GLenum(GL_ELEMENT_ARRAY_BUFFER), buffers[3])
        glBufferData(GLenum(GL_ELEMENT_ARRAY_BUFFER), mesh.indexCount * 4, mesh.indices, GLenum(GL_STATIC_DRAW))
        indexCount = GLsizei(mesh.indexCount)
        generation = mesh.generation
        loadGeneration = mesh.loadGeneration

        glGenTextures(1, &texture)
        glBindTexture(GLenum(GL_TEXTURE_2D), texture)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MIN_FILTER), GL_LINEAR)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MAG_FILTER), GL_LINEAR)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_S), GL_REPEAT)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_T), GL_REPEAT)
        var (pixels, w, h) = Self.decode(mesh.texture) ?? ([255, 255, 255, 255], 1, 1)
        glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA8, GLsizei(w), GLsizei(h), 0,
                     GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), &pixels)
        return true
    }

    /// RGBA8 pixels, top row first: glTF's UV origin is the image's top-left, so no flip.
    private static func decode(_ bytes: UnsafeRawBufferPointer?) -> ([UInt8], Int, Int)? {
        guard let bytes, let base = bytes.baseAddress,
              let source = CGImageSourceCreateWithData(Data(bytes: base, count: bytes.count) as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? (pixels, w, h) : nil
    }

    /// With the view's context current (`VisualizationGLView.cleanupOpenGL`).
    func cleanup() {
        if program != 0 { glDeleteProgram(program); program = 0 }
        if vao != 0 { glDeleteVertexArrays(1, &vao); vao = 0 }
        if buffers[0] != 0 { glDeleteBuffers(GLsizei(buffers.count), &buffers); buffers = [0, 0, 0, 0] }
        if texture != 0 { glDeleteTextures(1, &texture); texture = 0 }
        if scene != 0 { glDeleteTextures(1, &scene); scene = 0; sceneSize = (0, 0) }
        generation = -1
    }

    // The figure stands in SURI's placement units, where the view's height spans y in [-1, 1];
    // x is divided by the aspect, and z (towards the viewer) kept well inside the depth range.
    private static let vertexShader = """
    #version 150
    in vec3 aPos;
    in vec3 aNrm;
    in vec2 aUV;
    uniform float uScale;
    uniform vec3 uOffset;
    uniform float uAspect;
    out vec3 vNrm;
    out vec2 vUV;
    void main() {
        vec3 p = aPos * uScale + uOffset;
        gl_Position = vec4(p.x / uAspect, p.y, -p.z * 0.25, 1.0);
        vNrm = aNrm;
        vUV = aUV;
    }
    """

    // Lambert with ambient, under a light above and to the left of the viewer. Blended, the figure
    // is a dark shape lit from behind by the visualization: the color is the frame's around the
    // pixel (a blurred mip level, plus the frame's average so a black patch still lights it), at
    // full brightness and saturated; the model's shading keeps limbs readable against the body (a
    // darker figure hid every arm move in front of it), a rim lights the silhouette, and 20% of the
    // frame shows through.
    private static let fragmentShader = """
    #version 150
    in vec3 vNrm;
    in vec2 vUV;
    uniform sampler2D uTex;
    uniform sampler2D uScene;
    uniform vec4 uColor;
    uniform vec2 uSize;
    uniform float uBlend;
    uniform vec4 uPaint;  // a = 1: the whole figure in rgb, keeping the texture's cut-outs
    out vec4 fragColor;
    void main() {
        vec3 n = normalize(vNrm);
        float lambert = max(dot(n, normalize(vec3(-0.4, 0.6, 0.7))), 0.0);
        vec4 base = uColor * texture(uTex, vUV);
        if (base.a < 0.5) discard;  // cut-out cards (hair, eyelashes)
        base.rgb = mix(base.rgb, uPaint.rgb, uPaint.a);
        vec3 lit = base.rgb * (0.45 + 0.7 * lambert);
        if (uBlend < 0.5) { fragColor = vec4(lit, 1.0); return; }
        vec2 st = gl_FragCoord.xy / uSize;
        vec3 around = textureLod(uScene, st, 5.0).rgb + 0.5 * textureLod(uScene, vec2(0.5), 12.0).rgb;
        vec3 hue = around / max(max(around.r, max(around.g, around.b)), 0.05);
        hue = clamp(mix(vec3(dot(hue, vec3(0.333))), hue, 1.8), 0.0, 1.0);
        float shade = dot(lit, vec3(0.299, 0.587, 0.114));
        float rim = pow(1.0 - abs(n.z), 2.5);
        vec3 figure = hue * (0.06 + 0.75 * shade + 0.8 * rim);
        fragColor = vec4(mix(figure, texture(uScene, st).rgb, 0.2), 1.0);
    }
    """
}

/// The GL state `DancerOverlay` changes, read before it draws and put back after.
private struct SavedGLState {
    private let drawFramebuffer: GLint
    private let readFramebuffer: GLint
    private let program: GLint
    private let vertexArray: GLint
    private let arrayBuffer: GLint
    private let activeUnit: GLint
    private let unit0Texture: GLint
    private let unit1Texture: GLint  // the scene copy's unit (`DancerOverlay.copyScene`)
    private let depthFunc: GLint
    private let viewport: [GLint]
    private let colorMask: [GLboolean]
    private let depthMask: GLboolean
    private let clearDepth: GLdouble
    private let enabled: [(GLenum, GLboolean)]

    init() {
        drawFramebuffer = Self.integer(GLenum(GL_DRAW_FRAMEBUFFER_BINDING))
        readFramebuffer = Self.integer(GLenum(GL_READ_FRAMEBUFFER_BINDING))
        program = Self.integer(GLenum(GL_CURRENT_PROGRAM))
        vertexArray = Self.integer(GLenum(GL_VERTEX_ARRAY_BINDING))
        arrayBuffer = Self.integer(GLenum(GL_ARRAY_BUFFER_BINDING))
        activeUnit = Self.integer(GLenum(GL_ACTIVE_TEXTURE))
        depthFunc = Self.integer(GLenum(GL_DEPTH_FUNC))
        glActiveTexture(GLenum(GL_TEXTURE1))
        unit1Texture = Self.integer(GLenum(GL_TEXTURE_BINDING_2D))
        glActiveTexture(GLenum(GL_TEXTURE0))
        unit0Texture = Self.integer(GLenum(GL_TEXTURE_BINDING_2D))
        viewport = Self.integers(GLenum(GL_VIEWPORT), count: 4)
        var mask = [GLboolean](repeating: 0, count: 4)
        glGetBooleanv(GLenum(GL_COLOR_WRITEMASK), &mask)
        colorMask = mask
        var depthWrite: GLboolean = 0
        glGetBooleanv(GLenum(GL_DEPTH_WRITEMASK), &depthWrite)
        depthMask = depthWrite
        var depth: GLdouble = 1
        glGetDoublev(GLenum(GL_DEPTH_CLEAR_VALUE), &depth)
        clearDepth = depth
        enabled = [GL_SCISSOR_TEST, GL_DEPTH_TEST, GL_BLEND, GL_CULL_FACE].map { (GLenum($0), glIsEnabled(GLenum($0))) }
    }

    private static func integer(_ pname: GLenum) -> GLint {
        var value: GLint = 0
        glGetIntegerv(pname, &value)
        return value
    }

    private static func integers(_ pname: GLenum, count: Int) -> [GLint] {
        var values = [GLint](repeating: 0, count: count)
        glGetIntegerv(pname, &values)
        return values
    }

    func restore() {
        glBindFramebuffer(GLenum(GL_DRAW_FRAMEBUFFER), GLuint(drawFramebuffer))
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), GLuint(readFramebuffer))
        glUseProgram(GLuint(program))
        glBindVertexArray(GLuint(vertexArray))
        glBindBuffer(GLenum(GL_ARRAY_BUFFER), GLuint(arrayBuffer))
        glActiveTexture(GLenum(GL_TEXTURE1))
        glBindTexture(GLenum(GL_TEXTURE_2D), GLuint(unit1Texture))
        glActiveTexture(GLenum(GL_TEXTURE0))
        glBindTexture(GLenum(GL_TEXTURE_2D), GLuint(unit0Texture))
        glActiveTexture(GLenum(activeUnit))
        glDepthFunc(GLenum(depthFunc))
        glViewport(viewport[0], viewport[1], viewport[2], viewport[3])
        glColorMask(colorMask[0], colorMask[1], colorMask[2], colorMask[3])
        glDepthMask(depthMask)
        glClearDepth(clearDepth)
        for (capability, on) in enabled {
            if on == GLboolean(GL_TRUE) { glEnable(capability) } else { glDisable(capability) }
        }
    }
}
