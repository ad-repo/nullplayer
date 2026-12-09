import Foundation
import CAvsCore

/// One libavs instance: Advanced Visualization Studio, vendored as `CAvsCore` (see the
/// `avs-port` skill).
///
/// Threading: libavs is not thread-safe. Rendering and every `avs_editor.h` call go through
/// `withHandle`, under one lock. The audio tap never takes that lock — it only fills `audio`
/// and `beats`, which `renderFrame` reads under it.
///
/// Audio is Winamp's own vis block: the 576-sample chunks, played out at the music's pace by
/// `audio` (`WaveformPlayout`), so every frame sees the audio playing now. The full-rate stereo
/// feed came ten times a second and froze the waveform for six frames at a time.
///
/// Beats come from `beats`, fed by Winamp's standard detector or, with advanced beat detection
/// on, by aubio's beat tracker (`BPMDetector`): libavs's own AVS_BEAT_INTERNAL is a stub
/// (upstream left beat detection in the Winamp frontend), so the instance runs with
/// AVS_BEAT_EXTERNAL.
final class AvsCore {
    /// Enough played chunks kept to feed every one between two frames: about 1.7 s at 44.1 kHz.
    /// ponytail: a stall longer than that drops the oldest chunks; the clock resyncs. Raise it if a
    /// hidden window must catch up with every chunk.
    let audio = WaveformPlayout(historyChunks: 128)
    let beats = BeatFeed()
    private let lock = NSLock()
    private let handle: AVS_Handle
    /// The audio fed so far, in samples at the audio's rate: libavs orders audio by its end time,
    /// which must move forward. Each fed chunk moves it on by one chunk.
    private var audioEndSample: Int64 = 0
    /// The number of the last played chunk fed (`WaveformPlayout.chunksPlayed`), nil before any.
    private var lastFedChunk: Int?
    /// Set once silence has been fed for the current stop, so it is fed once, not every frame.
    private var fedSilence = false

    /// `resourcePath` is where effects look up image files (Picture, Texer); nil for none.
    init?(resourcePath: String? = nil) {
        let handle = avs_init(resourcePath, AVS_AUDIO_EXTERNAL, AVS_BEAT_EXTERNAL)
        guard handle != 0 else {
            NSLog("AvsCore: avs_init failed: %@", String(cString: avs_error_str(0)))
            return nil
        }
        self.handle = handle
    }

    deinit {
        avs_free(handle)
    }

    /// Runs `body` with exclusive use of the instance. Keep it short: rendering waits on it.
    func withHandle<T>(_ body: (AVS_Handle) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(handle)
    }

    /// Feeds the audio played since the last frame, then renders one realtime frame into `pixels`
    /// (RGB0, `width` a multiple of 4, `height` a multiple of 2). `nowMs` is the clock `audio` and
    /// `beats` are played out by.
    @discardableResult
    func renderFrame(into pixels: UnsafeMutablePointer<UInt32>, width: Int, height: Int,
                     nowMs: Int = BeatFeed.milliseconds()) -> Bool {
        withHandle { handle in
            let isBeat = beats.take(nowMs: nowMs)
            #if DEBUG
            // `AVS_BEAT_TRACE`: every frame with a beat.
            if Self.tracesBeats, isBeat {
                NSLog("AVS-BEAT t=%ld", nowMs)
            }
            #endif
            feedAudio(handle, nowMs: nowMs)
            return avs_render_frame(handle, pixels, width, height, -1, isBeat, AVS_PIXEL_RGB0_8)
        }
    }

    /// Feeds every chunk played since the last frame, in order, each once, so the waveform is the
    /// whole of the music and not whichever chunk a frame happened to catch. Once the audio has
    /// stopped, one silent chunk is fed, so a paused track draws a flat line.
    /// Caller holds `lock`.
    private func feedAudio(_ handle: AVS_Handle, nowMs: Int) {
        let now = TimeInterval(nowMs) / 1000
        guard let played = audio.chunksPlayed(after: lastFedChunk, at: now) else {
            guard !fedSilence else { return }
            fedSilence = true
            feed(handle, left: WaveformPlayout.silence, right: WaveformPlayout.silence)
            return
        }
        fedSilence = false
        for chunk in played {
            feed(handle, left: chunk.left, right: chunk.right)
            lastFedChunk = chunk.number
        }
    }

    /// One chunk to libavs, as floats in -1…1, moving its clock on by the chunk's length.
    private func feed(_ handle: AVS_Handle, left: [UInt8], right: [UInt8]) {
        let l = left.map(Self.float)
        let r = right.map(Self.float)
        let frames = min(l.count, r.count)
        audioEndSample += Int64(frames)
        _ = avs_audio_set(handle, l, r, frames, Int(audio.sampleRate), audioEndSample)
    }

    private static func float(_ sample: UInt8) -> Float {
        (Float(sample) - Float(WaveformPlayout.centre)) / 127
    }

    #if DEBUG
    private static let tracesBeats = ProcessInfo.processInfo.environment["AVS_BEAT_TRACE"] != nil
    #endif

    func loadPreset(at url: URL) -> Bool {
        withHandle { avs_preset_load($0, url.path) }
    }

    /// The instance's most recent error, "" when the last call succeeded.
    var lastError: String {
        withHandle { String(cString: avs_error_str($0)) }
    }
}
