import Foundation

/// What a skin shows of the playing track that the `Track` itself doesn't carry: the library's year,
/// track and disc number and label, and the track's loudness along its length (`seekprint`), each
/// looked up once per track off the main thread, as AIMP's host looks up its details.
@MainActor
final class PlexampSkinTrackDetails {
    struct Library: Equatable {
        var year = 0
        var trackNumber = 0
        var discNumber = 0
        var label = ""
    }

    private(set) var library = Library()
    /// 64 values 0–1, flat until the track's waveform loads (skins.md § Inputs: `seekprint`).
    private(set) var seekprint = [Double](repeating: 0, count: 64)
    private var trackID: UUID?
    private static let background = DispatchQueue(label: "NullPlayer.PlexampSkin.details", qos: .utility)
    var onChange: (() -> Void)?

    func follow(_ track: Track?) {
        guard track?.id != trackID else { return }
        trackID = track?.id
        library = Library()
        seekprint = [Double](repeating: 0, count: 64)
        guard let track else { return }
        let id = track.id, url = track.url
        Self.background.async { [weak self] in
            let found = MediaLibrary.shared.findTrack(byURL: url).map {
                Library(year: $0.year ?? 0, trackNumber: $0.trackNumber ?? 0, discNumber: $0.discNumber ?? 0,
                        label: $0.discogsLabel ?? "")
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.trackID == id, let found else { return }
                    self.library = found
                    self.onChange?()
                }
            }
        }
        Task { [weak self] in
            let snapshot = await WaveformCacheService.shared.loadSnapshot(for: track)
            guard let self, self.trackID == id, !snapshot.samples.isEmpty else { return }
            self.seekprint = Self.seekprint(snapshot.samples)
            self.onChange?()
        }
    }

    /// The waveform's buckets as 64 points: each the loudest of its share, over the track's loudest.
    nonisolated static func seekprint(_ samples: [UInt16], count: Int = 64) -> [Double] {
        guard !samples.isEmpty else { return [Double](repeating: 0, count: count) }
        let peak = Double(max(samples.max() ?? 1, 1))
        return (0..<count).map { i in
            let lo = i * samples.count / count, hi = max(lo + 1, (i + 1) * samples.count / count)
            return Double(samples[lo..<min(hi, samples.count)].max() ?? 0) / peak
        }
    }

    /// `{albumYear}`: "Album (1997)", or just the album without a year (skins.md § `text`).
    nonisolated static func albumYear(album: String, year: Int) -> String {
        guard !album.isEmpty else { return year > 0 ? String(year) : "" }
        return year > 0 ? "\(album) (\(year))" : album
    }

    /// Whether a file's codec is lossless, by its container: what the track says of itself.
    // ponytail: by extension; an .m4a is AAC unless its bitrate reads like ALAC. A decoder flag would be exact.
    nonisolated static func isLossless(_ url: URL, bitrate: Int?) -> Bool {
        switch url.pathExtension.lowercased() {
        case "flac", "wav", "aif", "aiff", "ape", "wv", "dsf", "dff", "alac": return true
        case "m4a": return (bitrate ?? 0) > 500
        default: return false
        }
    }
}
