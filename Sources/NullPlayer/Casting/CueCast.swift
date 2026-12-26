import AVFoundation
import Foundation

/// A cue song on a cast: its stretch of the sheet's file, cut into a FLAC of its own. The device then
/// plays, times and seeks it as any other file, and its end is the song's end.
actor CueCast {
    static let shared = CueCast()

    struct Cut {
        let file: URL
        let duration: TimeInterval
    }

    static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("NullPlayer-cue-cast-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
    /// Oldest first. The device may still be reading the song before the newest one.
    private var files: [URL] = []

    /// Nil when `track` is not a cue song.
    // ponytail: cut when the song is cast, ~0.25 s per minute of audio; cut the next one ahead if that gap is heard.
    func cut(_ track: Track) async throws -> Cut? {
        guard let start = track.cueStartOffset, track.url.isFileURL else { return nil }
        let input = try await LocalAudioFile.open(track.url)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let file = Self.folder.appendingPathComponent("\(UUID().uuidString).flac")
        do {
            try await EQCastCache.encode(input, from: start, to: track.cueEndOffset, curve: nil, into: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        files.append(file)
        while files.count > 2 { try? FileManager.default.removeItem(at: files.removeFirst()) }
        let output = try AVAudioFile(forReading: file)
        let duration = Double(output.length) / output.fileFormat.sampleRate
        NSLog("CueCast: cut '%@' at %.1fs, %.1fs long", track.title, start, duration)
        return Cut(file: file, duration: duration)
    }

    /// The cast ended: nothing reads the cuts any more.
    func removeAll() {
        try? FileManager.default.removeItem(at: Self.folder)
        files = []
    }
}
