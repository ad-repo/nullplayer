import AppKit
import OpenGL.GL3

/// NullPlayer-Fluid (the `fluid-vis` skill): an acrylic pour that the music pours and tilts, drawn
/// as GLSL passes on the host's GL thread.
/// - The flow is solved on a grid 128 texels on its short side.
/// - The paint it carries is at the viewport's size, at most 1024 on the short side.
/// - The present pass shades the paint as plastic, mercury or aluminum (`FluidFinish`) into whatever
///   framebuffer the host had bound.
///
/// Audio: aubio's beats, paced through a `BeatFeed`, and eight bands of the host spectrum
/// (`consumesHostSpectrum`). `FluidDirector` turns them into pours and a tilt.
///
/// The presets are the palettes (`FluidEngine+Settings.swift`). The custom colours, the finish and
/// the intensity are shared by every Fluid view.
final class FluidEngine: NSObject, VisualizationEngine {
    static let paletteKey = "fluid.palette"
    /// The Custom palette's colours, base coat first: sRGB components, three per colour.
    static let customColorsKey = "fluid.customColors"
    static let finishKey = "fluid.finish"
    static let intensityKey = "fluid.intensity"
    /// Posted on main when the custom colours, the finish or the intensity change, so every view
    /// follows, and when a view's palette changes, so the settings panel does.
    static let settingsChanged = Notification.Name("FluidEngineSettingsChanged")
    /// Posted on main by a preferences reset, before `settingsChanged`: every view goes back to the
    /// saved palette (the reset has cleared it, so the first preset).
    static let resetNotification = Notification.Name("FluidEngineReset")
    private static let audioConsumerID = "fluidEngine"
    private static let simShortSide = 128
    private static let maxPaintShortSide = 1024
    /// A physics step's length (stretching by up to `stepTolerance`), and how many of them one frame
    /// may take (a stall drops the rest).
    private static let maxStep = 1.0 / 60
    private static let maxSteps = 8
    /// How far past `maxStep` one step stretches, so a 60fps frame that runs a little long is still
    /// one step, not two.
    private static let stepTolerance = 0.25
    /// The most texels in one target: a very long, thin viewport gets a shorter long side.
    private static let maxTexels = 1 << 22
    private static let pressureIterations = 20
    /// The paint's viscosity: how fast the flow dies once a pour stops pushing.
    private static let viscosity: Float = 1.5
    private static let curl: Float = 2
    /// How fast fresh paint's thickness levels out, per second.
    private static let levelling: Float = 0.08
    /// The divergence source's radius, as a multiple of the pour's disc.
    private static let sourceSpread: Float = 1.5

    let displayName = "NullPlayer-Fluid"
    private(set) var isAvailable = false

    /// Guards `palette`, `customColors`, `finish`, `intensity` and `spectrum`: main (presets, menu),
    /// the audio thread (spectrum) and the render thread all reach them.
    let lock = NSLock()
    var palette = FluidEngine.savedPalette
    var customColors = FluidPalette.all[FluidPalette.customIndex].colors
    private var finish = FluidFinish.plastic
    private var intensity = FluidIntensity.normal
    private var spectrum = SIMD8<Float>(repeating: 0)
    private let beats = BeatFeed()
    private var observers: [NSObjectProtocol] = []

    // Render thread only.
    private typealias Size = (width: Int, height: Int)
    private var viewport: Size = (1, 1)
    private var allocatedFor: Size?
    /// False until a frame is presented; the host reads it after `renderFrame`.
    private(set) var drewLastFrame = false
    /// Tests set this to make the next allocation fail after the old targets are deleted, as a GPU
    /// out of memory would.
    var failsNextAllocationForTesting = false
    private var simSize: Size = (1, 1)
    private var paintSize: Size = (1, 1)
    private var director = FluidDirector(seed: UInt64.random(in: .min ... .max))
    private var lastFrame: CFTimeInterval?
    /// Indexed by `FluidShaders.Pass.rawValue`; empty unless every pass compiled.
    private var programs: [GLuint] = []
    private var vao: GLuint = 0
    private var framebuffer: GLuint = 0
    private var velocity = PingPong()
    private var pressure = PingPong()
    private var paint = PingPong()
    private var divergence: GLuint = 0
    private var curlTexture: GLuint = 0
    /// Where the metal is, mipmapped, for the Aluminum finish.
    private var aluminumMask: GLuint = 0

    /// Two textures, one read while the other is drawn.
    private struct PingPong {
        var textures: [GLuint] = [0, 0]
        var readIndex = 0
        var read: GLuint { textures[readIndex] }
        var write: GLuint { textures[1 - readIndex] }
        mutating func swap() { readIndex = 1 - readIndex }
    }

    private static var savedPalette: Int {
        let saved = UserDefaults.standard.integer(forKey: paletteKey)
        return FluidPalette.all.indices.contains(saved) ? saved : 0
    }

    init(width: Int, height: Int) {
        super.init()
        viewport = (max(1, width), max(1, height))
        for pass in FluidShaders.Pass.allCases {
            guard let program = GLProgram.make(vertex: GLProgram.fullScreenVertex, fragment: pass.fragment,
                                               label: "FluidEngine \(pass)") else {
                programs.forEach(glDeleteProgram)
                programs = []
                return
            }
            programs.append(program)
        }
        glGenVertexArrays(1, &vao)
        glGenFramebuffers(1, &framebuffer)
        isAvailable = true
        loadSettings()

        // Posted on the audio thread: store and return.
        observers.append(NotificationCenter.default.addObserver(
            forName: .audioBeatsUpdated, object: nil, queue: nil
        ) { [beats] note in
            guard let tracked = note.userInfo?["beats"] as? [Bool],
                  let hopMs = note.userInfo?["hopMs"] as? Double else { return }
            beats.store(beats: tracked, slotMs: hopMs)
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: Self.settingsChanged, object: nil, queue: nil
        ) { [weak self] _ in self?.loadSettings() })
        observers.append(NotificationCenter.default.addObserver(
            forName: Self.resetNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            let saved = Self.savedPalette
            self.lock.withLock { self.palette = saved }
        })
        // Engines are built on the render thread; the consumer table is main's.
        DispatchQueue.main.async {
            WindowManager.shared.audioEngine.addBeatConsumer(Self.audioConsumerID)
        }
    }

    /// Hosts release an engine through `cleanup()` with their context current; the last
    /// reference can go on any thread, so this never touches GL.
    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Called on the render thread with the GL context current.
    func cleanup() {
        guard isAvailable else { return }
        isAvailable = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        DispatchQueue.main.async {
            WindowManager.shared.audioEngine.removeBeatConsumer(Self.audioConsumerID)
        }
        programs.forEach(glDeleteProgram)
        programs = []
        deleteTargets()
        glDeleteFramebuffers(1, &framebuffer)
        glDeleteVertexArrays(1, &vao)
    }

    private func loadSettings() {
        let intensity = FluidIntensity.saved
        let finish = FluidFinish.saved
        let custom = Self.savedCustomColors
        lock.withLock {
            self.intensity = intensity
            self.finish = finish
            customColors = custom
        }
    }

    // MARK: - VisualizationEngine

    func setViewportSize(width: Int, height: Int) {
        viewport = (max(1, width), max(1, height))
    }

    /// The engine reads bands from the host spectrum and beats from aubio.
    func addPCMMono(_ samples: [Float]) {}

    /// The host's 256 linear bins (about 86 Hz each at 44.1 kHz), on the audio thread, as eight
    /// octave-ish bands from 86 Hz to 11 kHz.
    func setSpectrum(_ mags: [Float]) {
        guard mags.count >= 129 else { return }
        var levels = SIMD8<Float>()
        for (i, range) in Self.bandBins.enumerated() {
            levels[i] = mags[range].reduce(0, +) / Float(range.count)
        }
        lock.withLock { spectrum = levels }
    }

    private static let bandBins = [1..<2, 2..<3, 3..<5, 5..<9, 9..<17, 17..<33, 33..<65, 65..<129]

    func renderFrame() {
        guard isAvailable else { return }
        drewLastFrame = false
        var hostDraw: GLint = 0, hostRead: GLint = 0
        glGetIntegerv(GLenum(GL_DRAW_FRAMEBUFFER_BINDING), &hostDraw)
        glGetIntegerv(GLenum(GL_READ_FRAMEBUFFER_BINDING), &hostRead)
        // Every exit, a failed allocation included, leaves the host's framebuffers bound.
        defer {
            glBindFramebuffer(GLenum(GL_DRAW_FRAMEBUFFER), GLuint(hostDraw))
            glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), GLuint(hostRead))
        }

        let now = CACurrentMediaTime()
        let elapsed = lastFrame.map { now - $0 } ?? 0
        lastFrame = now
        let (paletteIndex, custom, surface, strength, levels) = lock.withLock {
            (palette, customColors, finish, intensity, spectrum)
        }
        let colors = FluidPalette.colors(at: paletteIndex, custom: custom)

        // ponytail: a resize starts the painting afresh; carry the paint across (a blit, as
        // Fractal's trails) if the blank during a window drag is ever minded.
        // A failed allocation is not cached, so the next frame tries again.
        if allocatedFor == nil || allocatedFor! != viewport {
            guard allocateTargets() else { return }
            allocatedFor = viewport
        }

        let pours = director.advance(dt: elapsed, beat: beats.take(nowMs: BeatFeed.milliseconds()), spectrum: levels,
                                     intensity: strength)
        // The elapsed time is split into equal steps of about 1/60 s (up to 1.25/60 s), so a 30fps
        // host moves the flow as fast as a 60fps one.
        let frameTime = min(elapsed, Self.maxStep * Double(Self.maxSteps))
        let steps = max(1, Int((frameTime / Self.maxStep - Self.stepTolerance).rounded(.up)))
        let dt = Float(frameTime / Double(steps))
        let aspect = Float(viewport.width) / Float(viewport.height)

        // The host resets shared state only when an engine is created; set ours every frame.
        glDisable(GLenum(GL_BLEND))
        glDisable(GLenum(GL_DEPTH_TEST))
        glDisable(GLenum(GL_SCISSOR_TEST))
        glDisable(GLenum(GL_CULL_FACE))
        glColorMask(GLboolean(GL_TRUE), GLboolean(GL_TRUE), GLboolean(GL_TRUE), GLboolean(GL_TRUE))
        glBindVertexArray(vao)
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), framebuffer)

        if !pours.isEmpty { pour(pours, colorCount: colors.count, aspect: aspect) }
        for _ in 0..<steps { simulate(dt: dt, pours: pours, tilt: director.tilt, aspect: aspect) }
        present(surface: surface, colors: colors, aspect: aspect, host: (hostDraw, hostRead))

        glUseProgram(0)
        glBindVertexArray(0)
        for unit in [2, 1, 0] {
            glActiveTexture(GLenum(GL_TEXTURE0 + Int32(unit)))
            glBindTexture(GLenum(GL_TEXTURE_2D), 0)
        }
        drewLastFrame = true
    }

    // MARK: - Passes (render thread)

    /// The flow and the paint's transport: curl, vorticity, a pressure solve that makes the flow
    /// divergence-free, then advection of the flow and of the paint with it.
    private func simulate(dt: Float, pours: [FluidPourSplat], tilt: SIMD2<Float>, aspect: Float) {
        draw(.curl, into: curlTexture, size: simSize) { p in
            GLProgram.bind(velocity.read, unit: 0, to: "u_velocity", in: p)
        }
        draw(.vorticity, into: velocity.write, size: simSize) { p in
            GLProgram.bind(velocity.read, unit: 0, to: "u_velocity", in: p)
            GLProgram.bind(curlTexture, unit: 1, to: "u_curl", in: p)
            GLProgram.bind(paint.read, unit: 2, to: "u_paint", in: p)
            glUniform1f(glGetUniformLocation(p, "u_curlStrength"), Self.curl)
            glUniform2f(glGetUniformLocation(p, "u_tilt"), tilt.x, tilt.y)
            glUniform1f(glGetUniformLocation(p, "u_dt"), dt)
        }
        velocity.swap()
        // Each pour is a source of paint; their mean is taken back evenly (the box is closed).
        let sources = pours.flatMap { [$0.position.x, $0.position.y, $0.radius * Self.sourceSpread, $0.source] }
        let sink = pours.reduce(Float(0)) { $0 + $1.source * .pi * pow($1.radius * Self.sourceSpread, 2) } / aspect
        draw(.divergence, into: divergence, size: simSize) { p in
            GLProgram.bind(velocity.read, unit: 0, to: "u_velocity", in: p)
            glUniform1f(glGetUniformLocation(p, "u_aspect"), aspect)
            glUniform1i(glGetUniformLocation(p, "u_count"), GLint(pours.count))
            if !pours.isEmpty { glUniform4fv(glGetUniformLocation(p, "u_sources"), GLsizei(pours.count), sources) }
            glUniform1f(glGetUniformLocation(p, "u_sink"), sink)
        }
        draw(.scale, into: pressure.write, size: simSize) { p in
            GLProgram.bind(pressure.read, unit: 0, to: "u_source", in: p)
            glUniform1f(glGetUniformLocation(p, "u_scale"), 0.8)
        }
        pressure.swap()
        for _ in 0..<Self.pressureIterations {
            draw(.jacobi, into: pressure.write, size: simSize) { p in
                GLProgram.bind(pressure.read, unit: 0, to: "u_pressure", in: p)
                GLProgram.bind(divergence, unit: 1, to: "u_divergence", in: p)
            }
            pressure.swap()
        }
        draw(.gradient, into: velocity.write, size: simSize) { p in
            GLProgram.bind(pressure.read, unit: 0, to: "u_pressure", in: p)
            GLProgram.bind(velocity.read, unit: 1, to: "u_velocity", in: p)
        }
        velocity.swap()

        // Self-advection: the flow carries itself, so the one texture feeds both inputs.
        let flow = velocity.read
        draw(.advect, into: velocity.write, size: simSize) { p in
            GLProgram.bind(flow, unit: 0, to: "u_velocity", in: p)
            GLProgram.bind(flow, unit: 1, to: "u_source", in: p)
            glUniform2f(glGetUniformLocation(p, "u_simTexel"), 1 / GLfloat(simSize.width), 1 / GLfloat(simSize.height))
            glUniform1f(glGetUniformLocation(p, "u_dt"), dt)
            glUniform1f(glGetUniformLocation(p, "u_dissipation"), Self.viscosity)
        }
        velocity.swap()
        let carried = paint.read
        draw(.advectPaint, into: paint.write, size: paintSize) { p in
            GLProgram.bind(flow, unit: 0, to: "u_velocity", in: p)
            GLProgram.bind(carried, unit: 1, to: "u_source", in: p)
            glUniform2f(glGetUniformLocation(p, "u_simTexel"), 1 / GLfloat(simSize.width), 1 / GLfloat(simSize.height))
            glUniform1f(glGetUniformLocation(p, "u_dt"), dt)
            glUniform1f(glGetUniformLocation(p, "u_level"), Self.levelling)
        }
        paint.swap()
    }

    /// Shades the paint as `surface` into the host's framebuffer, after the aluminum mask if that
    /// finish needs one. The framebuffer bound on entry is this engine's own.
    private func present(surface: FluidFinish, colors: [SIMD3<Float>], aspect: Float,
                         host: (draw: GLint, read: GLint)) {
        let look = surface.look
        if surface == .aluminum {
            let source = paint.read
            draw(.aluminumMask, into: aluminumMask, size: paintSize) { p in
                GLProgram.bind(source, unit: 0, to: "u_paint", in: p)
                glUniform1f(glGetUniformLocation(p, "u_aspect"), aspect)
            }
            glBindTexture(GLenum(GL_TEXTURE_2D), aluminumMask)
            glGenerateMipmap(GLenum(GL_TEXTURE_2D))
        }

        glBindFramebuffer(GLenum(GL_DRAW_FRAMEBUFFER), GLuint(host.draw))
        glBindFramebuffer(GLenum(GL_READ_FRAMEBUFFER), GLuint(host.read))
        glViewport(0, 0, GLsizei(viewport.width), GLsizei(viewport.height))
        let present = programs[look.pass.rawValue]
        glUseProgram(present)
        glUniform2f(glGetUniformLocation(present, "u_texel"), 1 / GLfloat(viewport.width), 1 / GLfloat(viewport.height))
        GLProgram.bind(paint.read, unit: 0, to: "u_paint", in: present)
        GLProgram.bind(aluminumMask, unit: 1, to: "u_mask", in: present)
        glUniform2f(glGetUniformLocation(present, "u_paintTexel"),
                    look.normalStep / GLfloat(paintSize.width), look.normalStep / GLfloat(paintSize.height))
        glUniform3fv(glGetUniformLocation(present, "u_palette"), GLsizei(colors.count), colors.flatMap { [$0.x, $0.y, $0.z] })
        glUniform1i(glGetUniformLocation(present, "u_paletteCount"), GLint(colors.count))
        glUniform1f(glGetUniformLocation(present, "u_relief"), look.relief)
        glUniform1f(glGetUniformLocation(present, "u_bandRelief"), look.bandRelief)
        glDrawArrays(GLenum(GL_TRIANGLES), 0, 3)
    }

    /// One full-screen pass of `pass` into `texture`; `uniforms` binds the rest.
    private func draw(_ pass: FluidShaders.Pass, into texture: GLuint, size: Size, uniforms: (GLuint) -> Void) {
        let program = programs[pass.rawValue]
        glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_TEXTURE_2D), texture, 0)
        glViewport(0, 0, GLsizei(size.width), GLsizei(size.height))
        glUseProgram(program)
        glUniform2f(glGetUniformLocation(program, "u_texel"), 1 / GLfloat(size.width), 1 / GLfloat(size.height))
        uniforms(program)
        glDrawArrays(GLenum(GL_TRIANGLES), 0, 3)
    }

    /// The streams land: each pour's disc takes its colour, cells and thickness.
    private func pour(_ pours: [FluidPourSplat], colorCount: Int, aspect: Float) {
        let discs = pours.flatMap { pour -> [Float] in
            let layer = ((pour.layer % colorCount) + colorCount) % colorCount
            return [pour.position.x, pour.position.y, pour.radius, 2 * .pi * Float(layer) / Float(colorCount)]
        }
        let cells = pours.flatMap { [$0.cells, $0.seed] }
        let target = paint.read
        draw(.pour, into: paint.write, size: paintSize) { p in
            GLProgram.bind(target, unit: 0, to: "u_paint", in: p)
            glUniform1f(glGetUniformLocation(p, "u_aspect"), aspect)
            glUniform1i(glGetUniformLocation(p, "u_count"), GLint(pours.count))
            glUniform4fv(glGetUniformLocation(p, "u_pours"), GLsizei(pours.count), discs)
            glUniform2fv(glGetUniformLocation(p, "u_cells"), GLsizei(pours.count), cells)
        }
        paint.swap()
    }

    // MARK: - Targets (render thread)

    /// The grid and paint sizes for the viewport's aspect. Every target is cleared; the canvas
    /// starts in the base coat (colour 0, at angle 0).
    /// Returns false if the context could not make them (a dimension past its texture limit, or
    /// memory); the caller retries on a later frame.
    private func allocateTargets() -> Bool {
        deleteTargets()
        if failsNextAllocationForTesting {
            failsNextAllocationForTesting = false
            return false
        }
        var limit: GLint = 0
        glGetIntegerv(GLenum(GL_MAX_TEXTURE_SIZE), &limit)
        func scaled(shortSide: Int) -> Size {
            let (w, h) = viewport
            let short = min(shortSide, Int(limit))
            // The long side keeps the aspect, within the texture limit and the texel budget.
            let long = min(max(1, short * max(w, h) / min(w, h)), Int(limit), Self.maxTexels / short)
            return w >= h ? (long, short) : (short, long)
        }
        simSize = scaled(shortSide: Self.simShortSide)
        paintSize = scaled(shortSide: min(Self.maxPaintShortSide, min(viewport.width, viewport.height)))
        while glGetError() != GLenum(GL_NO_ERROR) {}
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), framebuffer)
        let rg = { self.makeTexture(self.simSize, GL_RG16F, GL_RG) }
        let red = { self.makeTexture(self.simSize, GL_R16F, GL_RED) }
        let canvas = { self.makeTexture(self.paintSize, GL_RGBA16F, GL_RGBA, clear: (1, 0, 0, 0)) }
        velocity = PingPong(textures: [rg(), rg()])
        pressure = PingPong(textures: [red(), red()])
        paint = PingPong(textures: [canvas(), canvas()])
        divergence = red()
        curlTexture = red()
        aluminumMask = makeTexture(paintSize, GL_RGBA16F, GL_RGBA, minFilter: GL_LINEAR_MIPMAP_LINEAR)
        glBindTexture(GLenum(GL_TEXTURE_2D), aluminumMask)
        glGenerateMipmap(GLenum(GL_TEXTURE_2D))
        glBindTexture(GLenum(GL_TEXTURE_2D), 0)
        return glGetError() == GLenum(GL_NO_ERROR)
    }

    /// A cleared target, left bound and attached to the framebuffer.
    private func makeTexture(_ size: Size, _ internalFormat: Int32, _ format: Int32,
                             minFilter: GLint = GL_LINEAR,
                             clear: (GLfloat, GLfloat, GLfloat, GLfloat) = (0, 0, 0, 0)) -> GLuint {
        var texture: GLuint = 0
        glGenTextures(1, &texture)
        glBindTexture(GLenum(GL_TEXTURE_2D), texture)
        glTexImage2D(GLenum(GL_TEXTURE_2D), 0, internalFormat, GLsizei(size.width), GLsizei(size.height), 0,
                     GLenum(format), GLenum(GL_HALF_FLOAT), nil)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MIN_FILTER), minFilter)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MAG_FILTER), GL_LINEAR)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_S), GL_CLAMP_TO_EDGE)
        glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_WRAP_T), GL_CLAMP_TO_EDGE)
        glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_TEXTURE_2D), texture, 0)
        glClearColor(clear.0, clear.1, clear.2, clear.3)
        glClear(GLbitfield(GL_COLOR_BUFFER_BIT))
        return texture
    }

    /// Deleting the targets also forgets their size, so the next frame allocates again.
    private func deleteTargets() {
        var all = velocity.textures + pressure.textures + paint.textures + [divergence, curlTexture, aluminumMask]
        all.removeAll { $0 == 0 }
        glDeleteTextures(GLsizei(all.count), all)
        allocatedFor = nil
        velocity = PingPong()
        pressure = PingPong()
        paint = PingPong()
        divergence = 0
        curlTexture = 0
        aluminumMask = 0
    }
}
