import Accelerate
import AudioToolbox
import os

/// One recording: the tap and the CAF it writes, in the tap's own float format. The IO thread
/// scales each buffer into `scratch` and hands it to `ExtAudioFileWriteAsync`, which is safe there
/// and writes on its own thread.
///
/// Lifetime: the file and the gain sit behind one lock, which the IO thread holds for the whole of a
/// write. `finish()` stops the tap, then takes the file out under that lock before disposing of it,
/// so a write already under way ends first and a later one finds no file. Core Audio's header does
/// not say that `AudioDeviceStop` waits for an IO proc already running, so nothing here relies on
/// it. The IO closure captures `self` unowned: a session is finished, and its IO proc destroyed
/// (`ProcessAudioTap.stop`), before it is released (`AudioRecorder`).
@available(macOS 14.2, *)
final class RecordingSession: @unchecked Sendable {
    let file: URL
    /// `AudioRecorder.gain(forVolume:video:)`, set on main and read on the IO thread.
    var gain: Float {
        get { state.withLockUnchecked { $0.gain } }
        set { state.withLockUnchecked { $0.gain = newValue } }
    }
    private struct State {
        var gain: Float = 1
        /// Open from `init` until `finish()`.
        var output: ExtAudioFileRef?
    }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let tap: ProcessAudioTap
    private let scratch: UnsafeMutableAudioBufferListPointer
    private static let maxFrames = 4096

    init(file: URL) throws {
        self.file = file
        tap = try ProcessAudioTap(role: .recording)
        var client = tap.format
        let interleaved = client.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let channels = Int(client.mChannelsPerFrame)
        let buffers = interleaved ? 1 : channels, perBuffer = interleaved ? channels : 1
        scratch = AudioBufferList.allocate(maximumBuffers: buffers)
        for index in 0..<buffers {
            scratch[index] = AudioBuffer(mNumberChannels: UInt32(perBuffer), mDataByteSize: 0,
                                         mData: UnsafeMutableRawPointer.allocate(byteCount: Self.maxFrames * perBuffer * 4, alignment: 16))
        }
        do {
            var output: ExtAudioFileRef?
            var stored = client
            stored.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
            stored.mBytesPerFrame = UInt32(4 * channels)
            stored.mBytesPerPacket = stored.mBytesPerFrame
            try Self.check(ExtAudioFileCreateWithURL(file as CFURL, kAudioFileCAFType, &stored, nil,
                                                     AudioFileFlags.eraseFile.rawValue, &output), "create file")
            // Held from here, so a failure below closes it in `finish()`.
            state.withLockUnchecked { $0.output = output }
            try Self.check(ExtAudioFileSetProperty(output!, kExtAudioFileProperty_ClientDataFormat,
                                                   UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client), "file format")
            // Primed here, off the IO thread, so the IO thread's writes never allocate.
            try Self.check(ExtAudioFileWriteAsync(output!, 0, nil), "prime file")
            try tap.start { [unowned self] buffers, frames in self.write(buffers, frames: frames) }
        } catch {
            finish()
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// Core Audio's IO thread. The lock is held throughout: `ExtAudioFileWriteAsync` only copies
    /// into the file's own buffer, so the hold is short and never waits on the disk.
    private func write(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        state.withLockUnchecked { state in
            guard let output = state.output else { return }
            write(buffers, frames: frames, to: output, gain: state.gain)
        }
    }

    private func write(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, to output: ExtAudioFileRef, gain: Float) {
        guard buffers.count == scratch.count else { return }
        var gain = gain
        var done = 0
        while done < frames {
            let count = min(frames - done, Self.maxFrames)
            for index in 0..<scratch.count {
                guard let source = buffers[index].mData?.assumingMemoryBound(to: Float.self),
                      let target = scratch[index].mData?.assumingMemoryBound(to: Float.self) else { return }
                let channels = Int(scratch[index].mNumberChannels)
                vDSP_vsmul(source + done * channels, 1, &gain, target, 1, vDSP_Length(count * channels))
                scratch[index].mDataByteSize = UInt32(count * channels * 4)
            }
            ExtAudioFileWriteAsync(output, UInt32(count), scratch.unsafePointer)
            done += count
        }
    }

    /// Stops the tap and closes the file. Safe to call more than once. The file is taken out under
    /// the lock (after any write under way) and closed outside it, as closing flushes to disk.
    func finish() {
        tap.stop()
        let output = state.withLockUnchecked { state -> ExtAudioFileRef? in
            defer { state.output = nil }
            return state.output
        }
        if let output { ExtAudioFileDispose(output) }
    }

    deinit {
        for buffer in scratch { buffer.mData?.deallocate() }
        free(scratch.unsafeMutablePointer)
    }

    private static func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw VisualizationCastError.audioTap(step, status) }
    }
}
