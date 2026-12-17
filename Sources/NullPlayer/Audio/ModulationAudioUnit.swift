import AVFoundation
import os

/// A delay line swept by a slow sine: a flanger at 1–10 ms with feedback, a chorus at 15–30 ms with
/// none. Each channel has its own line; the right one's sweep runs `spread` of a cycle behind.
struct ModulatedDelayKernel {
    struct Shape: Equatable {
        /// 0 is dry and skips the line; 1 is the delayed signal alone.
        var mix: Float = 0
        /// The shortest delay and how far the sweep reaches past it, in seconds.
        var base: Float = 0.001
        var depth: Float = 0.005
        var rate: Float = 0.25
        var feedback: Float = 0
        var spread: Float = 0
    }

    /// The longest delay any shape reaches (a chorus's 15 + 15 ms), with room for the interpolation.
    static let maximumDelay: Double = 0.04

    /// One line per channel, end to end in a single buffer, so a block reads it through one pointer.
    private var storage: [Float] = []
    private var length = 0
    private var channelCount = 0
    private var write = 0
    private var phase: Float = 0
    private var mix: Float = 0
    private var base: Float = 0
    private var depth: Float = 0
    private var sampleRate: Float = 44100

    mutating func prepare(sampleRate: Double, channels: Int) {
        self.sampleRate = Float(sampleRate)
        length = Int(Self.maximumDelay * sampleRate) + 4
        channelCount = channels
        storage = Array(repeating: 0, count: length * channels)
        write = 0
        phase = 0
        mix = 0
    }

    var isDry: Bool { mix == 0 }

    /// Empties the lines, so a reset leaves no echo to ring on.
    mutating func clear() {
        storage.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
    }

    mutating func process(_ channels: [UnsafeMutablePointer<Float>], frames: Int, target: Shape) {
        guard channelCount > 0, channels.count <= channelCount else { return }
        if mix == 0, target.mix == 0 { return }
        if mix == 0 { // waking: no stale echo from the last time it ran
            clear()
            base = target.base
            depth = target.depth
        }
        // The state the block advances, in locals: the lines are borrowed for the whole block.
        var mix = self.mix, base = self.base, depth = self.depth, write = self.write, phase = self.phase
        let sampleRate = self.sampleRate, length = self.length
        let mixStep = 1 / (0.02 * sampleRate) // 20 ms full-scale ramp
        let glide = 1 / (0.05 * sampleRate) // a depth or speed change slides, never clicks
        let phaseStep = target.rate / sampleRate
        let feedback = max(-0.9, min(0.9, target.feedback))
        storage.withUnsafeMutableBufferPointer { storage in
            guard let lines = storage.baseAddress else { return }
            for frame in 0..<frames {
                mix += max(-mixStep, min(mixStep, target.mix - mix))
                base += glide * (target.base - base)
                depth += glide * (target.depth - depth)
                for channel in channels.indices {
                    let line = lines + channel * length
                    let lfo = 0.5 - 0.5 * cos(2 * Float.pi * (phase + target.spread * Float(channel)))
                    let delay = min(Float(length - 2), (base + depth * lfo) * sampleRate)
                    // Double: a Float read a hair under 0 plus the length rounds up to the length itself.
                    var read = Double(write) - Double(delay)
                    if read < 0 { read += Double(length) }
                    let index = Int(read)
                    let fraction = Float(read - Double(index))
                    let wet = line[index] + fraction * (line[(index + 1) % length] - line[index])
                    let dry = channels[channel][frame]
                    line[write] = dry + feedback * wet
                    channels[channel][frame] = dry + mix * (wet - dry)
                }
                write = (write + 1) % length
                phase += phaseStep
                if phase >= 1 { phase -= 1 }
            }
        }
        self.mix = mix; self.base = base; self.depth = depth; self.write = write; self.phase = phase
    }
}

/// The flanger, then the chorus, in one unit per graph. Control writes use a lock; rendering only
/// tries it and keeps its previous shapes on contention, never waiting on the UI thread.
final class ModulationAudioUnit: AUAudioUnit, HostedEffectUnit, @unchecked Sendable {
    // The four-character codes: 'npmd' (this effect) and 'Null' (NullPlayer, the manufacturer every
    // one of its units shares).
    static let component = AudioComponentDescription(componentType: kAudioUnitType_Effect,
        componentSubType: 0x6e706d64, componentManufacturer: 0x4e756c6c,
        componentFlags: 0, componentFlagsMask: 0)
    static let displayName = "NullPlayer: Flanger and Chorus"

    static func makeNode() -> AVAudioUnitEffect { HostedEffectNode.make(Self.self) }

    /// The shapes the control thread wrote, and how many resets it asked for: a render that sees a new
    /// count clears its lines.
    private struct Shapes {
        var flanger = ModulatedDelayKernel.Shape()
        var chorus = ModulatedDelayKernel.Shape()
        var resets = 0
    }
    private var input: AUAudioUnitBus!
    private var output: AUAudioUnitBus!
    private var inputs: AUAudioUnitBusArray!
    private var outputs: AUAudioUnitBusArray!
    private var scratch: AVAudioPCMBuffer?
    private let control = OSAllocatedUnfairLock(initialState: Shapes())
    private var renderTarget = Shapes()
    private var renderResets = 0
    private var flanger = ModulatedDelayKernel()
    private var chorus = ModulatedDelayKernel()
    private var channelPointers: [UnsafeMutablePointer<Float>] = []

    func setShapes(flanger: ModulatedDelayKernel.Shape, chorus: ModulatedDelayKernel.Shape) {
        control.withLock { $0.flanger = flanger; $0.chorus = chorus }
    }

    /// Clears both lines on the next render, so no echo rings on after a stop.
    override func reset() {
        super.reset()
        control.withLock { $0.resets += 1 }
    }

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        try super.init(componentDescription: componentDescription, options: options)
        // A placeholder: the host sets each bus's format when it connects the node, and
        // `allocateRenderResources` reads the rate from there.
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        input = try AUAudioUnitBus(format: format)
        output = try AUAudioUnitBus(format: format)
        inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [input])
        outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [output])
    }

    override var inputBusses: AUAudioUnitBusArray { inputs }
    override var outputBusses: AUAudioUnitBusArray { outputs }

    override func allocateRenderResources() throws {
        guard input.format == output.format,
              input.format.commonFormat == .pcmFormatFloat32, !input.format.isInterleaved,
              let buffer = AVAudioPCMBuffer(pcmFormat: input.format,
                                           frameCapacity: maximumFramesToRender) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        scratch = buffer
        let channels = Int(input.format.channelCount)
        flanger.prepare(sampleRate: input.format.sampleRate, channels: channels)
        chorus.prepare(sampleRate: input.format.sampleRate, channels: channels)
        channelPointers.reserveCapacity(channels)
        renderTarget = Shapes()
        try super.allocateRenderResources()
    }

    override func deallocateRenderResources() {
        super.deallocateRenderResources()
        scratch = nil
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        { [self] flags, timestamp, frames, _, data, _, pull in
            guard let pull, let scratch, frames <= scratch.frameCapacity else {
                return kAudioUnitErr_TooManyFramesToProcess
            }
            let buffers = UnsafeMutableAudioBufferListPointer(data)
            let backing = UnsafeMutableAudioBufferListPointer(scratch.mutableAudioBufferList)
            guard buffers.count == backing.count else { return kAudioUnitErr_FormatNotSupported }
            for index in buffers.indices {
                if buffers[index].mData == nil { buffers[index].mData = backing[index].mData }
                buffers[index].mDataByteSize = frames * UInt32(MemoryLayout<Float>.size)
            }
            let status = pull(flags, timestamp, frames, 0, data)
            guard status == noErr else { return status }
            if let value = control.withLockIfAvailable({ $0 }) {
                renderTarget = value
                if value.resets != renderResets {
                    renderResets = value.resets
                    flanger.clear()
                    chorus.clear()
                }
            }
            // Both dry: nothing to write, so the output stays the input and no pointers are gathered.
            if renderTarget.flanger.mix == 0, renderTarget.chorus.mix == 0, flanger.isDry, chorus.isDry { return noErr }
            channelPointers.removeAll(keepingCapacity: true)
            for buffer in buffers {
                guard let pointer = buffer.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
                channelPointers.append(pointer)
            }
            // A line's tail rings on after the source goes quiet.
            flags.pointee.remove(.unitRenderAction_OutputIsSilence)
            flanger.process(channelPointers, frames: Int(frames), target: renderTarget.flanger)
            chorus.process(channelPointers, frames: Int(frames), target: renderTarget.chorus)
            return noErr
        }
    }
}
