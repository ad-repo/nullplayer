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
    private let bytesPerFrame = 2 * MemoryLayout<Float>.size

    /// The unwrapped player must overrun for every pair, or the pair proves nothing. Once a new
    /// AudioStreaming no longer does, this fails: `StreamRenderHeadroom` can go.
    func testFasterSpeedsStayInsideTheOutputBuffer() throws {
        for rate: Float in [1.05, 1.25, 2, PitchTuningController.maxRate] {
            for frames: UInt32 in [471, 512, 2048] {
                let pair = "\(rate)x, \(frames) frames"
                let unwrapped = AudioPlayer()
                unwrapped.rate = rate
                let overrun = try render(unwrapped, frames: frames).overrun
                XCTAssertGreaterThan(overrun, 0, pair)
                // The scratch buffer holds maxRate times the output.
                let size = Int(frames) * bytesPerFrame
                XCTAssertLessThanOrEqual(size + overrun, size * Int(PitchTuningController.maxRate), pair)

                let player = AudioPlayer()
                StreamRenderHeadroom.install(on: player)
                player.rate = rate
                let wrapped = try render(player, frames: frames)
                XCTAssertEqual(wrapped.overrun, 0, pair)
                XCTAssertEqual(wrapped.statuses, [noErr, noErr, noErr, noErr], pair)
            }
        }
    }

    func testARenderAboveTheUnitsMaximumIsRefused() throws {
        let player = AudioPlayer()
        StreamRenderHeadroom.install(on: player)
        let maximum = try XCTUnwrap(player.outputUnit).auAudioUnit.maximumFramesToRender
        XCTAssertEqual(try render(player, frames: maximum).statuses, [noErr, noErr, noErr, noErr])
        XCTAssertEqual(try render(player, frames: maximum + 1).statuses,
                       Array(repeating: kAudioUnitErr_TooManyFramesToProcess, count: 4))
    }

    func testARenderThatWritesNothingIsSilent() throws {
        let player = AudioPlayer()
        let unit = try XCTUnwrap(player.outputUnit).auAudioUnit
        var renders = 0
        unit.outputProvider = { _, _, _, _, output in
            // Only the first render writes, so later ones would repeat it from the scratch buffer.
            if renders == 0 { memset(output.pointee.mBuffers.mData!, 1, Int(output.pointee.mBuffers.mDataByteSize)) }
            renders += 1
            return noErr
        }
        StreamRenderHeadroom.install(on: player)
        XCTAssertTrue(try render(player, frames: 512).output.allSatisfy { $0 == 0 })
    }

    func testTheRenderedAudioReachesTheOutput() throws {
        let player = AudioPlayer()
        let unit = try XCTUnwrap(player.outputUnit).auAudioUnit
        unit.outputProvider = { _, _, frames, _, output in
            let samples = output.pointee.mBuffers.mData!.assumingMemoryBound(to: Float.self)
            for i in 0 ..< Int(frames) * 2 { samples[i] = Float(i) }
            return noErr
        }
        StreamRenderHeadroom.install(on: player)
        XCTAssertEqual(try render(player, frames: 512).output, (0 ..< 1024).map(Float.init))
    }

    private func render(_ player: AudioPlayer, frames: UInt32) throws
        -> (output: [Float], overrun: Int, statuses: [OSStatus]) {
        let unit = try XCTUnwrap(player.outputUnit).auAudioUnit
        let provider = try XCTUnwrap(unit.outputProvider)
        let size = Int(frames) * bytesPerFrame
        let memory = UnsafeMutableRawPointer.allocate(byteCount: size + guardSize, alignment: 16)
        defer { memory.deallocate() }
        memset(memory, Int32(guardByte), size + guardSize)
        var statuses: [OSStatus] = []
        for _ in 0 ..< 4 {
            var flags = AudioUnitRenderActionFlags()
            var timestamp = AudioTimeStamp()
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 2, mDataByteSize: UInt32(size), mData: memory))
            statuses.append(provider(&flags, &timestamp, frames, 0, &list))
        }
        let tail = UnsafeRawBufferPointer(start: memory + size, count: guardSize)
        let overrun = tail.lastIndex { $0 != guardByte }.map { $0 + 1 } ?? 0
        let output = UnsafeBufferPointer(start: memory.assumingMemoryBound(to: Float.self), count: Int(frames) * 2)
        return (Array(output), overrun, statuses)
    }
}
