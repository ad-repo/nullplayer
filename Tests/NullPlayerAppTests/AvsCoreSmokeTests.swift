import XCTest
import CAvsCore
@testable import NullPlayer

/// libavs (`CAvsCore`) on this machine's architecture, against every bundled preset: loads,
/// survives a legacy save round-trip unchanged, and renders something that moves. Plus the
/// EEL2 JIT (SuperScope) and the `AvsCore` lock under a concurrent editor.
final class AvsCoreSmokeTests: XCTestCase {

    private static let presetsDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/NullPlayer/Resources/AVSPresets")

    private static var presets: [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: presetsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "avs" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private let width = 320
    private let height = 240

    func testBundlesAllUpstreamPresets() {
        XCTAssertEqual(Self.presets.count, 35)
    }

    /// The engine finds them through the built bundle, not the source tree.
    func testEngineListsBundledPresets() throws {
        XCTAssertEqual(AvsPresets.presets(in: try XCTUnwrap(AvsPresets.bundledFolder)).count, 35)
    }

    func testEveryPresetLoadsAndLegacyRoundTripIsIdempotent() throws {
        for url in Self.presets {
            let core = try XCTUnwrap(AvsCore())
            XCTAssertTrue(core.loadPreset(at: url), "\(url.lastPathComponent): \(core.lastError)")
            let first = core.withHandle { legacyBytes($0) }
            let second: [UInt8]? = core.withHandle { handle in
                guard let first else { return nil }
                guard avs_preset_set_legacy(handle, first, first.count) else { return nil }
                return legacyBytes(handle)
            }
            XCTAssertNotNil(first, "\(url.lastPathComponent): legacy save failed")
            if let first, let second, first != second {
                let at = zip(first, second).enumerated().first { $0.element.0 != $0.element.1 }?.offset
                    ?? min(first.count, second.count)
                XCTFail("\(url.lastPathComponent): legacy save is not stable — \(first.count) vs "
                        + "\(second.count) bytes, first difference at \(at); "
                        + "effects: \(core.withHandle(effectNames))")
            }
        }
    }

    /// Sine first, as always. A preset whose effect needs broadband input (FyrewurX) may only
    /// move on the square wave, so it gets that too; each signal runs on a fresh core.
    func testEveryPresetRendersMovingPixels() throws {
        for url in Self.presets {
            var moved = try rendersMoving(url, signal: Self.pulsedTone)
            if !moved {
                moved = try rendersMoving(url, signal: Self.pulsedSquare)
            }
            XCTAssertTrue(moved, "\(url.lastPathComponent): black and static for 60 frames "
                          + "on a sine and on a square wave")
        }
    }

    /// The fireworks preset draws only through FyrewurX, which a sine never fires.
    func testFireworksPresetDrawsFyrewurXOnASquareWave() throws {
        let core = try XCTUnwrap(AvsCore())
        let url = Self.presetsDirectory
            .appendingPathComponent("justin - fireworks kaliadascope mk 2.avs")
        XCTAssertTrue(core.loadPreset(at: url), core.lastError)
        let tree = core.withHandle(effectNames)
        XCTAssertTrue(tree.contains("FyrewurX"), tree)
        XCTAssertTrue(renderFrames(core, count: 60, signal: Self.pulsedSquare).moved,
                      "FyrewurX drew nothing on a square wave")
    }

    private func rendersMoving(_ url: URL, signal: (Int) -> [Float]) throws -> Bool {
        let core = try XCTUnwrap(AvsCore())
        XCTAssertTrue(core.loadPreset(at: url), url.lastPathComponent)
        return renderFrames(core, count: 60, signal: signal).moved
    }

    /// The 'Winamp Starfield v1' and 'Winamp Mosaic v1' APEs load as the built-in Starfield
    /// and Mosaic, and 'FunkyFX FyrewurX v1' as the FyrewurX port, so no bundled preset has
    /// an Unknown Effect (which draws nothing).
    func testNoBundledPresetLoadsAnUnknownEffect() throws {
        for url in Self.presets {
            let core = try XCTUnwrap(AvsCore())
            XCTAssertTrue(core.loadPreset(at: url), url.lastPathComponent)
            let tree = core.withHandle(effectNames)
            XCTAssertFalse(tree.contains("Unknown Effect"), "\(url.lastPathComponent): \(tree)")
        }
    }

    /// SuperScope positions every point by running EEL code, which on arm64 is JIT-compiled
    /// into MAP_JIT pages; a broken JIT crashes or draws nothing.
    func testSuperScopePresetRunsEELCode() throws {
        let core = try XCTUnwrap(AvsCore())
        let url = Self.presetsDirectory.appendingPathComponent("justin - superscope love.avs")
        XCTAssertTrue(core.loadPreset(at: url), core.lastError)
        XCTAssertTrue(renderFrames(core, count: 30).last.contains { $0 & 0x00FF_FFFF != 0 },
                      "SuperScope drew nothing")
    }

    /// The editor writes parameters (and recompiles EEL) from main while frames render on
    /// another thread; `AvsCore.withHandle` must serialise them.
    func testEditorWritesDuringRenderingAreSerialised() throws {
        let core = try XCTUnwrap(AvsCore())
        let url = Self.presetsDirectory.appendingPathComponent("justin - superscope love.avs")
        XCTAssertTrue(core.loadPreset(at: url), core.lastError)

        let rendering = expectation(description: "render thread finished")
        Thread.detachNewThread { [width, height] in
            var pixels = [UInt32](repeating: 0, count: width * height)
            for _ in 0..<200 {
                let chunk = Self.waveformChunk(Self.pulsedTone(frame: 0))
                core.audio.receive(left: chunk, right: chunk, sampleRate: 44_100,
                                   at: TimeInterval(BeatFeed.milliseconds()) / 1000)
                pixels.withUnsafeMutableBufferPointer {
                    core.renderFrame(into: $0.baseAddress!, width: width, height: height)
                }
            }
            rendering.fulfill()
        }

        var writes = 0
        for step in 0..<200 {
            core.withHandle { handle in
                var count: UInt32 = 0
                guard let children = avs_component_children(handle, avs_component_root(handle), &count),
                      count > 0 else { return }
                for component in UnsafeBufferPointer(start: children, count: Int(count)) {
                    writes += setFirstStringParameter(handle, component, step) ? 1 : 0
                }
            }
        }
        wait(for: [rendering], timeout: 60)
        XCTAssertGreaterThan(writes, 0, "no string parameter was written")
    }

    /// The waveform reaches a SuperScope whole and in order, oldest sample first: one chunk whose
    /// first half is the floor and second half the ceiling draws its left half high and its right
    /// half low. libavs used to copy its 1024-sample ring into the 576-sample buffers, starting
    /// from the oldest sample, so the scope drew mostly older audio, cut and reversed (issue #942).
    func testSuperScopeDrawsTheChunkPlayingInOrder() throws {
        let core = try XCTUnwrap(AvsCore())
        let preset = AvsPresetBuilder(core)
        preset.set(preset.root, "Clear", bool: true)
        let scope = try preset.add("SuperScope")
        preset.set(scope, "Init", string: "n=576;")
        preset.set(scope, "Frame", string: "")
        preset.set(scope, "Beat", string: "")
        preset.set(scope, "Point", string: "x=i*1.8-0.9;y=v*0.5;")
        preset.set(scope, "Draw Mode", int: 0)
        preset.set(scope, "Colors", "Color", index: 0, color: 0xFF_FFFF)

        let half = WaveformPlayout.sampleCount / 2
        let chunk = [UInt8](repeating: 0, count: half) + [UInt8](repeating: 255, count: half)
        core.audio.receive(left: chunk, right: chunk, sampleRate: 44_100, at: 1)
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer {
            XCTAssertTrue(core.renderFrame(into: $0.baseAddress!, width: width, height: height,
                                           nowMs: 1000), core.lastError)
        }

        // Lit pixels per quadrant: v ≈ -1 draws at y = -0.5 (the top), v ≈ +1 at y = +0.5.
        var lit = [[0, 0], [0, 0]]  // [top/bottom][left/right]
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] & 0xFF_FFFF != 0 {
                lit[y < height / 2 ? 0 : 1][x < width / 2 ? 0 : 1] += 1
            }
        }
        XCTAssertGreaterThan(lit[0][0], 0, "the oldest half did not draw high on the left")
        XCTAssertGreaterThan(lit[1][1], 0, "the newest half did not draw low on the right")
        XCTAssertEqual(lit[1][0] + lit[0][1], 0, "samples drew out of order: \(lit)")
    }

    /// A Custom BPM at the root changes the beat for the effects after it and leaves the frame
    /// where it is. Inverted, with no beat coming in, it hands the SuperScope a beat, so a dot
    /// that only draws on a beat shows. The root used to treat its SET_BEAT result as a
    /// framebuffer swap, so every frame showed the other buffer, and the beat never changed:
    /// "justin - pretty dots" drew black and anything after a Custom BPM flickered.
    func testRootCustomBPMSetsTheBeatWithoutSwapping() throws {
        let core = try XCTUnwrap(AvsCore())
        let preset = AvsPresetBuilder(core)
        preset.set(preset.root, "Clear", bool: true)
        let bpm = try preset.add("Custom BPM")
        preset.set(bpm, "Mode", int: 2)  // Invert
        let scope = try preset.add("SuperScope")
        preset.set(scope, "Init", string: "n=1;")
        preset.set(scope, "Frame", string: "")
        preset.set(scope, "Beat", string: "")
        preset.set(scope, "Point", string: "x=0;y=0;skip=1-b;")
        preset.set(scope, "Draw Mode", int: 0)
        preset.set(scope, "Colors", "Color", index: 0, color: 0xFF_FFFF)

        var pixels = [UInt32](repeating: 0, count: width * height)
        for frame in 0..<3 {
            pixels.withUnsafeMutableBufferPointer {
                XCTAssertTrue(core.renderFrame(into: $0.baseAddress!, width: width, height: height,
                                               nowMs: frame * 16), core.lastError)
            }
            XCTAssertTrue(pixels.contains { $0 & 0xFF_FFFF != 0 }, "frame \(frame) drew no dot")
        }
    }

    /// Movement in Source Map with a 50/50 blend, mapping every pixel onto itself, leaves the frame
    /// as it was. Its 50/50 pass used to start a whole slice past its rows, so it blended in the
    /// wrong rows and, on one thread, a frame's worth of memory past the framebuffer: "lone - Wind
    /// in mind" drew a static banded background (issue #942).
    func testSourceMapMovementBlendsItsOwnRows() throws {
        let core = try XCTUnwrap(AvsCore())
        let preset = AvsPresetBuilder(core)
        preset.set(preset.root, "Clear", bool: true)
        let scope = try preset.add("SuperScope")
        preset.set(scope, "Init", string: "n=200;")
        preset.set(scope, "Frame", string: "")
        preset.set(scope, "Beat", string: "")
        preset.set(scope, "Point", string: "x=i*1.6-0.8;y=sin(i*6)*0.6;")
        preset.set(scope, "Draw Mode", int: 0)
        preset.set(scope, "Colors", "Color", index: 0, color: 0xFF_FFFF)
        let movement = try preset.add("Movement")
        preset.set(movement, "Use Custom Code", bool: true)
        preset.set(movement, "Coordinates", int: 1)  // Cartesian
        preset.set(movement, "Code", string: "x=x;")
        preset.set(movement, "Bilinear", bool: false)
        preset.set(movement, "Source Map", bool: true)
        preset.set(movement, "Blend Mode", int: 1)  // 50/50

        func frame() -> [UInt32] {
            var pixels = [UInt32](repeating: 0, count: width * height)
            pixels.withUnsafeMutableBufferPointer {
                XCTAssertTrue(core.renderFrame(into: $0.baseAddress!, width: width, height: height,
                                               nowMs: 0), core.lastError)
            }
            return pixels.map { $0 & 0xFF_FFFF }
        }
        preset.setEnabled(movement, false)
        let source = frame()
        XCTAssertTrue(source.contains { $0 != 0 }, "the SuperScope drew nothing")
        preset.setEnabled(movement, true)
        // 50/50 halves each channel before adding, so it may drop a channel's low bit.
        let moved = frame()
        func channel(_ pixel: UInt32, _ index: Int) -> Int { Int((pixel >> UInt32(index * 8)) & 0xFF) }
        let off = zip(moved, source).filter { pair in
            (0..<3).contains { abs(channel(pair.0, $0) - channel(pair.1, $0)) > 1 }
        }.count
        XCTAssertEqual(off, 0, "pixels changed by the identity Movement")
    }

    /// Beats land on the pulses of the pulsed tone and not on a steady one.
    func testBeatDetectorFiresOnPulsesOnly() {
        var detector = StandardBeatDetector()
        let pulsed = (0..<60).map { frame -> Bool in
            let chunk = Self.waveformChunk(Self.pulsedTone(frame: frame))
            return detector.isBeat(left: chunk, right: chunk)
        }
        XCTAssertTrue(pulsed.enumerated().contains { $0.element && $0.offset % 10 < 2 })
        XCTAssertFalse(pulsed.enumerated().contains { $0.element && $0.offset % 10 >= 2 })

        var steadyDetector = StandardBeatDetector()
        let steady = Self.waveformChunk(Self.pulsedTone(frame: 0))
        let steadyBeats = (0..<60).filter { _ in
            steadyDetector.isBeat(left: steady, right: steady)
        }
        // The onset fires while the peaks warm up (frames 0–1), then never again.
        XCTAssertTrue(steadyBeats.allSatisfy { $0 < 2 }, "steady tone beat at \(steadyBeats)")
    }

    /// A tap buffer's chunks arrive together; the beat in the fourth is released one frame per
    /// chunk later, at its place in the music, not with the burst.
    func testBeatFeedReleasesABurstAtTheMusicsPace() {
        let feed = BeatFeed()
        let quiet = Self.waveformChunk((0..<576).map { sinf(Float($0) * 0.07) * 0.05 })
        let loud = Self.waveformChunk((0..<576).map { sinf(Float($0) * 0.07) * 0.9 })
        for _ in 0..<20 { feed.store(left: quiet, right: quiet, sampleRate: 44_100) }
        _ = feed.take(nowMs: 0)
        XCTAssertFalse(feed.take(nowMs: 10_000), "the warm-up drains without a beat")

        for chunk in [quiet, quiet, quiet, loud, quiet, quiet, quiet, quiet] {
            feed.store(left: chunk, right: chunk, sampleRate: 44_100)
        }
        // 14 ms a frame is just over a 13.06 ms chunk, so each frame takes one chunk.
        let beats = (1...8).map { feed.take(nowMs: 10_000 + $0 * 14) }
        XCTAssertEqual(beats, [false, false, false, true, false, false, false, false])
    }

    /// The editor's inspector builds its controls from libavs's parameter metadata, so building it
    /// for every component of every bundled preset walks every parameter type those effects use,
    /// lists included.
    @MainActor
    func testInspectorBuildsForEveryComponentOfEveryPreset() throws {
        for url in Self.presets {
            let core = try XCTUnwrap(AvsCore())
            XCTAssertTrue(core.loadPreset(at: url), url.lastPathComponent)
            let inspector = AvsParameterInspector(core: core)
            for component in core.withHandle(allComponents) {
                inspector.show(component)
                XCTAssertFalse(inspector.subviews.first?.subviews.isEmpty ?? true,
                               "\(url.lastPathComponent): component \(component) built no controls")
            }
        }
    }

    // MARK: - Helpers

    private func allComponents(_ handle: AVS_Handle) -> [AVS_Component_Handle] {
        func walk(_ component: AVS_Component_Handle) -> [AVS_Component_Handle] {
            var count: UInt32 = 0
            guard let children = avs_component_children(handle, component, &count), count > 0 else { return [component] }
            return [component] + Array(UnsafeBufferPointer(start: children, count: Int(count))).flatMap(walk)
        }
        return walk(avs_component_root(handle))
    }

    /// The newest 576 samples as `.audioWaveform576DataUpdated` carries them.
    private static func waveformChunk(_ samples: [Float]) -> [UInt8] {
        samples.suffix(576).map { UInt8(clamping: Int($0 * 127 + 128)) }
    }

    /// One 1024-frame buffer of a tone that is loud for 2 frames in every 10: many presets
    /// only colour or move on a beat, which AVS's detector finds in energy jumps.
    private static func pulsedTone(frame: Int) -> [Float] {
        let amplitude: Float = frame % 10 < 2 ? 0.9 : 0.05
        return (0..<1024).map { sinf(Float($0 + frame * 1024) * 0.07) * amplitude }
    }

    /// The same pulse on a square wave, whose spectrum is broad like music's. FyrewurX bursts
    /// only when the low hundred bins rise together, which one sine's single bin never does.
    private static func pulsedSquare(frame: Int) -> [Float] {
        let amplitude: Float = frame % 10 < 2 ? 0.9 : 0.05
        return (0..<1024).map { (sinf(Float($0 + frame * 1024) * 0.07) < 0 ? -1 : 1) * amplitude }
    }

    /// Renders `count` frames of `signal`. `moved`: some frame was lit or differed from
    /// the first (a preset may clear to black on a beat, so the last frame alone proves nothing).
    private func renderFrames(_ core: AvsCore, count: Int,
                              signal: (Int) -> [Float] = AvsCoreSmokeTests.pulsedTone)
        -> (last: [UInt32], moved: Bool) {
        var pixels = [UInt32](repeating: 0, count: width * height)
        var first: [UInt32] = []
        var moved = false
        for frame in 0..<count {
            let chunk = Self.waveformChunk(signal(frame))
            core.audio.receive(left: chunk, right: chunk, sampleRate: 44_100,
                               at: TimeInterval(frame * 14) / 1000)
            core.beats.store(left: chunk, right: chunk, sampleRate: 44_100)
            pixels.withUnsafeMutableBufferPointer {
                // One chunk's time per frame, so each frame takes the chunk just stored.
                XCTAssertTrue(core.renderFrame(into: $0.baseAddress!, width: width, height: height,
                                               nowMs: frame * 14),
                              core.lastError)
            }
            if frame == 0 { first = pixels }
            moved = moved || pixels != first || pixels.contains { $0 & 0x00FF_FFFF != 0 }
        }
        return (pixels, moved)
    }

    /// The preset's component tree as "Effect(Child, …)", for failure messages.
    private func effectNames(_ handle: AVS_Handle) -> String {
        func describe(_ component: AVS_Component_Handle) -> String {
            var info = AVS_Effect_Info()
            let name = avs_effect_info(handle, avs_component_effect(handle, component), &info)
                ? String(cString: info.name) : "?"
            var properties = AVS_Component_Properties()
            let disabled = avs_component_properties_get(handle, component, &properties)
                && !properties.enabled
            var count: UInt32 = 0
            guard let children = avs_component_children(handle, component, &count), count > 0 else {
                return disabled ? "~\(name)" : name
            }
            let inner = UnsafeBufferPointer(start: children, count: Int(count)).map(describe)
            return "\(disabled ? "~" : "")\(name)(\(inner.joined(separator: ", ")))"
        }
        return describe(avs_component_root(handle))
    }

    private func legacyBytes(_ handle: AVS_Handle) -> [UInt8]? {
        var length = 0
        guard let bytes = avs_preset_get_legacy(handle, &length) else { return nil }
        return Array(UnsafeBufferPointer(start: bytes, count: length))
    }

    /// Writes a fresh value to the component's first string parameter (SuperScope's is EEL
    /// code, so this recompiles); false when it has none.
    private func setFirstStringParameter(_ handle: AVS_Handle, _ component: AVS_Component_Handle,
                                         _ step: Int) -> Bool {
        let effect = avs_component_effect(handle, component)
        var info = AVS_Effect_Info()
        guard avs_effect_info(handle, effect, &info), let parameters = info.parameters else {
            return false
        }
        for parameter in UnsafeBufferPointer(start: parameters, count: Int(info.parameters_length)) {
            var parameterInfo = AVS_Parameter_Info()
            guard avs_parameter_info(handle, effect, parameter, &parameterInfo),
                  parameterInfo.type == AVS_PARAM_STRING else { continue }
            return avs_parameter_set_string(handle, component, parameter, "n=\(step % 50 + 10);",
                                            0, nil)
        }
        return false
    }
}
