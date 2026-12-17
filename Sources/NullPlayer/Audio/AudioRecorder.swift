import AppKit

extension Notification.Name {
    /// A recording started, stopped or failed to start (`AudioRecorder.isRecording`).
    static let audioRecorderStateChanged = Notification.Name("AudioRecorderStateChanged")
}

/// A tape deck in the stereo: records whatever NullPlayer plays (local files, streams, radio and
/// video audio, after the EQ and effects) from a tap on the app's own output (`ProcessAudioTap`),
/// at line level: each buffer is divided by the gain the volume put on it (`toggle(gain:)`). A pause
/// records silence; casting stops local audio, so nothing is recorded meanwhile. Stop encodes it (ffmpeg,
/// `RecordingFormat.saved`, through `RecordingEffects.saved`) into `folder`. What came of it is
/// handed to the caller's `report` (`toggle(gain:report:)`): the recorder shows nothing itself.
/// AIMP's Record key drives it; what the user sees of it is `AudioRecorderUI`.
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

    /// What came of a press of Record, for the caller to show.
    enum Event {
        /// It did not start, and why.
        case notStarted(String)
        /// It stopped, but could not be encoded (no ffmpeg, or ffmpeg failed): the CAF is kept.
        case keptAsCAF(URL)
        /// It stopped and was encoded to this file.
        case encoded(URL)
        /// A write or the close failed, so the recording is incomplete: the CAF so far is kept, not encoded.
        case failed(URL, OSStatus)
    }

    /// The running recording. Stored as `AnyObject`, since Swift cannot gate a stored property to macOS
    /// 14.2; `session` is the one place that casts it, and only on that version.
    private var storedSession: AnyObject?
    @available(macOS 14.2, *)
    private var session: RecordingSession? {
        get { storedSession as? RecordingSession }
        set { storedSession = newValue }
    }
    /// Moves with each start and stop, so a start that lands after a stop is torn down.
    private var generation = 0
    private var starting = false
    private var volumeTimer: Timer?
    /// The caller's, from the last start: a stop, from wherever it comes, reports there.
    private var report: (@MainActor (Event) -> Void)?

    var isRecording: Bool {
        guard #available(macOS 14.2, *) else { return false }
        return session != nil
    }

    private init() {
        // A quit finalizes the recording as it is, left as CAF: no encode holds up the quit.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { AudioRecorder.shared.stop(showDialog: false) }
        }
    }

    /// Starts or stops. `gain` is read as the volume moves while recording, and `report` is told what
    /// came of it: the caller supplies both, so the recorder knows nothing of the windows that hold
    /// the volume or show the outcome.
    func toggle(gain: @escaping @MainActor () -> Float, report: @escaping @MainActor (Event) -> Void) {
        isRecording || starting ? stop() : start(gain: gain, report: report)
    }

    private func start(gain: @escaping @MainActor () -> Float, report: @escaping @MainActor (Event) -> Void) {
        self.report = report
        guard #available(macOS 14.2, *) else { return report(.notStarted("Recording needs macOS 14.2 or later.")) }
        generation += 1
        starting = true
        let myGeneration = generation
        let folder = Self.folder
        // To the millisecond: two starts in one second must not share a CAF (or its encoded output),
        // and two presses are always milliseconds apart.
        let name = "Recording \(Self.stamp.string(from: Date())).caf"
        let initialGain = gain()
        // The first tap shows macOS's System Audio Recording prompt and blocks about 5 s; the folder is made there too.
        Task.detached {
            let result = Result { () throws -> RecordingSession in
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return try RecordingSession(file: folder.appendingPathComponent(name), gain: initialGain)
            }
            await MainActor.run { AudioRecorder.shared.started(result, generation: myGeneration, gain: gain) }
        }
    }

    @available(macOS 14.2, *)
    private func started(_ result: Result<RecordingSession, Error>, generation myGeneration: Int,
                         gain: @escaping @MainActor () -> Float) {
        switch result {
        case .success(let recording):
            guard generation == myGeneration else {
                recording.finish()
                try? FileManager.default.removeItem(at: recording.file)
                return
            }
            starting = false
            session = recording
            // ponytail: the volume is polled; a level step can be heard while the knob moves, or
            // as playback passes between a video and audio. A write failure ends the recording here,
            // so the Record key goes dark and the caller hears why.
            volumeTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated {
                    if recording.failure != nil { AudioRecorder.shared.stop() } else { recording.writer.gain = gain() }
                }
            }
        case .failure(let error):
            guard generation == myGeneration else { return }
            starting = false
            report?(.notStarted(error.localizedDescription))
        }
        NotificationCenter.default.post(name: .audioRecorderStateChanged, object: nil)
    }

    /// Ends the recording, if one is running or starting. With `showDialog`, it is encoded and its
    /// tag dialog opens; without (a quit), it is left as CAF.
    func stop(showDialog: Bool = true) {
        generation += 1
        let wasStarting = starting
        starting = false
        guard #available(macOS 14.2, *), let recording = session else {
            if wasStarting { NotificationCenter.default.post(name: .audioRecorderStateChanged, object: nil) }
            return
        }
        session = nil
        volumeTimer?.invalidate()
        volumeTimer = nil
        let failure = recording.finish()
        NotificationCenter.default.post(name: .audioRecorderStateChanged, object: nil)
        guard showDialog else { return }
        let caf = recording.file, format = RecordingFormat.saved, effects = RecordingEffects.saved, report = report
        if let failure {
            report?(.failed(caf, failure))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let encoded = Self.encode(caf, to: format, effects: effects)
            Task { @MainActor in report?(encoded.map(Event.encoded) ?? .keptAsCAF(caf)) }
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

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        return formatter
    }()
}
