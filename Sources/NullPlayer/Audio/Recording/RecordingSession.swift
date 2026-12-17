import Accelerate
import AudioToolbox
import os

/// One recording: the tap and the CAF it writes, in the tap's own float format. The IO thread hands
/// each buffer to a `RecordingWriter`, which scales it and passes it to `ExtAudioFileWriteAsync`.
///
/// Lifetime: the IO proc retains the writer, not the session, so the writer's scratch buffers and
/// file stay valid for as long as the IO proc can run, whatever the session's own release order.
/// `finish()` stops the tap, then takes the file out of the writer before disposing of it, so a
/// write already under way ends first and a later one finds no file.
@available(macOS 14.2, *)
final class RecordingSession: @unchecked Sendable {
    let file: URL
    private let tap: ProcessAudioTap
    /// What the IO thread writes through; its `gain` follows the volume while recording.
    let writer: RecordingWriter

    /// The first error the capture or the file reported, for the caller to show; nil while all is well.
    var failure: OSStatus? { writer.failure }

    init(file: URL, gain: Float) throws {
        self.file = file
        tap = try ProcessAudioTap(role: .recording)
        var client = tap.format
        let interleaved = client.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let channels = Int(client.mChannelsPerFrame)
        writer = RecordingWriter(buffers: interleaved ? 1 : channels, perBuffer: interleaved ? channels : 1, gain: gain)
        do {
            var output: ExtAudioFileRef?
            var stored = client
            stored.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
            stored.mBytesPerFrame = UInt32(4 * channels)
            stored.mBytesPerPacket = stored.mBytesPerFrame
            try Self.check(ExtAudioFileCreateWithURL(file as CFURL, kAudioFileCAFType, &stored, nil,
                                                     AudioFileFlags.eraseFile.rawValue, &output), "create file")
            // Held from here, so a failure below closes it in `finish()`.
            writer.attach(output)
            try Self.check(ExtAudioFileSetProperty(output!, kExtAudioFileProperty_ClientDataFormat,
                                                   UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client), "file format")
            // Primed here, off the IO thread, so the IO thread's writes never allocate.
            try Self.check(ExtAudioFileWriteAsync(output!, 0, nil), "prime file")
            // The gain is set before the first buffer can arrive, so no audio is written at the wrong level.
            let writer = writer
            try tap.start { buffers, frames in writer.write(buffers, frames: frames) }
        } catch {
            finish()
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// Stops the tap and closes the file. Returns the first error the capture or the close reported.
    /// Safe to call more than once.
    @discardableResult
    func finish() -> OSStatus? {
        tap.stop()
        let (output, failure) = writer.detach()
        guard let output else { return failure }
        let closed = ExtAudioFileDispose(output)
        return failure ?? (closed == noErr ? nil : closed)
    }

    private static func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw VisualizationCastError.audioTap(step, status) }
    }
}

/// What the IO thread writes through: the file, the gain, and the scratch buffers the scaled audio
/// goes through. The IO proc holds it strongly, so nothing it reads is freed under it.
@available(macOS 14.2, *)
final class RecordingWriter: @unchecked Sendable {
    private struct State {
        var gain: Float
        /// Open from `attach` until `detach`.
        var output: ExtAudioFileRef?
        /// The first error a write returned: `ExtAudioFileWriteAsync` reports some on a later call.
        var failure: OSStatus?
    }
    private let state: OSAllocatedUnfairLock<State>
    private let scratch: UnsafeMutableAudioBufferListPointer
    private static let maxFrames = 4096
    /// The gain, file and first failure as the IO thread last saw them; touched only by the IO thread
    /// (and by `detach`, once the tap has stopped).
    private var ioGain: Float = 1
    private var ioOutput: ExtAudioFileRef?
    private var ioFailure: OSStatus?

    /// `buffers` buffers of `perBuffer` channels each, as the tap's format lays them out.
    init(buffers: Int, perBuffer: Int, gain: Float) {
        state = OSAllocatedUnfairLock(uncheckedState: State(gain: gain, output: nil, failure: nil))
        scratch = AudioBufferList.allocate(maximumBuffers: buffers)
        for index in 0..<buffers {
            scratch[index] = AudioBuffer(mNumberChannels: UInt32(perBuffer), mDataByteSize: 0,
                                         mData: UnsafeMutableRawPointer.allocate(byteCount: Self.maxFrames * perBuffer * 4, alignment: 16))
        }
    }

    deinit {
        for buffer in scratch { buffer.mData?.deallocate() }
        free(scratch.unsafeMutablePointer)
    }

    /// The gain that undoes the volume, set on main and read on the IO thread.
    var gain: Float {
        get { state.withLockUnchecked { $0.gain } }
        set { state.withLockUnchecked { $0.gain = newValue } }
    }

    /// The first error a write returned, nil while all is well.
    var failure: OSStatus? { state.withLockUnchecked { $0.failure } }

    func attach(_ output: ExtAudioFileRef?) {
        state.withLockUnchecked { $0.output = output }
    }

    /// Takes the file out, and the first error so far. Called after the tap has stopped.
    func detach() -> (ExtAudioFileRef?, OSStatus?) {
        state.withLockUnchecked { state in
            defer { state.output = nil }
            return (state.output, state.failure ?? ioFailure)
        }
    }

    /// Core Audio's IO thread. It only tries the lock: on contention (the gain setter or a failure
    /// read on main) it writes with the gain and file it read last, so no audio is dropped, and a
    /// failure is kept here until the lock is free. Interim: the full fix is a lock-free ring
    /// (`CAudioTapRing`) drained by a consumer thread.
    func write(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        state.withLockIfAvailable { state in
            ioGain = state.gain
            ioOutput = state.output
            if let failure = ioFailure, state.failure == nil { state.failure = failure }
        }
        defer { publishFailure() }
        guard let output = ioOutput, buffers.count == scratch.count else { return }
        var gain = ioGain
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
            let status = ExtAudioFileWriteAsync(output, UInt32(count), scratch.unsafePointer)
            if status != noErr { ioFailure = ioFailure ?? status }
            done += count
        }
    }

    /// Moves the IO thread's first failure into the shared state, if the lock is free.
    private func publishFailure() {
        guard let failure = ioFailure else { return }
        state.withLockIfAvailable { state in state.failure = state.failure ?? failure }
    }
}
