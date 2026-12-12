import Accelerate
import AppKit
import AudioToolbox

extension Notification.Name {
    /// A recording started, stopped or failed to start (`AudioRecorder.isRecording`).
    static let audioRecorderStateChanged = Notification.Name("AudioRecorderStateChanged")
}

/// The file type and bitrate a recording is encoded to when it stops (ffmpeg). A lossless type
/// has no bitrate.
struct RecordingFormat: Hashable {
    enum Codec: String, CaseIterable {
        case mp3, aac, flac, alac

        var title: String {
            switch self {
            case .mp3: "MP3"
            case .aac: "AAC"
            case .flac: "FLAC"
            case .alac: "Apple Lossless"
            }
        }

        /// The kbps it offers, best first; none for a lossless type.
        var bitrates: [Int] {
            switch self {
            case .mp3: [320, 256, 192, 128]
            case .aac: [256, 192, 128]
            case .flac, .alac: []
            }
        }
    }

    let codec: Codec
    /// nil for a lossless type.
    let kbps: Int?

    /// `kbps` if the type offers it, else its best: a change of type keeps the bitrate where it can.
    init(codec: Codec, kbps: Int? = nil) {
        self.codec = codec
        self.kbps = kbps.flatMap { codec.bitrates.contains($0) ? $0 : nil } ?? codec.bitrates.first
    }

    /// Every type at every bitrate it offers.
    static var allCases: [RecordingFormat] {
        Codec.allCases.flatMap { codec in
            codec.bitrates.isEmpty ? [RecordingFormat(codec: codec)] : codec.bitrates.map { RecordingFormat(codec: codec, kbps: $0) }
        }
    }

    private static let defaultsKey = "recording.format"

    static var saved: RecordingFormat {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(RecordingFormat.init(saved:)) ?? RecordingFormat(codec: .mp3) }
        set { UserDefaults.standard.set(newValue.savedName, forKey: defaultsKey) }
    }

    init?(saved: String) {
        guard let format = Self.allCases.first(where: { $0.savedName == saved }) else { return nil }
        self = format
    }

    var savedName: String { kbps.map { "\(codec.rawValue):\($0)" } ?? codec.rawValue }

    var fileExtension: String {
        switch codec {
        case .mp3: "mp3"
        case .aac, .alac: "m4a"
        case .flac: "flac"
        }
    }

    var ffmpegArgs: [String] {
        let bitrate = kbps.map { ["-b:a", "\($0)k"] } ?? []
        switch codec {
        case .mp3: return ["-c:a", "libmp3lame"] + bitrate
        case .aac: return ["-c:a", "aac"] + bitrate
        case .flac: return ["-c:a", "flac"]
        case .alac: return ["-c:a", "alac"]
        }
    }
}

/// What ffmpeg does to a recording as it encodes it, set in the Recording menu before recording.
struct RecordingEffects: Equatable {
    enum Level: Int, CaseIterable {
        case off, light, medium, heavy
        var title: String { ["Off", "Light", "Medium", "Heavy"][rawValue] }
    }

    /// A Type I cassette: a head bump, the top end rolled off, soft tape saturation, and unless
    /// turned off, wow (0.6 Hz) and flutter (7 Hz) and pink tape hiss. Heavier is a worn tape.
    var cassette = Level.off
    var tapeHiss = true
    var wowAndFlutter = true
    /// Steady broadband hiss taken out (`afftdn`), before any cassette hiss goes in: for a real
    /// tape being recorded.
    var removeHiss = Level.off

    static var saved: RecordingEffects {
        get {
            let defaults = UserDefaults.standard
            return RecordingEffects(cassette: Level(rawValue: defaults.integer(forKey: "recording.cassette")) ?? .off,
                                    tapeHiss: defaults.object(forKey: "recording.tapeHiss") as? Bool ?? true,
                                    wowAndFlutter: defaults.object(forKey: "recording.wowAndFlutter") as? Bool ?? true,
                                    removeHiss: Level(rawValue: defaults.integer(forKey: "recording.removeHiss")) ?? .off)
        }
        set {
            let defaults = UserDefaults.standard
            defaults.set(newValue.cassette.rawValue, forKey: "recording.cassette")
            defaults.set(newValue.tapeHiss, forKey: "recording.tapeHiss")
            defaults.set(newValue.wowAndFlutter, forKey: "recording.wowAndFlutter")
            defaults.set(newValue.removeHiss.rawValue, forKey: "recording.removeHiss")
        }
    }

    static func update(_ change: (inout RecordingEffects) -> Void) {
        var effects = saved
        change(&effects)
        saved = effects
    }

    /// ffmpeg's arguments between the CAF's `-i` and the codec's: the hiss source as a second
    /// input when the cassette adds hiss, then the graph. Empty with every effect off.
    var ffmpegArgs: [String] {
        var chain: [String] = []
        if removeHiss != .off { chain.append("afftdn=nr=\([0, 6, 12, 24][removeHiss.rawValue]):nf=-60:tn=1") }
        guard cassette != .off else { return chain.isEmpty ? [] : ["-filter_complex", "[0:a]" + chain.joined(separator: ",")] }
        // Light, Medium, Heavy.
        let index = cassette.rawValue - 1
        let lowpass = [15_000, 12_500, 9_000][index]
        chain += ["highpass=f=35", "equalizer=f=90:t=q:w=1.2:g=\([1.5, 2.5, 4][index])", "lowpass=f=\(lowpass):p=2",
                  "asoftclip=type=tanh:threshold=\([0.95, 0.9, 0.75][index])"]
        if wowAndFlutter {
            chain += ["vibrato=f=0.6:d=\([0.02, 0.04, 0.08][index])", "vibrato=f=7:d=\([0.008, 0.015, 0.03][index])"]
        }
        let graph = "[0:a]" + chain.joined(separator: ",")
        guard tapeHiss else { return ["-filter_complex", graph] }
        // Pink noise about 71, 65 and 57 dB down.
        return ["-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=\([0.002, 0.004, 0.01][index])",
                "-filter_complex", graph + "[tape];[1:a]lowpass=f=\(lowpass),aformat=channel_layouts=stereo[hiss];"
                    + "[tape][hiss]amix=inputs=2:normalize=0:duration=first"]
    }
}

/// A tape deck in the stereo: records whatever NullPlayer plays (local files, streams, radio and
/// video audio, after the EQ and effects) from a tap on the app's own output (`ProcessAudioTap`),
/// at line level: each buffer is divided by the gain the volume put on it. A pause records
/// silence; casting stops local audio, so nothing is recorded meanwhile. Stop encodes it (ffmpeg,
/// `RecordingFormat.saved`, through `RecordingEffects.saved`) into `folder` and opens the
/// tag dialog. AIMP's Record key drives it.
@MainActor
final class AudioRecorder {
    static let shared = AudioRecorder()

    /// What undoes the volume on what the tap hears. The engines apply it as is; VLC (a video)
    /// applies it cubed (measured 2026-12-12: a −36.4 dB tone recorded 13.0 dB down at 60% and
    /// 31.1 dB at 30%, against 13.3 and 31.4 for v³). The volume counts as no lower than 0.05.
    nonisolated static func gain(forVolume volume: Float, video: Bool) -> Float {
        let volume = max(volume, 0.05)
        return 1 / (video ? volume * volume * volume : volume)
    }

    private static var currentGain: Float {
        gain(forVolume: WindowManager.shared.audioEngine.volume, video: WindowManager.shared.isVideoActivePlayback)
    }

    /// Where recordings are saved: chosen in the Recording menu, `~/Music/NullPlayer Recordings` until then.
    static var folder: URL {
        get {
            UserDefaults.standard.string(forKey: folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("NullPlayer Recordings", isDirectory: true)
        }
        set { UserDefaults.standard.set(newValue.path, forKey: folderKey) }
    }
    private static let folderKey = "recording.folder"
    private static let addToLibraryKey = "recording.addToLibrary"

    private var session: AnyObject?
    /// Moves with each start and stop, so a start that lands after a stop is torn down.
    private var generation = 0
    private var starting = false
    private var volumeTimer: Timer?

    var isRecording: Bool { session != nil }

    private init() {
        // A quit finalizes the recording as it is, left as CAF: no encode holds up the quit.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { AudioRecorder.shared.stop(showDialog: false) }
        }
    }

    func toggle() { isRecording || starting ? stop() : start() }

    private func start() {
        guard #available(macOS 14.2, *) else {
            return Self.alert("Recording Not Available", "Recording needs macOS 14.2 or later.")
        }
        generation += 1
        starting = true
        let myGeneration = generation
        let file: URL
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            file = Self.folder.appendingPathComponent("Recording \(Self.stamp.string(from: Date())).caf")
        } catch {
            starting = false
            return Self.alert("Recording Not Started", error.localizedDescription)
        }
        // The first tap shows macOS's System Audio Recording prompt and blocks about 5 s.
        Task.detached {
            let result = Result { try RecordingSession(file: file) }
            await MainActor.run { AudioRecorder.shared.started(result, generation: myGeneration) }
        }
    }

    @available(macOS 14.2, *)
    private func started(_ result: Result<RecordingSession, Error>, generation myGeneration: Int) {
        switch result {
        case .success(let recording):
            guard generation == myGeneration else {
                recording.finish()
                try? FileManager.default.removeItem(at: recording.file)
                return
            }
            starting = false
            session = recording
            recording.gain = Self.currentGain
            // ponytail: the volume is polled; a level step can be heard while the knob moves, or
            // as playback passes between a video and audio.
            volumeTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated { recording.gain = Self.currentGain }
            }
        case .failure(let error):
            guard generation == myGeneration else { return }
            starting = false
            Self.alert("Recording Not Started", error.localizedDescription)
        }
        NotificationCenter.default.post(name: .audioRecorderStateChanged, object: nil)
    }

    /// Ends the recording, if one is running or starting. With `showDialog`, it is encoded and its
    /// tag dialog opens; without (a quit), it is left as CAF.
    func stop(showDialog: Bool = true) {
        generation += 1
        let wasStarting = starting
        starting = false
        guard #available(macOS 14.2, *), let recording = session as? RecordingSession else {
            if wasStarting { NotificationCenter.default.post(name: .audioRecorderStateChanged, object: nil) }
            return
        }
        session = nil
        volumeTimer?.invalidate()
        volumeTimer = nil
        recording.finish()
        NotificationCenter.default.post(name: .audioRecorderStateChanged, object: nil)
        guard showDialog else { return }
        let caf = recording.file, format = RecordingFormat.saved, effects = RecordingEffects.saved
        DispatchQueue.global(qos: .userInitiated).async {
            let encoded = Self.encode(caf, to: format, effects: effects)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let encoded else {
                        return Self.alert("Recording Kept as CAF",
                                          "It could not be encoded (is ffmpeg installed?), so it is still at \(caf.path).")
                    }
                    RipTagsPanel(file: encoded, jobID: "recording", addToLibraryKey: Self.addToLibraryKey).show()
                }
            }
        }
    }

    /// The CAF encoded beside itself, then deleted; nil, and the CAF kept, if ffmpeg is missing or fails.
    nonisolated static func encode(_ caf: URL, to format: RecordingFormat, effects: RecordingEffects) -> URL? {
        guard let ffmpeg = StreamRipper.resolveTool("ffmpeg") else { return nil }
        let out = caf.deletingPathExtension().appendingPathExtension(format.fileExtension)
        let result = try? RipProcess.run(ffmpeg, ["-nostdin", "-y", "-v", "error", "-i", caf.path]
                                            + effects.ffmpegArgs + format.ffmpegArgs + [out.path])
        guard result?.status == 0 else {
            NSLog("AudioRecorder: encode failed — %@", StreamRipper.redacted(result?.stderr ?? "ffmpeg did not run"))
            try? FileManager.default.removeItem(at: out)
            return nil
        }
        try? FileManager.default.removeItem(at: caf)
        return out
    }

    /// Recording ▸: the file type, the effects and their strength, and the folder, each set
    /// before a recording.
    static func settingsMenuItem() -> NSMenuItem {
        let submenu = NSMenu()
        let format = RecordingFormat.saved
        let types = NSMenu()
        for codec in RecordingFormat.Codec.allCases {
            let item = ClosureMenuItem(title: codec.title) { RecordingFormat.saved = RecordingFormat(codec: codec, kbps: format.kbps) }
            item.state = codec == format.codec ? .on : .off
            types.addItem(item)
        }
        submenu.addItem(submenuItem("File Type", types))
        // A lossless type has no bitrate: the item stays, greyed out, with no submenu.
        let bitrates = NSMenu()
        for kbps in format.codec.bitrates {
            let item = ClosureMenuItem(title: "\(kbps) kbps") { RecordingFormat.saved = RecordingFormat(codec: format.codec, kbps: kbps) }
            item.state = kbps == format.kbps ? .on : .off
            bitrates.addItem(item)
        }
        submenu.addItem(format.kbps == nil ? NSMenuItem(title: "Bitrate", action: nil, keyEquivalent: "")
                                           : submenuItem("Bitrate", bitrates))
        submenu.addItem(.separator())
        let effects = RecordingEffects.saved
        let cassette = levelsMenu(effects.cassette) { level in RecordingEffects.update { $0.cassette = level } }
        cassette.addItem(.separator())
        let hiss = ClosureMenuItem(title: "Tape Hiss") { RecordingEffects.update { $0.tapeHiss.toggle() } }
        hiss.state = effects.tapeHiss ? .on : .off
        let wobble = ClosureMenuItem(title: "Wow & Flutter") { RecordingEffects.update { $0.wowAndFlutter.toggle() } }
        wobble.state = effects.wowAndFlutter ? .on : .off
        cassette.addItem(hiss)
        cassette.addItem(wobble)
        submenu.addItem(submenuItem("Cassette Effect", cassette))
        submenu.addItem(submenuItem("Remove Hiss", levelsMenu(effects.removeHiss) { level in
            RecordingEffects.update { $0.removeHiss = level }
        }))
        submenu.addItem(.separator())
        submenu.addItem(ClosureMenuItem(title: "Save To: \(folder.lastPathComponent)…") { chooseFolder() })
        return submenuItem("Recording", submenu)
    }

    private static func levelsMenu(_ current: RecordingEffects.Level,
                                   choose: @escaping @MainActor (RecordingEffects.Level) -> Void) -> NSMenu {
        let menu = NSMenu()
        for level in RecordingEffects.Level.allCases {
            let item = ClosureMenuItem(title: level.title) { choose(level) }
            item.state = level == current ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private static func submenuItem(_ title: String, _ submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    private static func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Save Recordings To"
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter
    }()

    private static func alert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}

/// One recording: the tap and the CAF it writes, in the tap's own float format. The IO thread
/// scales each buffer into `scratch` and hands it to `ExtAudioFileWriteAsync`, which is safe there
/// and writes on its own thread.
@available(macOS 14.2, *)
private final class RecordingSession: @unchecked Sendable {
    let file: URL
    /// `AudioRecorder.gain(forVolume:video:)`. ponytail: a plain Float set on main and read on the IO thread, as
    /// `StreamingAudioPlayer._cachedVolume` is; an atomic if a torn read is ever heard.
    var gain: Float = 1
    private let tap: ProcessAudioTap
    private var output: ExtAudioFileRef?
    private let scratch: UnsafeMutableAudioBufferListPointer
    private static let maxFrames = 4096

    init(file: URL) throws {
        self.file = file
        tap = try ProcessAudioTap(muted: false, name: "NullPlayer Recording")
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
            var stored = client
            stored.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
            stored.mBytesPerFrame = UInt32(4 * channels)
            stored.mBytesPerPacket = stored.mBytesPerFrame
            try Self.check(ExtAudioFileCreateWithURL(file as CFURL, kAudioFileCAFType, &stored, nil,
                                                     AudioFileFlags.eraseFile.rawValue, &output), "create file")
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

    /// Core Audio's IO thread.
    private func write(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard let output, buffers.count == scratch.count else { return }
        var gain = self.gain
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

    /// Stops the tap and closes the file. Safe to call more than once.
    func finish() {
        tap.stop()
        if let output { ExtAudioFileDispose(output) }
        output = nil
    }

    deinit {
        for buffer in scratch { buffer.mData?.deallocate() }
        free(scratch.unsafeMutablePointer)
    }

    private static func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw VisualizationCastError.audioTap(step, status) }
    }
}
