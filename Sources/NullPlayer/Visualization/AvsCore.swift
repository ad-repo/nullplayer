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
    let audio = WaveformPlayout()
    let beats = BeatFeed()
    private let lock = NSLock()
    private let handle: AVS_Handle
    /// libavs only accepts audio whose end time moves forward, so the samples fed so far
    /// stand in for the tap's clock (realtime mode always renders the newest audio anyway).
    private var audioEndSample: Int64 = 0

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

    /// Feeds the chunk playing at `nowMs`, then renders one realtime frame into `pixels` (RGB0,
    /// `width` a multiple of 4, `height` a multiple of 2). `nowMs` is the clock `audio` and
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
            // A chunk still current is fed again; libavs reads only the newest 576 samples.
            let chunk = audio.samples(at: TimeInterval(nowMs) / 1000)
            let left = chunk.left.map { (Float($0) - 128) / 127 }
            let right = chunk.right.map { (Float($0) - 128) / 127 }
            let frames = min(left.count, right.count)
            audioEndSample += Int64(frames)
            _ = avs_audio_set(handle, left, right, frames, Int(audio.sampleRate), audioEndSample)
            return avs_render_frame(handle, pixels, width, height, -1, isBeat, AVS_PIXEL_RGB0_8)
        }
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
