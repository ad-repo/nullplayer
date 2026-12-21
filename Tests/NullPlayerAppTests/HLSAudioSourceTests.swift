import AudioToolbox
import XCTest
@testable import NullPlayer

/// HLS radio (#1126): playlists, segment unpacking and metadata, without the network.
final class HLSAudioSourceTests: XCTestCase {
    private let base = URL(string: "https://radio.example/live/hifi.m3u8?id=1")!

    func testAMasterPlaylistPicksItsHighestBandwidthVariant() {
        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=107000,AVERAGE-BANDWIDTH=900000,CODECS="mp4a.40.2"
        lofi.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=280000,AVERAGE-BANDWIDTH=268000,CODECS="mp4a.40.2"
        hifi.m3u8?id=2
        #EXT-X-STREAM-INF:BANDWIDTH=185000
        midfi.m3u8
        """
        XCTAssertEqual(HLSPlaylist.bestVariant(in: master, base: base)?.absoluteString,
                       "https://radio.example/live/hifi.m3u8?id=2", "AVERAGE-BANDWIDTH is not BANDWIDTH")
        XCTAssertNil(HLSPlaylist.bestVariant(in: "#EXTM3U\n#EXT-X-TARGETDURATION:4\nseg.ts", base: base))
    }

    func testAMediaPlaylistListsItsSegmentsWithTheirTitles() throws {
        let media = """
        #EXTM3U
        #EXT-X-TARGETDURATION:4
        #EXT-X-MEDIA-SEQUENCE:1213280
        #EXTINF:4.000,
        /accs3/fip_1213280.ts?id=radiofrance
        #EXTINF:10,title="Clarity",artist="Zedd / Foxes",url="song_spot=\\"M\\""
        https://cdn.example/1213281.aac
        #EXTINF:4.99,The Meters - Darling, Darling, Darling
        seg-1213282.aac
        """
        let playlist = try HLSPlaylist(media: media, base: base)
        XCTAssertEqual(playlist.targetDuration, 4)
        XCTAssertEqual(playlist.sequence, 1213280)
        XCTAssertFalse(playlist.ended)
        XCTAssertEqual(playlist.segments.map(\.url.absoluteString), [
            "https://radio.example/accs3/fip_1213280.ts?id=radiofrance",
            "https://cdn.example/1213281.aac",
            "https://radio.example/live/seg-1213282.aac",
        ])
        XCTAssertNil(playlist.segments[0].metadata)
        XCTAssertEqual(playlist.segments[1].metadata, ["title": "Clarity", "artist": "Zedd / Foxes"])
        XCTAssertEqual(playlist.segments[2].metadata, ["StreamTitle": "The Meters - Darling, Darling, Darling"])
    }

    func testFMP4AndEncryptedPlaylistsAreRefused() {
        let fmp4 = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:4,\na.m4s"
        let encrypted = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-KEY:METHOD=AES-128,URI=\"k\"\n#EXTINF:4,\na.ts"
        XCTAssertThrowsError(try HLSPlaylist(media: fmp4, base: base)) { XCTAssertTrue($0 is HLSPlaylist.Unsupported) }
        XCTAssertThrowsError(try HLSPlaylist(media: encrypted, base: base)) { XCTAssertTrue($0 is HLSPlaylist.Unsupported) }
    }

    func testPackedAudioLosesItsID3TagAndKeepsItsTitle() {
        let adts: [UInt8] = [0xFF, 0xF1, 0x50, 0x80, 0x01, 0x7F, 0xFC, 0xAA]
        let segment = Data(id3([("TIT2", "Darling"), ("TPE1", "The Meters")]) + adts)
        let unpacked = HLSSegment.unpack(segment)
        XCTAssertEqual([UInt8](unpacked.audio), adts)
        XCTAssertEqual(unpacked.metadata, ["title": "Darling", "artist": "The Meters"])
        XCTAssertEqual(HLSSegment.fileType(of: unpacked.audio), kAudioFileAAC_ADTSType)
        XCTAssertEqual(HLSSegment.fileType(of: Data([0x00, 0xFF, 0xFB, 0x90, 0x00])), kAudioFileMP3Type)
    }

    func testMPEGTSGivesUpItsAudioPESPayloadAndID3Tag() {
        let audio1 = [UInt8](repeating: 0xA1, count: 100), audio2 = [UInt8](repeating: 0xA2, count: 184)
        let tag = id3([("TIT2", "Clarity")])
        let segment = tsPacket(pid: 0, start: true, payload: [0x00, 0x00, 0xB0, 0x0D])  // PAT, ignored
            + tsPacket(pid: 0x100, start: true, payload: pes(streamID: 0xC0) + audio1)
            + tsPacket(pid: 0x102, start: true, payload: pes(streamID: 0xBD) + tag)
            + tsPacket(pid: 0x100, start: false, payload: audio2)
        let (audio, id3Tag) = HLSSegment.demuxTS(segment)
        XCTAssertEqual(audio, audio1 + audio2)
        XCTAssertEqual(HLSSegment.id3Metadata(id3Tag), ["title": "Clarity"])
        XCTAssertEqual(HLSSegment.unpack(Data(segment)).metadata, ["title": "Clarity"])
    }

    func testOnlyRemoteM3U8URLsPlayAsHLS() {
        XCTAssertTrue(HLSAudioSource.handles(base))
        XCTAssertFalse(HLSAudioSource.handles(URL(string: "https://radio.example/stream.mp3")!))
        XCTAssertFalse(HLSAudioSource.handles(URL(fileURLWithPath: "/tmp/list.m3u8")))
    }

    func testTheTitleAttributeIsNotTakenFromASubtitle() {
        XCTAssertEqual(HLSPlaylist.metadata(inTitle: #"-1,subtitle="Live",title="Clarity""#), ["title": "Clarity"])
        XCTAssertEqual(HLSPlaylist.metadata(inTitle: #"-1,subtitle="Live""#), ["StreamTitle": #"subtitle="Live""#])
    }

    func testResolutionPlaysHLSAsItIsAndReadsAStationList() {
        let media = URL(string: "https://radio.example/live/hifi.m3u8")!
        XCTAssertEqual(RadioManager.parsePlaylistForStreamURL("#EXTM3U\n#EXT-X-TARGETDURATION:4", sourceURL: media), media)

        let list = "#EXTM3U\n#EXTINF:-1,Station\nhttps://radio.example/station.mp3\n"
        for name in ["stations.m3u", "stations.m3u8"] {
            XCTAssertEqual(RadioManager.parsePlaylistForStreamURL(list, sourceURL: URL(string: "https://radio.example/\(name)")!)?
                .absoluteString, "https://radio.example/station.mp3", "\(name) is a station list, not HLS")
        }
    }

    // MARK: - Builders

    /// An ID3v2.4 tag of UTF-8 text frames.
    private func id3(_ frames: [(String, String)]) -> [UInt8] {
        let body = frames.flatMap { id, text -> [UInt8] in
            let content = [UInt8(3)] + Array(text.utf8)
            return Array(id.utf8) + syncsafe(content.count) + [0, 0] + content
        }
        return Array("ID3".utf8) + [4, 0, 0] + syncsafe(body.count) + body
    }

    private func syncsafe(_ n: Int) -> [UInt8] {
        [21, 14, 7, 0].map { UInt8((n >> $0) & 0x7F) }
    }

    /// A PES header with no optional fields.
    private func pes(streamID: UInt8) -> [UInt8] {
        [0, 0, 1, streamID, 0, 0, 0x80, 0x00, 0x00]
    }

    /// One 188-byte packet; a short payload is padded by an adaptation field.
    private func tsPacket(pid: Int, start: Bool, payload: [UInt8]) -> [UInt8] {
        let header: [UInt8] = [0x47, (start ? 0x40 : 0) | UInt8(pid >> 8), UInt8(pid & 0xFF)]
        let room = 184 - payload.count
        precondition(room >= 0)
        if room == 0 { return header + [0x10] + payload }
        let stuffing = room == 1 ? [] : [0x00] + [UInt8](repeating: 0xFF, count: room - 2)
        return header + [0x30, UInt8(room - 1)] + stuffing + payload
    }
}
