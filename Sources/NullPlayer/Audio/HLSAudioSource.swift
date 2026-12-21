import AudioStreaming
import AudioToolbox
import AVFoundation
import Foundation

/// A live HLS (`.m3u8`) stream as an AudioStreaming source, so it plays through the same player,
/// EQ and visualizations as an Icecast stream. It follows a master playlist to its highest-bandwidth
/// variant, reloads the media playlist, fetches each new segment once (decrypting AES-128) and
/// hands on its audio: packed audio (`.aac`, `.mp3`) as it comes, MPEG-TS demuxed to its audio,
/// fMP4 AAC re-framed as ADTS. A segment's ID3 tag, else its `#EXTINF` title, becomes stream
/// metadata. SAMPLE-AES (FairPlay) and fMP4 codecs other than AAC are refused.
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
        var key: (url: URL, bytes: [UInt8])?            // the last AES-128 key fetched
        var initSection: (resource: HLSResource, track: HLSFragmentedMP4.AudioTrack)?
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
                // A finished (VOD) playlist plays from its start.
                let edge = playlist.ended ? first : max(first, end - 3)
                let start = next.flatMap { (first...end).contains($0) ? $0 : nil } ?? edge
                for segment in playlist.segments where segment.sequence >= start {
                    if Task.isCancelled || isSuspended { break }
                    var bytes = [UInt8](try await fetch(segment.resource))
                    if let segmentKey = segment.key {
                        let keyBytes: [UInt8]
                        if let key, key.url == segmentKey.url {
                            keyBytes = key.bytes
                        } else {
                            keyBytes = [UInt8](try await fetch(segmentKey.url))
                            key = (segmentKey.url, keyBytes)
                        }
                        bytes = try HLSSegment.decryptAES128(bytes, key: keyBytes, iv: segmentKey.iv)
                    }
                    let unpacked: (audio: Data, metadata: [String: String]?)
                    if let map = segment.map {
                        let track: HLSFragmentedMP4.AudioTrack
                        if let initSection, initSection.resource == map {
                            track = initSection.track
                        } else {
                            track = try HLSFragmentedMP4.audioTrack(inInit: [UInt8](try await fetch(map)))
                            initSection = (map, track)
                        }
                        unpacked = (Data(HLSFragmentedMP4.adtsFrames(inFragment: bytes, track: track)), nil)
                    } else {
                        unpacked = HLSSegment.unpack(Data(bytes))
                    }
                    let metadata = unpacked.metadata ?? segment.metadata
                    deliver(unpacked.audio, metadata: metadata == lastMetadata ? nil : metadata,
                            generation: generation)
                    if metadata != nil { lastMetadata = metadata }
                    next = segment.sequence + 1
                }
                failures = 0
                if playlist.ended, next == end {
                    finish(generation: generation, error: nil)
                    return
                }
                try await Task.sleep(for: .seconds(playlist.targetDuration / 2))
            } catch where Task.isCancelled {
                // close() and seek() cancel the run; URLSession reports that as URLError(.cancelled).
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
        try await fetch(HLSResource(url: url))
    }

    /// A resource's bytes; for a byte range, just those (cut locally if the server sends it all).
    private func fetch(_ resource: HLSResource) async throws -> Data {
        var request = URLRequest(url: resource.url)
        request.timeoutInterval = 10
        if let range = resource.range {
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
        if let range = resource.range, status == 200 {
            guard range.upperBound <= data.count else { throw URLError(.badServerResponse) }
            return data.subdata(in: data.startIndex + range.lowerBound..<data.startIndex + range.upperBound)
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
