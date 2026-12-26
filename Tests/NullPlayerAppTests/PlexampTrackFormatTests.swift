import AVFoundation
import XCTest
@testable import NullPlayer

/// P22: a local file's codec, bit depth and rate come from the file itself.
final class PlexampTrackFormatTests: XCTestCase {
    private func write(_ name: String, settings: [String: Any]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("plexamp-format-\(name)")
        try? FileManager.default.removeItem(at: url)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        try file.write(from: buffer)
        return url
    }

    func testAWavReadsAs16BitPCM() throws {
        let url = try write("a.wav", settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
                                                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false])
        let f = try XCTUnwrap(PlexampSkinTrackDetails.fileFormat(url))
        XCTAssertEqual(f.codec, "WAV"); XCTAssertEqual(f.bitDepth, 16); XCTAssertEqual(f.sampleRate, 48_000)
        XCTAssertTrue(PlexampSkinTrackDetails.isLossless(codec: f.codec, url: url, bitrate: nil))
    }

    func testAnALACFileReadsItsSourceDepth() throws {
        let url = try write("a.m4a", settings: [AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
                                                AVEncoderBitDepthHintKey: 24])
        let f = try XCTUnwrap(PlexampSkinTrackDetails.fileFormat(url))
        XCTAssertEqual(f.codec, "ALAC"); XCTAssertEqual(f.bitDepth, 24)
        XCTAssertTrue(PlexampSkinTrackDetails.isLossless(codec: f.codec, url: url, bitrate: nil), "lossless by its codec, whatever its bitrate")
    }

    func testAFileAudioToolboxCannotOpenFallsBack() {
        XCTAssertNil(PlexampSkinTrackDetails.fileFormat(URL(fileURLWithPath: "/nonexistent.opus")))
    }
}
