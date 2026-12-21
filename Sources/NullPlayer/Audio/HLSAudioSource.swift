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
    /// Gets a resource and the URL it finally came from (after redirects).
    private let fetch: (HLSResource) async throws -> (data: Data, url: URL)
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var generation = 0
    private var suspended = false

    /// `fetch` gets each playlist, segment, key and init section; a test can stand in for the network.
    /// A public station's playlist may not lead to this machine or LAN, so its variants, segments and keys
    /// are refused by host name, before the request and on the final URL after a redirect. Host names are
    /// not resolved, so a name that resolves to a private address passes (radio-streaming skill). A LAN station is trusted.
    init(playlistURL: URL, queue: DispatchQueue,
         fetch: @escaping (HLSResource) async throws -> (data: Data, url: URL) = HLSAudioSource.download) {
        self.playlistURL = playlistURL
        underlyingQueue = queue
        func refuseIfPrivate(_ url: URL) throws {
            guard !RadioManager.isPrivateIPRedirect(from: playlistURL, to: url) else {
                throw HLSPlaylist.Unsupported(errorDescription: "HLS stream points at a private address")
            }
        }
        self.fetch = { resource in
            try refuseIfPrivate(resource.url)
            let result = try await fetch(resource)
            try refuseIfPrivate(result.url)
            return result
        }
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
        var reader = HLSSegmentReader(fetch: fetch)
        var next: Int?  // media sequence number of the next segment to hand on
        var lastMetadata: [String: String]?
        var failures = 0
        while !Task.isCancelled {
            do {
                if isSuspended {
                    try await Task.sleep(for: .milliseconds(250))
                    continue
                }
                let (body, final) = try await fetch(HLSResource(url: url))
                url = final  // relative entries resolve against where the playlist really is
                let text = String(decoding: body, as: UTF8.self)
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
                    let (audio, metadata) = try await reader.audio(for: segment)
                    guard await deliver(audio, metadata: metadata == lastMetadata ? nil : metadata,
                                        generation: generation) else { return }
                    if metadata != nil { lastMetadata = metadata }
                    next = segment.sequence + 1
                }
                failures = 0
                if playlist.ended, next == end {
                    finish(generation: generation, error: nil)
                    return
                }
                // A playlist that claims a zero target duration would otherwise reload in a hot loop.
                try await Task.sleep(for: .seconds(max(playlist.targetDuration / 2, 1)))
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

    /// A resource's bytes and final URL; for a byte range, just those (cut locally if the server sends it all).
    static func download(_ resource: HLSResource) async throws -> (data: Data, url: URL) {
        var request = URLRequest(url: resource.url)
        request.timeoutInterval = 10
        if let range = resource.range {
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
        let finalURL = response.url ?? resource.url
        if let range = resource.range, status == 200 {
            guard range.upperBound <= data.count else { throw URLError(.badServerResponse) }
            return (data.subdata(in: data.startIndex + range.lowerBound..<data.startIndex + range.upperBound), finalURL)
        }
        return (data, finalURL)
    }

    /// How much audio one hand-off carries: about a quarter second at radio bitrates.
    private static let chunkSize = 4096

    /// Hands `audio` to AudioStreaming on its source queue a small piece at a time, each after the
    /// last was taken; false once this run was closed. AudioStreaming parses on that queue and
    /// blocks it while its buffer is full, and `AudioPlayer.stop()` queues its clean-up there: a
    /// backlog of whole segments (a VOD playlist is all of them) made that clean-up run after the
    /// next station was queued, and cancel it. One small piece in flight keeps the queue clear.
    private func deliver(_ audio: Data, metadata: [String: String]?, generation: Int) async -> Bool {
        let chunks = audio.isEmpty ? [Data()] : stride(from: 0, to: audio.count, by: Self.chunkSize).map {
            audio.subdata(in: audio.startIndex + $0..<audio.startIndex + min($0 + Self.chunkSize, audio.count))
        }
        for (index, chunk) in chunks.enumerated() {
            let chunkMetadata = index == 0 ? metadata : nil
            let taken: Bool = await withCheckedContinuation { continuation in
                underlyingQueue.async { [weak self] in
                    guard let self, self.lock.withLock({ self.generation == generation }),
                          let delegate = self.delegate else {
                        continuation.resume(returning: false)
                        return
                    }
                    if let chunkMetadata { delegate.metadataReceived(data: chunkMetadata) }
                    if !chunk.isEmpty {
                        if self.position == 0 { self.audioFileHint = HLSSegment.fileType(of: chunk) }
                        self.position += chunk.count
                        delegate.dataAvailable(source: self, data: chunk)
                    }
                    continuation.resume(returning: true)
                }
            }
            guard taken else { return false }
        }
        return true
    }

    private func finish(generation: Int, error: Error?) {
        underlyingQueue.async { [weak self] in
            guard let self, self.lock.withLock({ self.generation == generation }),
                  let delegate = self.delegate else { return }
            if let error { delegate.errorOccurred(source: self, error: error) } else { delegate.endOfFileOccurred(source: self) }
        }
    }
}
