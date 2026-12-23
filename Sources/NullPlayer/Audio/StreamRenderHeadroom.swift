import AVFoundation
import AudioStreaming

/// Gives AudioStreaming room for the input it renders when the playback speed is not 1×.
///
/// AudioStreaming's engine can then ask for more input frames than it outputs, and the library
/// (1.4.4 to 1.5.1) writes them into the output unit's own buffer, which only holds the output.
/// Above 1× every render writes past its end; below 1× a few do, depending on the audio. From 1.25×
/// that crashed the app as soon as a stream started; nearer 1× it can crash later (#1177). The library
/// is handed a larger buffer here, and only the output is copied back.
enum StreamRenderHeadroom {
    /// Call once per player, before it plays: the output unit reads its provider on the audio thread.
    /// This relies on `AudioPlayer.init` creating the unit synchronously; nothing installs it later.
    static func install(on player: AudioPlayer) {
        guard let unit = player.outputUnit?.auAudioUnit,
              let provider = unit.outputProvider else {
            NSLog("StreamRenderHeadroom: AudioStreaming's render callback not found; "
                + "streams can crash when the speed is not 1x")
            return
        }
        // Read once, before routing: a device can lower the unit's maximum, but AudioStreaming's engine
        // keeps this one (8192) and renders nothing above it.
        let maxOutputSize = Int(unit.maximumFramesToRender) * bytesPerFrame
        // Room for the fastest speed's input. The engine has only been measured asking for up to half
        // of that maximum at once, but Apple documents no such limit.
        let scratch = Scratch(byteCount: maxOutputSize * Int(PitchTuningController.maxRate.rounded(.up)))

        unit.outputProvider = { flags, timestamp, frames, bus, output in
            let buffer = output.pointee.mBuffers
            guard let destination = buffer.mData else { return kAudio_ParamError }
            let size = Int(buffer.mDataByteSize)
            guard size <= maxOutputSize else { return kAudioUnitErr_TooManyFramesToProcess }
            memset(scratch.memory, 0, size)
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: buffer.mNumberChannels,
                mDataByteSize: buffer.mDataByteSize,
                mData: scratch.memory))
            let status = provider(flags, timestamp, frames, bus, &list)
            memcpy(destination, scratch.memory, size)
            return status
        }
    }

    /// AudioStreaming renders interleaved stereo Float32.
    private static let bytesPerFrame = 2 * MemoryLayout<Float>.size

    /// Owned by the provider closure, so it lives as long as the unit can call it.
    private final class Scratch {
        let memory: UnsafeMutableRawPointer

        init(byteCount: Int) {
            memory = .allocate(byteCount: byteCount, alignment: 16)
        }

        deinit { memory.deallocate() }
    }
}
