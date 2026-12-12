import XCTest
@testable import NullPlayer

/// The recorder's format choice and level compensation, and AIMP's Record key reaching it.
final class AudioRecorderTests: XCTestCase {
    func testFormatsRoundTripAndEncodeArgs() {
        for format in RecordingFormat.allCases { XCTAssertEqual(RecordingFormat(saved: format.savedName), format) }
        XCTAssertNil(RecordingFormat(saved: "mp3:999"))
        XCTAssertNil(RecordingFormat(saved: "flac:320"), "a lossless type has no bitrate")
        XCTAssertEqual(RecordingFormat(codec: .mp3, kbps: 192).ffmpegArgs, ["-c:a", "libmp3lame", "-b:a", "192k"])
        XCTAssertEqual(RecordingFormat(codec: .flac, kbps: 320).ffmpegArgs, ["-c:a", "flac"])
        XCTAssertEqual(RecordingFormat(codec: .alac).fileExtension, "m4a")
        XCTAssertEqual(RecordingFormat(codec: .flac).fileExtension, "flac")
        // A change of type keeps the bitrate where the new type offers it, else takes its best.
        XCTAssertEqual(RecordingFormat(codec: .aac, kbps: 192).kbps, 192)
        XCTAssertEqual(RecordingFormat(codec: .aac, kbps: 320).kbps, 256)
        XCTAssertEqual(RecordingFormat(codec: .mp3, kbps: nil).kbps, 320)
    }

    func testGainUndoesTheVolumeLinearlyAndAVideosCubed() {
        XCTAssertEqual(AudioRecorder.gain(forVolume: 1, video: false), 1)
        XCTAssertEqual(AudioRecorder.gain(forVolume: 0.4, video: false), 2.5, accuracy: 1e-6)
        XCTAssertEqual(AudioRecorder.gain(forVolume: 0, video: false), 20)
        XCTAssertEqual(AudioRecorder.gain(forVolume: 1, video: true), 1)
        XCTAssertEqual(AudioRecorder.gain(forVolume: 0.5, video: true), 8, accuracy: 1e-5)
    }

    func testEffectsOffAddNothing() {
        XCTAssertEqual(RecordingEffects().ffmpegArgs, [])
        let hissOnly = RecordingEffects(cassette: .heavy, tapeHiss: false, wowAndFlutter: false, removeHiss: .off).ffmpegArgs
        XCTAssertFalse(hissOnly.contains("lavfi"), "no hiss input when Tape Hiss is off")
        XCTAssertFalse(hissOnly.joined().contains("vibrato"), "no wobble when Wow & Flutter is off")
    }

    /// Every effect setting is a graph ffmpeg accepts, every type and bitrate an encoder it has,
    /// and a recording comes out of each.
    func testEveryEffectSettingEncodes() throws {
        guard let ffmpeg = StreamRipper.resolveTool("ffmpeg") else { throw XCTSkip("ffmpeg not installed") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AudioRecorderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var settings: [RecordingEffects] = []
        for cassette in RecordingEffects.Level.allCases {
            for removeHiss in RecordingEffects.Level.allCases {
                settings.append(RecordingEffects(cassette: cassette, removeHiss: removeHiss))
            }
        }
        settings += [RecordingEffects(cassette: .medium, tapeHiss: false), RecordingEffects(cassette: .medium, wowAndFlutter: false)]
        // Every type and bitrate too, with the effects off.
        let runs = settings.map { (RecordingFormat(codec: .mp3, kbps: 128), $0) } + RecordingFormat.allCases.map { ($0, RecordingEffects()) }
        for (index, (format, effects)) in runs.enumerated() {
            let caf = folder.appendingPathComponent("take\(index).caf")
            // A float CAF, as the recorder writes: one second of a tone.
            let made = try RipProcess.run(ffmpeg, ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "sine=f=440:d=1:r=48000",
                                                   "-ac", "2", "-c:a", "pcm_f32le", caf.path])
            XCTAssertEqual(made.status, 0, made.stderr)
            let out = AudioRecorder.encode(caf, to: format, effects: effects)
            XCTAssertNotNil(out, "\(format.savedName) \(effects) did not encode")
            XCTAssertEqual(out?.pathExtension, format.fileExtension)
            XCTAssertFalse(FileManager.default.fileExists(atPath: caf.path), "the CAF goes once encoded")
        }
    }

    func testRecordKeyIsHandledAndLitWhileRecording() {
        XCTAssertEqual(AIMPAction("acPlayerRadioCapture"), .playerRadioCapture)
        XCTAssertEqual(AIMPAction("acPlayerRadioCaptureSingleTrack"), .playerRadioCapture)
        XCTAssertTrue(AIMPAction.playerRadioCapture.isHandled)
        XCTAssertTrue(AIMPAction.playerRadioCapture.needsUserInput)
        var host = AIMPSkinHostState()
        XCTAssertEqual(AIMPSkinSource("acPlayerRadioCapture", "Action", names: .init()), .value(1))
        XCTAssertEqual(host.pin("acPlayerRadioCapture", "State"), 0)
        host.player.recording = true
        XCTAssertEqual(host.pin("acPlayerRadioCapture", "State"), 1)
    }
}
