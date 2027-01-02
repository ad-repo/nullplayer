import AudioToolbox
import Foundation

/// What a skin shows of the playing track that the `Track` itself doesn't carry: the year, track and
/// disc number, label and the file's format (codec, bit depth, rate, the server's length), and the
/// track's loudness along its length (`seekprint`). Looked up once per track off the main thread: a
/// local file in the library, a server's track with its manager's own single-item fetch (the call the
/// EQ windows and Track Info already make).
@MainActor
final class PlexampSkinTrackDetails {
    struct Details: Equatable {
        var year = 0
        var trackNumber = 0
        var discNumber = 0
        var label = ""
        /// The codec as the player names it ("FLAC"); empty when the source doesn't say.
        var codec = ""
        var bitDepth = 0
        var sampleRate = 0
        /// kbps.
        var bitrate = 0
        /// The length as the server keeps it (Plexamp shows this, not the decoded length); 0 unknown.
        var duration: Double = 0
        /// Its artists, one by one, as the source lists them: Plex lists none, and has "A feat. B" as an artist of its own.
        var artists: [String] = []
        /// The artist's picture on its server; only Plex's is known.
        var artistThumb: String?
    }

    private(set) var current = Details()
    /// Whether the source has been asked about the track, and answered or not.
    private(set) var isRead = false
    /// 64 values 0–1, flat until the track's waveform loads (skins.md § Inputs: `seekprint`).
    private(set) var seekprint = [Double](repeating: 0, count: 64)
    /// The same, finer, for the Song-shaped outline; empty until then.
    private(set) var loudness: [Double] = []
    private var trackID: UUID?
    private static let background = DispatchQueue(label: "NullPlayer.PlexampSkin.details", qos: .utility)
    var onChange: (() -> Void)?

    func follow(_ track: Track?) {
        guard track?.id != trackID else { return }
        trackID = track?.id
        (current, isRead) = (Details(), false)
        seekprint = [Double](repeating: 0, count: 64)
        loudness = []
        guard let track else { return }
        let id = track.id
        if track.url.isFileURL {
            let url = track.url
            Self.background.async { [weak self] in
                var found = MediaLibrary.shared.findTrack(byURL: url).map {
                    Details(year: $0.year ?? 0, trackNumber: $0.trackNumber ?? 0, discNumber: $0.discNumber ?? 0,
                            label: $0.discogsLabel ?? "", artists: ArtistSplitter.split($0.artist ?? "", isAlbumArtist: false).map(\.name))
                }
                // The file's own format, as its decoder reads it: the library keeps no codec or bit depth.
                if let format = Self.fileFormat(url) {
                    var d = found ?? Details()
                    d.codec = format.codec; d.bitDepth = format.bitDepth; d.sampleRate = format.sampleRate
                    found = d
                }
                Task { @MainActor in self?.take(found, for: id) }
            }
        } else {
            Task { [weak self] in
                let found = await Self.server(track)
                self?.take(found, for: id)
            }
        }
        Task { [weak self] in
            let snapshot = await WaveformCacheService.shared.loadSnapshot(for: track)
            guard let self, self.trackID == id, !snapshot.samples.isEmpty else { return }
            self.seekprint = Self.seekprint(snapshot.samples)
            self.loudness = Self.seekprint(snapshot.samples, count: PlexampSongRing.count)
            self.onChange?()
        }
    }

    private func take(_ found: Details?, for id: UUID) {
        guard trackID == id else { return }
        isRead = true
        if let found { current = found }
        onChange?()
    }

    /// A server's track by its own manager's single-item fetch. No source labels a track's album
    /// without a second request, so a server track has no `{label}`.
    // ponytail: Plex alone reports bit depth; the others' song records don't carry one.
    private static func server(_ track: Track) async -> Details? {
        // Another server's item has this id too: its details are another track's.
        guard PlexampSkinOwners.isReachable(track) else { return nil }
        if let key = track.plexRatingKey, let client = PlexManager.shared.serverClient,
           let t = try? await client.fetchTrackDetails(trackID: key) {
            let media = t.media.first
            let stream = media?.parts.first?.streams.first { $0.streamType == .audio }
            return Details(year: t.parentYear ?? 0, trackNumber: t.index ?? 0, discNumber: t.parentIndex ?? 0,
                           codec: codecName(media?.audioCodec ?? stream?.codec), bitDepth: stream?.bitDepth ?? 0,
                           sampleRate: media?.audioSampleRate ?? 0, bitrate: media?.bitrate ?? 0, duration: t.durationInSeconds,
                           artistThumb: t.grandparentThumb)
        }
        if let id = track.subsonicId, let client = SubsonicManager.shared.serverClient, let s = try? await client.fetchSong(id: id) {
            return song(year: s.year, track: s.track, discNumber: s.discNumber, codec: s.suffix,
                        sampleRate: s.samplingRate, bitrate: s.bitRate, duration: s.duration, artists: s.artists)
        }
        if let id = track.jellyfinId, let client = JellyfinManager.shared.serverClient, let s = try? await client.fetchSong(id: id) {
            return song(year: s.year, track: s.track, discNumber: s.discNumber, codec: s.contentType,
                        sampleRate: s.sampleRate, bitrate: s.bitRate, duration: s.duration, artists: s.artists)
        }
        if let id = track.embyId, let client = EmbyManager.shared.serverClient, let s = try? await client.fetchSong(id: id) {
            return song(year: s.year, track: s.track, discNumber: s.discNumber, codec: s.contentType,
                        sampleRate: s.sampleRate, bitrate: s.bitRate, duration: s.duration, artists: s.artists)
        }
        return nil
    }

    /// A server song's details, from the fields the Subsonic, Jellyfin and Emby song records share.
    private static func song(year: Int?, track: Int?, discNumber: Int?, codec: String?, sampleRate: Int?, bitrate: Int?,
                             duration: Int, artists: [String]) -> Details {
        Details(year: year ?? 0, trackNumber: track ?? 0, discNumber: discNumber ?? 0, codec: codecName(codec),
                sampleRate: sampleRate ?? 0, bitrate: bitrate ?? 0, duration: Double(duration), artists: artists)
    }

    /// A local file's codec, bit depth and sample rate from AudioToolbox, or nil for a file it can't open
    /// (one only VLC decodes: Opus, APE, DSD keep the extension's guess). Off the main thread.
    nonisolated static func fileFormat(_ url: URL) -> (codec: String, bitDepth: Int, sampleRate: Int)? {
        var file: AudioFileID?
        guard AudioFileOpenURL(url as CFURL, .readPermission, 0, &file) == noErr, let file else { return nil }
        defer { AudioFileClose(file) }
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioFileGetProperty(file, kAudioFilePropertyDataFormat, &size, &asbd) == noErr else { return nil }
        var depth: Int32 = 0
        var depthSize = UInt32(MemoryLayout<Int32>.size)
        if AudioFileGetProperty(file, kAudioFilePropertySourceBitDepth, &depthSize, &depth) != noErr { depth = Int32(asbd.mBitsPerChannel) }
        let codec: String
        switch asbd.mFormatID {
        case kAudioFormatFLAC: codec = "FLAC"
        case kAudioFormatAppleLossless: codec = "ALAC"
        case kAudioFormatLinearPCM: codec = ["aif", "aiff", "aifc"].contains(url.pathExtension.lowercased()) ? "AIFF" : "WAV"
        case kAudioFormatMPEGLayer3: codec = "MP3"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: codec = "AAC"
        case kAudioFormatOpus: codec = "OPUS"
        default: codec = url.pathExtension.uppercased()
        }
        return (codec, max(0, Int(depth)), Int(asbd.mSampleRate.rounded()))
    }

    /// A codec or container as the player's codec line names it: "flac" → "FLAC".
    nonisolated static func codecName(_ raw: String?) -> String {
        let s = (raw ?? "").trimmingCharacters(in: .whitespaces)
        if s.contains("/") { return codecName(String(s.split(separator: "/").last ?? "")) } // a MIME type
        return s.uppercased()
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

    /// Whether a codec is lossless: the server's codec name, else the file's container.
    // ponytail: by name; an .m4a is AAC unless its bitrate reads like ALAC. A decoder flag would be exact.
    nonisolated static func isLossless(codec: String, url: URL, bitrate: Int?) -> Bool {
        let name = codec.isEmpty ? url.pathExtension.lowercased() : codec.lowercased()
        switch name {
        case "flac", "wav", "aif", "aiff", "ape", "wv", "dsf", "dff", "alac", "pcm": return true
        case "m4a": return (bitrate ?? 0) > 500
        default: return false
        }
    }

    // MARK: - The format's words (skins.md § `text`)

    /// `{bitrate}`: "320 kbps", or "2.1 Mbps" from 1000 kbps up, as value and unit apart too.
    nonisolated static func bitrate(_ kbps: Int) -> (value: String, unit: String) {
        guard kbps > 0 else { return ("", "") }
        if kbps >= 1000 { return (PlexampValue.format((Double(kbps) / 100).rounded() / 10), "Mbps") }
        return (String(kbps), "kbps")
    }

    /// `{sampleRate}`: "44.1 kHz", or "2.8 MHz" for DSD, as value and unit apart too.
    nonisolated static func sampleRate(_ hz: Int) -> (value: String, unit: String) {
        guard hz > 0 else { return ("", "") }
        if hz >= 1_000_000 { return (PlexampValue.format((Double(hz) / 100_000).rounded() / 10), "MHz") }
        return (PlexampValue.format(Double(hz) / 1000), "kHz")
    }

    /// `{format}`: the player's codec line in full, "FLAC 96 / 24" (rate, then depth) for a lossless
    /// file, "MP3 320 kbps" for a lossy one.
    nonisolated static func format(codec: String, lossless: Bool, sampleRate hz: Int, bitDepth: Int, bitrate kbps: Int) -> String {
        guard !codec.isEmpty else { return "" }
        if lossless, hz > 0 {
            let rate = sampleRate(hz)
            let r = rate.unit == "MHz" ? "\(rate.value) MHz" : rate.value
            return bitDepth > 0 ? "\(codec) \(r) / \(bitDepth)" : "\(codec) \(r)"
        }
        let b = bitrate(kbps)
        return b.value.isEmpty ? codec : "\(codec) \(b.value) \(b.unit)"
    }
}
