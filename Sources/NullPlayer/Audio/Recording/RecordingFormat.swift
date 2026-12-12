import Foundation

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
