import AudioStreaming
import AudioToolbox
import AVFoundation
import Foundation

/// A live HLS (`.m3u8`) stream as an AudioStreaming source, so it plays through the same player,
/// EQ and visualizations as an Icecast stream. It follows a master playlist to its highest-bandwidth
/// variant, reloads the media playlist, fetches each new segment once and hands on its audio:
/// packed audio (`.aac`, `.mp3`) as it comes, MPEG-TS demuxed to its audio. A segment's ID3 tag,
/// else its `#EXTINF` title, becomes stream metadata. fMP4 and encrypted segments are refused.
final class HLSAudioSource: CoreAudioStreamSource {
    /// AudioStreaming's own output format, which an entry from a custom source has to name.
    static let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100,
                                            channels: 2, interleaved: true)!

    /// Whether `url` plays through this source rather than as a plain HTTP stream.
    static func handles(_ url: URL) -> Bool {
        !url.isFileURL && url.pathExtension.lowercased() == "m3u8"
    }

    weak var delegate: AudioStreamSourceDelegate?
    let underlyingQueue: DispatchQueue
    /// Set from the first audio bytes, before AudioStreaming opens its file stream on them.
    private(set) var audioFileHint: AudioFileTypeID = kAudioFileAAC_ADTSType
    private(set) var position = 0
    let length = 0  // live: no length, so AudioStreaming treats it as unseekable

    private let playlistURL: URL
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var generation = 0
    private var suspended = false

    init(playlistURL: URL, queue: DispatchQueue) {
        self.playlistURL = playlistURL
        underlyingQueue = queue
    }

    /// AudioStreaming starts every source with `seek(at: 0)`; a live stream starts at its edge.
    func seek(at offset: Int) {
        lock.withLock {
            task?.cancel()
            generation += 1
            let generation = generation
            task = Task { [weak self] in await self?.run(generation: generation) }
        }
    }

    func close() {
        lock.withLock {
            task?.cancel()
            task = nil
            generation += 1
        }
    }

    /// Paused: no new segments are fetched. Resumed after the window moved on, it rejoins at the edge.
    func suspend() { lock.withLock { suspended = true } }
    func resume() { lock.withLock { suspended = false } }
    private var isSuspended: Bool { lock.withLock { suspended } }

    private func run(generation: Int) async {
        var url = playlistURL
        var next: Int?  // media sequence number of the next segment to hand on
        var lastMetadata: [String: String]?
        var failures = 0
        while !Task.isCancelled {
            do {
                if isSuspended {
                    try await Task.sleep(for: .milliseconds(250))
                    continue
                }
                let text = String(decoding: try await fetch(url), as: UTF8.self)
                if let variant = HLSPlaylist.bestVariant(in: text, base: url) {
                    url = variant
                    continue
                }
                let playlist = try HLSPlaylist(media: text, base: url)
                let first = playlist.sequence, end = first + playlist.segments.count
                // Start three segments from the live edge, as the HLS spec asks; do the same after
                // falling out of the window (a long pause) or a server that restarted its numbering.
                if next == nil || next! < first || next! > end { next = max(first, end - 3) }
                for (offset, segment) in playlist.segments.enumerated() where first + offset >= next! {
                    if Task.isCancelled || isSuspended { break }
                    let unpacked = HLSSegment.unpack(try await fetch(segment.url))
                    let metadata = unpacked.metadata ?? segment.metadata
                    deliver(unpacked.audio, metadata: metadata == lastMetadata ? nil : metadata,
                            generation: generation)
                    if metadata != nil { lastMetadata = metadata }
                    next = first + offset + 1
                }
                failures = 0
                if playlist.ended, next == end {
                    finish(generation: generation, error: nil)
                    return
                }
                try await Task.sleep(for: .seconds(playlist.targetDuration / 2))
            } catch is CancellationError {
                return
            } catch let error as HLSPlaylist.Unsupported {
                finish(generation: generation, error: error)
                return
            } catch {
                // A dropped reload or segment is retried; a stream gone for good fails over to
                // RadioManager's reconnect.
                failures += 1
                NSLog("HLSAudioSource: %@ (%d)", error.localizedDescription.redactingSensitiveURLQueryItems, failures)
                if failures >= 3 {
                    finish(generation: generation, error: error)
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: request)
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    /// Hands `audio` to AudioStreaming on its source queue, unless this run was closed meanwhile.
    private func deliver(_ audio: Data, metadata: [String: String]?, generation: Int) {
        underlyingQueue.async { [weak self] in
            guard let self, self.lock.withLock({ self.generation == generation }),
                  let delegate = self.delegate else { return }
            if let metadata { delegate.metadataReceived(data: metadata) }
            guard !audio.isEmpty else { return }
            if self.position == 0 { self.audioFileHint = HLSSegment.fileType(of: audio) }
            self.position += audio.count
            delegate.dataAvailable(source: self, data: audio)
        }
    }

    private func finish(generation: Int, error: Error?) {
        underlyingQueue.async { [weak self] in
            guard let self, self.lock.withLock({ self.generation == generation }),
                  let delegate = self.delegate else { return }
            if let error { delegate.errorOccurred(source: self, error: error) } else { delegate.endOfFileOccurred(source: self) }
        }
    }
}

/// An HLS media playlist: its segments in order, and what a reload needs.
struct HLSPlaylist {
    struct Unsupported: LocalizedError {
        let errorDescription: String?
    }

    var targetDuration: Double = 10
    var sequence = 0
    var ended = false
    var segments: [(url: URL, metadata: [String: String]?)] = []

    init(media text: String, base: URL) throws {
        guard text.contains("#EXT-X-TARGETDURATION") else {
            throw URLError(.cannotParseResponse)
        }
        if text.contains("#EXT-X-MAP") { throw Unsupported(errorDescription: "HLS fMP4 segments are not supported") }
        if text.contains("#EXT-X-KEY"), !text.contains("METHOD=NONE") {
            throw Unsupported(errorDescription: "Encrypted HLS streams are not supported")
        }
        var metadata: [String: String]?
        for line in text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let value = line.value(after: "#EXT-X-TARGETDURATION:") {
                targetDuration = Double(value) ?? targetDuration
            } else if let value = line.value(after: "#EXT-X-MEDIA-SEQUENCE:") {
                sequence = Int(value) ?? 0
            } else if line.hasPrefix("#EXT-X-ENDLIST") {
                ended = true
            } else if let value = line.value(after: "#EXTINF:") {
                metadata = Self.metadata(inTitle: value)
            } else if !line.isEmpty, !line.hasPrefix("#"), let url = URL(string: line, relativeTo: base)?.absoluteURL {
                segments.append((url, metadata))
                metadata = nil
            }
        }
    }

    /// A master playlist's highest-bandwidth variant, or nil for a media playlist.
    static func bestVariant(in text: String, base: URL) -> URL? {
        var best: (bandwidth: Int, url: URL)?
        var pending: Int?
        for line in text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let attributes = line.value(after: "#EXT-X-STREAM-INF:") {
                // `AVERAGE-BANDWIDTH=` ends in `BANDWIDTH=` too, so match the whole attribute.
                let bandwidth = attributes.split(separator: ",").first { $0.hasPrefix("BANDWIDTH=") }
                pending = bandwidth.flatMap { Int($0.dropFirst("BANDWIDTH=".count)) } ?? 0
            } else if let bandwidth = pending, !line.isEmpty, !line.hasPrefix("#") {
                pending = nil
                if let url = URL(string: line, relativeTo: base)?.absoluteURL, bandwidth > best?.bandwidth ?? -1 {
                    best = (bandwidth, url)
                }
            }
        }
        return best?.url
    }

    /// The title part of `#EXTINF:<duration>,<title>`: `title="…",artist="…"` attributes, else the
    /// text itself as the stream title.
    static func metadata(inTitle value: String) -> [String: String]? {
        guard let comma = value.firstIndex(of: ",") else { return nil }
        let title = value[value.index(after: comma)...].trimmingCharacters(in: .whitespaces)
        func attribute(_ name: String) -> String? {
            guard let start = title.range(of: "\(name)=\"")?.upperBound,
                  let end = title[start...].firstIndex(of: "\"") else { return nil }
            return String(title[start..<end])
        }
        if let song = attribute("title") {
            return ["title": song].merging(attribute("artist").map { ["artist": $0] } ?? [:]) { $1 }
        }
        return title.isEmpty ? nil : ["StreamTitle": title]
    }
}

/// One downloaded segment's audio and metadata.
enum HLSSegment {
    /// Packed audio has its ID3 tags taken off; MPEG-TS gives up its audio PES payload.
    static func unpack(_ data: Data) -> (audio: Data, metadata: [String: String]?) {
        let bytes = [UInt8](data)
        if bytes.first == 0x47 {
            let (audio, tag) = demuxTS(bytes)
            return (Data(audio), id3Metadata(tag))
        }
        var start = 0
        var metadata: [String: String]?
        while let size = id3Size(bytes, at: start) {
            metadata = metadata ?? id3Metadata(Array(bytes[start..<min(bytes.count, start + size)]))
            start += size
        }
        return (Data(bytes[min(start, bytes.count)...]), metadata)
    }

    /// AAC in ADTS frames unless the first frame header says MPEG audio (layer bits set).
    static func fileType(of audio: Data) -> AudioFileTypeID {
        let bytes = [UInt8](audio.prefix(4096))
        for i in 0..<max(0, bytes.count - 1) where bytes[i] == 0xFF && bytes[i + 1] & 0xF0 == 0xF0 {
            return bytes[i + 1] & 0x06 == 0 ? kAudioFileAAC_ADTSType : kAudioFileMP3Type
        }
        return kAudioFileAAC_ADTSType
    }

    /// The payload of the first audio PES stream (stream ids 0xC0–0xDF carry ADTS AAC as well as
    /// MPEG audio) and of the first one that opens with an ID3 tag (timed metadata). Streams are
    /// found by their PES headers, so a segment without PAT/PMT tables demuxes too.
    static func demuxTS(_ bytes: [UInt8]) -> (audio: [UInt8], id3: [UInt8]) {
        var audio: [UInt8] = [], id3: [UInt8] = []
        var audioPID: Int?, id3PID: Int?
        var packet = 0
        while packet + 188 <= bytes.count {
            defer { packet += 188 }
            guard bytes[packet] == 0x47 else { continue }
            let pid = Int(bytes[packet + 1] & 0x1F) << 8 | Int(bytes[packet + 2])
            let unitStart = bytes[packet + 1] & 0x40 != 0
            let adaptation = (bytes[packet + 3] >> 4) & 3
            guard adaptation & 1 != 0 else { continue }  // no payload
            let end = packet + 188
            var payload = packet + 4 + (adaptation & 2 != 0 ? 1 + Int(bytes[packet + 4]) : 0)
            if unitStart, payload + 9 <= end, bytes[payload] == 0, bytes[payload + 1] == 0, bytes[payload + 2] == 1 {
                let streamID = bytes[payload + 3]
                payload += 9 + Int(bytes[payload + 8])
                if audioPID == nil, (0xC0...0xDF).contains(streamID) { audioPID = pid }
                if id3PID == nil, payload + 3 <= end, bytes[payload..<payload + 3].elementsEqual("ID3".utf8) { id3PID = pid }
            }
            guard payload < end else { continue }
            if pid == audioPID { audio += bytes[payload..<end] } else if pid == id3PID { id3 += bytes[payload..<end] }
        }
        return (audio, id3)
    }

    /// The whole size of the ID3v2 tag at `offset` (header, body and any footer), or nil if none.
    static func id3Size(_ bytes: [UInt8], at offset: Int) -> Int? {
        guard offset + 10 <= bytes.count, bytes[offset..<offset + 3].elementsEqual("ID3".utf8) else { return nil }
        let footer = bytes[offset + 5] & 0x10 != 0 ? 10 : 0
        return 10 + syncsafe(bytes[offset + 6..<offset + 10]) + footer
    }

    /// The title and artist of an ID3v2.3/2.4 tag (TIT2, TPE1), keyed as `RadioManager` reads them.
    static func id3Metadata(_ tag: [UInt8]) -> [String: String]? {
        guard let size = id3Size(tag, at: 0) else { return nil }
        let isV4 = tag[3] >= 4
        let end = min(tag.count, size)
        var frame = 10
        var result: [String: String] = [:]
        while frame + 10 <= end {
            let header = tag[frame + 4..<frame + 8]
            let frameSize = isV4 ? syncsafe(header) : header.reduce(0) { $0 << 8 | Int($1) }
            guard frameSize > 0, frame + 10 + frameSize <= end else { break }
            let key: String? = switch String(decoding: tag[frame..<frame + 4], as: UTF8.self) {
            case "TIT2": "title"
            case "TPE1": "artist"
            default: nil
            }
            if let key, let text = id3Text(tag[frame + 10..<frame + 10 + frameSize]) { result[key] = text }
            frame += 10 + frameSize
        }
        return result.isEmpty ? nil : result
    }

    private static func id3Text(_ body: ArraySlice<UInt8>) -> String? {
        guard let encodingByte = body.first else { return nil }
        let encoding: String.Encoding = switch encodingByte {
        case 1: .utf16
        case 2: .utf16BigEndian
        case 3: .utf8
        default: .isoLatin1
        }
        let text = String(data: Data(body.dropFirst()), encoding: encoding)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespaces))
        return text?.isEmpty == false ? text : nil
    }

    private static func syncsafe(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { $0 << 7 | Int($1 & 0x7F) }
    }
}

private extension String {
    func value(after prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
