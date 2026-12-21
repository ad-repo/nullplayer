import Foundation

/// Turns one HLS stream's segments into audio: each is fetched, decrypted (AES-128) and unpacked
/// (packed audio, MPEG-TS, or fMP4 re-framed as ADTS). The last AES-128 key and the fMP4 init
/// section are cached, since most segments share them.
struct HLSSegmentReader {
    /// An AES-128 key, fetched once for the segments that name its URL.
    struct Key {
        let url: URL
        let bytes: [UInt8]
    }

    /// An fMP4 init section, parsed once for the segments that name it.
    struct InitSection {
        let resource: HLSResource
        let track: HLSFragmentedMP4.AudioTrack
    }

    private let fetch: (HLSResource) async throws -> (data: Data, url: URL)
    private var key: Key?
    private var initSection: InitSection?

    init(fetch: @escaping (HLSResource) async throws -> (data: Data, url: URL)) {
        self.fetch = fetch
    }

    /// The segment's audio, and its metadata: the ID3 tag's, else the playlist's `#EXTINF` title.
    mutating func audio(for segment: HLSPlaylist.Segment) async throws -> (audio: Data, metadata: [String: String]?) {
        var bytes = [UInt8](try await fetch(segment.resource).data)
        if let segmentKey = segment.key {
            let keyBytes = try await keyBytes(for: segmentKey.url)
            bytes = try HLSSegment.decryptAES128(bytes, key: keyBytes, iv: segmentKey.iv)
        }
        if let map = segment.map {
            let track = try await audioTrack(for: map)
            return (Data(HLSFragmentedMP4.adtsFrames(inFragment: bytes, track: track)), segment.metadata)
        }
        let unpacked = HLSSegment.unpack(Data(bytes))
        return (unpacked.audio, unpacked.metadata ?? segment.metadata)
    }

    private mutating func keyBytes(for url: URL) async throws -> [UInt8] {
        if let key, key.url == url { return key.bytes }
        let bytes = [UInt8](try await fetch(HLSResource(url: url)).data)
        // Not cached unless it is an AES-128 key: a bad response is fetched again on the next try.
        guard bytes.count == 16 else { throw URLError(.cannotDecodeContentData) }
        key = Key(url: url, bytes: bytes)
        return bytes
    }

    private mutating func audioTrack(for map: HLSResource) async throws -> HLSFragmentedMP4.AudioTrack {
        if let initSection, initSection.resource == map { return initSection.track }
        let track = try HLSFragmentedMP4.audioTrack(inInit: [UInt8](try await fetch(map).data))
        initSection = InitSection(resource: map, track: track)
        return track
    }
}
