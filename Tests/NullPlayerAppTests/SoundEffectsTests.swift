import AVFoundation
import XCTest
@testable import NullPlayer

final class SoundEffectsTests: XCTestCase {
    /// A 440 Hz tone through the controller's local chain, rendered offline: what playback, and the
    /// recorder after it, hear.
    private func render(_ controller: SoundEffectsController, rate: Double = 48000) throws -> [Float] {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let chain: [AVAudioNode] = [player] + controller.localNodes + [engine.mainMixerNode]
        chain.dropLast().forEach(engine.attach)
        for (node, next) in zip(chain, chain.dropFirst()) { engine.connect(node, to: next, format: format) }
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32768)!
        input.frameLength = input.frameCapacity
        for channel in 0..<2 {
            for i in 0..<Int(input.frameLength) {
                input.floatChannelData![channel][i] = Float(0.5 * sin(2 * Double.pi * 440 * Double(i) / rate))
            }
        }
        player.scheduleBuffer(input)
        try engine.start()
        defer { engine.stop() }
        player.play()
        var left: [Float] = []
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
        for _ in 0..<8 {
            XCTAssertEqual(try engine.renderOffline(4096, to: output), .success)
            left += UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))
        }
        return left
    }

    private func tone(_ count: Int, rate: Double = 48000) -> [Float] {
        (0..<count).map { Float(0.5 * sin(2 * Double.pi * 440 * Double($0) / rate)) }
    }

    /// Off, the chain is the dry signal sample for sample; each effect on changes it, and turning
    /// it off again gives the dry signal back.
    func testEachEffectIsHeardOnlyWhileOn() throws {
        let controller = SoundEffectsController()
        let dry = tone(32768)
        let off = try render(controller)
        XCTAssertEqual(off.count, dry.count)
        for i in stride(from: 0, to: dry.count, by: 7) { XCTAssertEqual(off[i], dry[i], accuracy: 0.0001) }

        for effect in SoundEffect.allCases {
            controller.setMix(effect, 0.5)
            let wet = try render(controller)
            // Past the reverb's and echo's first arrival, a flanger's first sweep.
            let difference = (16384..<32768).map { Double(abs(wet[$0] - dry[$0])) }.max() ?? 0
            XCTAssertGreaterThan(difference, 0.02, "\(effect) is heard")
            controller.setMix(effect, 0)
            let back = try render(controller)
            for i in stride(from: 0, to: dry.count, by: 7) { XCTAssertEqual(back[i], dry[i], accuracy: 0.0001, "\(effect) off") }
        }
    }

    /// A knob's mix and the menu's: above 0 the effect is on at it, 0 is off and keeps the mix, and
    /// nothing is on until the user turns it on.
    func testMixIsTheSwitch() {
        let controller = SoundEffectsController()
        XCTAssertTrue(controller.settings.on.isEmpty)
        XCTAssertEqual(controller.settings.level(of: .echo), 0)

        controller.setMix(.echo, 0.3)
        XCTAssertEqual(controller.settings.level(of: .echo), 0.3, accuracy: 0.0001)
        controller.setMix(.echo, 0)
        XCTAssertEqual(controller.settings.level(of: .echo), 0)
        XCTAssertEqual(controller.settings.mix(of: .echo), 0.3, accuracy: 0.0001, "kept for the next On")
        controller.setOn(.echo, true)
        XCTAssertEqual(controller.settings.level(of: .echo), 0.3, accuracy: 0.0001)

        controller.setMix(.chorus, 7)
        controller.setMix(.reverb, .nan)
        XCTAssertEqual(controller.settings.level(of: .chorus), 1)
        XCTAssertEqual(controller.settings.level(of: .reverb), 0)
        controller.allOff()
        XCTAssertTrue(controller.settings.on.isEmpty)
    }

    func testSettingsPersistAcrossControllers() throws {
        let suite = "SoundEffectsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = SoundEffectsController(defaults: defaults)
        first.setMix(.reverb, 0.75)
        first.update { $0.reverbRoom = .cathedral; $0.flanger.rate = 1 }
        let restored = SoundEffectsController(defaults: defaults)
        XCTAssertEqual(restored.settings, first.settings)
        XCTAssertEqual(restored.settings.level(of: .reverb), 0.75, accuracy: 0.0001)
    }

    /// A knob's change is saved after the drag settles, or at once when the app quits first.
    func testAKnobChangeIsSavedAtQuit() throws {
        let suite = "SoundEffectsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = SoundEffectsController(defaults: defaults)
        controller.setMix(.echo, 0.6)
        XCTAssertEqual(SoundEffectsController(defaults: defaults).settings.level(of: .echo), 0)
        controller.savePending()
        XCTAssertEqual(SoundEffectsController(defaults: defaults).settings.level(of: .echo), 0.6, accuracy: 0.0001)
    }

    /// A model finds a row by its path, so the Effects menu's rows must not share one. An effect's
    /// row opens a window for a person, which the menu walk leaves out: a model shapes the effects
    /// with the `effects` tool.
    @MainActor func testEffectsMenuPathsAreDistinct() {
        let paths = MCPMenu.entries(ContextMenuBuilder.buildEffectsMenu(), includeDisabled: true).map(\.path)
        XCTAssertEqual(Set(paths).count, paths.count)
        XCTAssertFalse(paths.contains { $0.hasPrefix("DSP › Reverb") })
        XCTAssertTrue(paths.contains("DSP › Sound Effects Off"))
    }

    // MARK: - Parameters and presets (#1167)

    /// A seconds/ms or 0–1/% slip in the table puts a default, or a built-in preset, off its slider.
    func testDefaultsAndBuiltInPresetsLieInsideEveryRange() {
        for effect in SoundEffect.allCases {
            XCTAssertEqual(effect.factoryPresets.first?.name, "Default")
            for preset in effect.factoryPresets {
                for parameter in effect.parameters {
                    XCTAssertTrue(parameter.range.contains(parameter.value(in: preset.settings)),
                                  "\(effect) \(preset.name) \(parameter.id)")
                }
            }
        }
    }

    func testAParameterClampsToItsRangeAndStoresInItsOwnUnits() throws {
        let delay = try XCTUnwrap(SoundEffect.echo.parameters.first { $0.id == "delay" })
        var settings = SoundEffectSettings()
        delay.set(300, in: &settings)
        XCTAssertEqual(settings.echoDelay, 0.3, accuracy: 1e-9)
        delay.set(5000, in: &settings)
        XCTAssertEqual(settings.echoDelay, 1, accuracy: 1e-9)
        let speed = try XCTUnwrap(SoundEffect.flanger.parameters.first { $0.id == "speed" })
        XCTAssertEqual(speed.value(atSliderPosition: speed.sliderPosition(0.4)), 0.4, accuracy: 1e-9)
    }

    /// The window's Mix reshapes the effect; only its switch turns it on.
    func testMixFromItsWindowDoesNotSwitchTheEffectOn() throws {
        let controller = SoundEffectsController()
        let mix = try XCTUnwrap(SoundEffect.chorus.parameters.first { $0.id == "mix" })
        controller.adjust { mix.set(80, in: &$0) }
        XCTAssertFalse(controller.settings.on.contains(.chorus))
        XCTAssertEqual(controller.settings.mix(of: .chorus), 0.8, accuracy: 1e-9)
    }

    func testAPresetReshapesTheEffectAndLeavesItsSwitchAlone() throws {
        let controller = SoundEffectsController()
        XCTAssertEqual(controller.currentPreset(of: .flanger)?.name, "Default")
        let jet = try XCTUnwrap(SoundEffect.flanger.factoryPresets.first { $0.name == "Jet" })
        controller.update { $0.echoDelay = 0.09 }
        controller.applyPreset(jet, to: .flanger)
        XCTAssertFalse(controller.settings.on.contains(.flanger))
        XCTAssertEqual(controller.currentPreset(of: .flanger)?.name, "Jet")
        XCTAssertEqual(controller.settings.echoDelay, 0.09, accuracy: 1e-9, "another effect's values stay")
        controller.update { $0.flanger.rate = 2.2 }
        XCTAssertNil(controller.currentPreset(of: .flanger))
    }

    func testAUserPresetIsSavedRememberedAndDeleted() throws {
        let suite = "SoundEffectsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = SoundEffectsController(defaults: defaults)
        controller.update { $0.reverbRoom = .cathedral; $0.mix[.reverb] = 0.9 }
        XCTAssertTrue(controller.presetStore.savePreset(named: " Big Church ", for: .reverb, values: controller.settings))
        XCTAssertFalse(controller.presetStore.savePreset(named: "default", for: .reverb, values: controller.settings), "a built-in name is not overwritten")
        XCTAssertFalse(controller.presetStore.savePreset(named: "  ", for: .reverb, values: controller.settings))

        let restored = SoundEffectsController(defaults: defaults)
        XCTAssertEqual(restored.presetStore.presets(for: .reverb).last?.name, "Big Church")
        XCTAssertEqual(restored.currentPreset(of: .reverb)?.name, "Big Church")
        XCTAssertTrue(restored.presetStore.presets(for: .echo).allSatisfy { !restored.presetStore.isUserPreset($0.name, of: .echo) })

        restored.presetStore.deletePreset(named: "Default", for: .reverb)
        XCTAssertEqual(restored.presetStore.presets(for: .reverb).first?.name, "Default", "a built-in preset is not deleted")
        restored.presetStore.deletePreset(named: "Big Church", for: .reverb)
        XCTAssertFalse(SoundEffectsController(defaults: defaults).presetStore.isUserPreset("Big Church", of: .reverb))
    }

    /// The effect windows open at quit come back at launch; a state from before them has none.
    func testSoundEffectWindowFramesSurviveEncodeAndDecode() throws {
        var state = AppStateManager.AppState.fixture()
        state.soundEffectWindowFrames = ["flanger": NSStringFromRect(NSRect(x: 10, y: 20, width: 300, height: 200))]
        let decoded = try JSONDecoder().decode(AppStateManager.AppState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.soundEffectWindowFrames, state.soundEffectWindowFrames)
        XCTAssertNil(try JSONDecoder().decode(AppStateManager.AppState.self,
                                              from: JSONEncoder().encode(AppStateManager.AppState.fixture())).soundEffectWindowFrames)
    }

    /// Tab, leaving the field, Save… and closing the window each enter a typed value, clamped; a field left
    /// untouched writes nothing, though it shows a rounded value.
    @MainActor func testAValueTypedInAWindowIsEnteredHoweverTheFieldIsLeft() throws {
        let effects = WindowManager.shared.audioEngine.soundEffectsController
        let saved = effects.settings
        defer { effects.update { $0 = saved } }
        effects.update { $0.flanger.depth = 0.00312; $0.flanger.rate = 0.4 }
        SoundEffectWindowController.show(.flanger)
        let window = try XCTUnwrap(NSApp.windows.first { $0.accessibilityIdentifier() == "SoundEffectWindow.flanger" })
        defer { window.close() }
        func find(_ part: String, in view: NSView?) -> NSView? {
            if view?.accessibilityIdentifier() == "SoundEffectWindow.flanger.\(part)" { return view }
            return view?.subviews.lazy.compactMap { find(part, in: $0) }.first
        }
        let field = try XCTUnwrap(find("depth.field", in: window.contentView) as? NSTextField)
        let presets = try XCTUnwrap(find("preset", in: window.contentView) as? NSPopUpButton)
        let save = try XCTUnwrap(find("savePreset", in: window.contentView) as? NSButton)
        func type(_ text: String?) throws -> NSTextView {
            window.makeFirstResponder(field)
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            if let text { editor.insertText(text, replacementRange: editor.selectedRange()) }
            return editor
        }

        try type(nil).insertTab(nil)
        XCTAssertEqual(effects.settings.flanger.depth, 0.00312, accuracy: 1e-9, "an untouched field writes nothing")
        try type("4.5").insertTab(nil)
        XCTAssertEqual(effects.settings.flanger.depth, 0.0045, accuracy: 1e-9)
        try type("99").insertTab(nil)
        XCTAssertEqual(effects.settings.flanger.depth, 0.01, accuracy: 1e-9)
        XCTAssertEqual(field.doubleValue, 10, accuracy: 1e-9, "the field shows the clamped value")
        try type("6").insertNewline(nil)
        XCTAssertEqual(effects.settings.flanger.depth, 0.006, accuracy: 1e-9)
        _ = try type("7")
        window.makeFirstResponder(nil)
        XCTAssertEqual(effects.settings.flanger.depth, 0.007, accuracy: 1e-9)
        _ = try type("5")
        presets.selectItem(withTitle: "Jet")
        presets.sendAction(presets.action, to: presets.target)
        XCTAssertEqual(effects.currentPreset(of: .flanger)?.name, "Jet", "a preset picked mid-edit wins")
        XCTAssertEqual(field.doubleValue, 9, accuracy: 1e-9)
        _ = try type("6.5")
        save.performClick(nil)
        XCTAssertEqual(effects.settings.flanger.depth, 0.0065, accuracy: 1e-9, "Save… keeps the value being typed")
        window.endSheet(try XCTUnwrap(window.attachedSheet), returnCode: .alertSecondButtonReturn)
        _ = try type("8")
        window.close()
        XCTAssertEqual(effects.settings.flanger.depth, 0.008, accuracy: 1e-9)
    }

    func testAWindowsDragIsSavedOnceItSettles() throws {
        let suite = "SoundEffectsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = SoundEffectsController(defaults: defaults)
        controller.adjust { $0.echoDelay = 0.7 }
        XCTAssertEqual(SoundEffectsController(defaults: defaults).settings.echoDelay, 0.25, accuracy: 1e-9)
        controller.savePending()
        XCTAssertEqual(SoundEffectsController(defaults: defaults).settings.echoDelay, 0.7, accuracy: 1e-9)
    }

    /// The flanger at its slowest and shallowest, 48 kHz: its read wraps past the line's start within
    /// the first frames (a Float wrap rounded onto the line's end and trapped).
    func testFlangerAtSlowSpeedAndLowDepthStaysInItsLine() {
        var kernel = ModulatedDelayKernel()
        kernel.prepare(sampleRate: 48000, channels: 2)
        let shape = ModulatedDelayKernel.Shape(mix: 0.5, base: Float(SoundEffectSettings.flangerBase), depth: 0.003,
                                               rate: 0.15, feedback: 0.3)
        var left = tone(4096), right = tone(4096)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                kernel.process([l.baseAddress!, r.baseAddress!], frames: 4096, target: shape)
            }
        }
        XCTAssertTrue(left.allSatisfy { $0.isFinite })
    }

    /// A reset empties the lines: a delayed tone rings on as silence-in is still heard, and after
    /// `clear()` the same silence-in gives silence-out.
    func testClearedLinesRingNoMoreEcho() {
        var kernel = ModulatedDelayKernel()
        kernel.prepare(sampleRate: 48000, channels: 1)
        let shape = ModulatedDelayKernel.Shape(mix: 1, base: 0.001, depth: 0.001, rate: 0.25, feedback: 0.6)
        var loud = tone(2048)
        loud.withUnsafeMutableBufferPointer { buffer in kernel.process([buffer.baseAddress!], frames: 2048, target: shape) }
        kernel.clear()
        var silence = [Float](repeating: 0, count: 2048)
        silence.withUnsafeMutableBufferPointer { buffer in kernel.process([buffer.baseAddress!], frames: 2048, target: shape) }
        XCTAssertEqual(silence.map(abs).max() ?? 0, 0, accuracy: 0.000001)
    }
}
