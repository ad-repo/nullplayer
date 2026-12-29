import AVFoundation
import Foundation

/// A cue song on a cast: its stretch of the sheet's file, cut into a FLAC of its own. The device then
/// plays, times and seeks it as any other file, and its end is the song's end. A whole file whose codec
/// Sonos lacks (`CastManager.sonosNeedsFLAC`) is written as a FLAC the same way.
actor CueCast {
    static let shared = CueCast()

    struct Cut {
        let file: URL
        let duration: TimeInterval
    }

    static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("NullPlayer-cue-cast-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    /// The cuts a receiver has taken, oldest first. The device may still be reading the one before the newest.
    private var accepted: [URL] = []

    /// Nil when `device` can take the file of `track` as it is. The cut is not kept until `accept`; a load
    /// that does not happen hands it back to `discard`, so it never evicts a cut the device still plays.
    // ponytail: cut when the song is cast, ~0.25 s per minute of audio; cut the next one ahead if that gap is heard.
    func cut(_ track: Track, for device: CastDeviceType) async throws -> Cut? {
        let needsFLAC = device == .sonos && CastManager.sonosNeedsFLAC(track)
        guard track.url.isFileURL, track.cueStartOffset != nil || needsFLAC else { return nil }
        let start = track.cueStartOffset ?? 0
        let input = try await LocalAudioFile.open(track.url)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let file = Self.folder.appendingPathComponent("\(UUID().uuidString).flac")
        do {
            try await EQCastCache.encode(input, from: start, to: track.cueEndOffset, curve: nil, into: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        let output = try AVAudioFile(forReading: file)
        let duration = Double(output.length) / output.fileFormat.sampleRate
        NSLog("CueCast: cut '%@' at %.1fs, %.1fs long", track.title, start, duration)
        return Cut(file: file, duration: duration)
    }

    /// A receiver took `cut`. Only the last two taken cuts are kept.
    func accept(_ cut: Cut) {
        accepted.append(cut.file)
        while accepted.count > 2 { try? FileManager.default.removeItem(at: accepted.removeFirst()) }
    }

    /// The load for `cut` did not happen (refused, superseded or failed): nothing reads it.
    func discard(_ cut: Cut) {
        try? FileManager.default.removeItem(at: cut.file)
    }

    /// The cast ended: the taken cuts go, as the device has stopped reading them. A cut still being prepared
    /// is left alone; its request discards or accepts it, so a cue song cast over a video keeps its cut.
    func removeAll() {
        for file in accepted { try? FileManager.default.removeItem(at: file) }
        accepted = []
    }
}
