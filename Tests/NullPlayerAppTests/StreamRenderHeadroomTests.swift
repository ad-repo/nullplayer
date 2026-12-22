import AudioStreaming
import AVFoundation
import XCTest
@testable import NullPlayer

/// Above 1× AudioStreaming writes more input than output into the output unit's buffer. These call
/// the unit's own render callback with a buffer followed by guard bytes, as the hardware would.
/// They fail when an AudioStreaming upgrade moves that callback, which would bring the overrun back.
final class StreamRenderHeadroomTests: XCTestCase {
    private let guardByte: UInt8 = 0xA5
    private let guardSize = 256 * 1024

    func testFasterSpeedsStayInsideTheOutputBuffer() throws {
        for rate: Float in [1.05, 1.25, 2, PitchTuningController.maxRate] {
            for frames: UInt32 in [471, 512, 4096] {
                let player = AudioPlayer()
                StreamRenderHeadroom.install(on: player)
                player.rate = rate
                XCTAssertEqual(try bytesWrittenPastTheEnd(of: player, frames: frames), 0,
                               "\(rate)x, \(frames) frames")
            }
        }
    }

    /// Without the headroom the library does overrun. Once a new version no longer does, this fails:
    /// `StreamRenderHeadroom` can go.
    func testTheLibraryStillNeedsTheHeadroom() throws {
        let player = AudioPlayer()
        player.rate = 1.05
        XCTAssertGreaterThan(try bytesWrittenPastTheEnd(of: player, frames: 512), 0)
    }

    func testTheOutputIsSilentWithNothingPlaying() throws {
        let player = AudioPlayer()
        StreamRenderHeadroom.install(on: player)
        XCTAssertTrue(try render(player, frames: 512).output.allSatisfy { $0 == 0 })
    }

    func testTheRenderedAudioReachesTheOutput() throws {
        let player = AudioPlayer()
        let unit = try XCTUnwrap(StreamOutputRouting.outputUnit(of: player)).auAudioUnit
        unit.outputProvider = { _, _, frames, _, output in
            let samples = output.pointee.mBuffers.mData!.assumingMemoryBound(to: Float.self)
            for i in 0 ..< Int(frames) * 2 { samples[i] = Float(i) }
            return noErr
        }
        StreamRenderHeadroom.install(on: player)
        XCTAssertEqual(try render(player, frames: 512).output, (0 ..< 1024).map(Float.init))
    }

    private func bytesWrittenPastTheEnd(of player: AudioPlayer, frames: UInt32) throws -> Int {
        try render(player, frames: frames).overrun
    }

    private func render(_ player: AudioPlayer, frames: UInt32) throws -> (output: [Float], overrun: Int) {
        let unit = try XCTUnwrap(StreamOutputRouting.outputUnit(of: player)).auAudioUnit
        let provider = try XCTUnwrap(unit.outputProvider)
        let size = Int(frames) * 2 * MemoryLayout<Float>.size
        let memory = UnsafeMutableRawPointer.allocate(byteCount: size + guardSize, alignment: 16)
        defer { memory.deallocate() }
        memset(memory, Int32(guardByte), size + guardSize)
        for _ in 0 ..< 4 {
            var flags = AudioUnitRenderActionFlags()
            var timestamp = AudioTimeStamp()
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 2, mDataByteSize: UInt32(size), mData: memory))
            _ = provider(&flags, &timestamp, frames, 0, &list)
        }
        let tail = UnsafeRawBufferPointer(start: memory + size, count: guardSize)
        let overrun = tail.lastIndex { $0 != guardByte }.map { $0 + 1 } ?? 0
        let output = UnsafeBufferPointer(start: memory.assumingMemoryBound(to: Float.self), count: Int(frames) * 2)
        return (Array(output), overrun)
    }
}
