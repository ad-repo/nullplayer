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

    /// A model finds a row by its path, so the Effects menu's rows must not share one: Flanger's Depth
    /// and Feedback each have a Low, and their titles say which.
    @MainActor func testEffectsMenuPathsAreDistinct() {
        let paths = MCPMenu.entries(ContextMenuBuilder.buildEffectsMenu(), includeDisabled: true).map(\.path)
        XCTAssertEqual(Set(paths).count, paths.count)
        XCTAssertTrue(paths.contains { $0.hasSuffix("Depth Low") })
    }
}
