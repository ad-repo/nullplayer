import AudioStreaming
import AudioToolbox
import CommonCrypto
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
        XCTAssertEqual(playlist.segments.map(\.resource.url.absoluteString), [
            "https://radio.example/accs3/fip_1213280.ts?id=radiofrance",
            "https://cdn.example/1213281.aac",
            "https://radio.example/live/seg-1213282.aac",
        ])
        XCTAssertNil(playlist.segments[0].metadata)
        XCTAssertEqual(playlist.segments[1].metadata, ["title": "Clarity", "artist": "Zedd / Foxes"])
        XCTAssertEqual(playlist.segments[2].metadata, ["StreamTitle": "The Meters - Darling, Darling, Darling"])
    }

    func testAES128KeysAndFMP4InitSectionsApplyToTheSegmentsAfterThem() throws {
        let media = """
        #EXTM3U
        #EXT-X-TARGETDURATION:4
        #EXT-X-MEDIA-SEQUENCE:258
        #EXT-X-MAP:URI="init.mp4",BYTERANGE="616@0"
        #EXT-X-KEY:METHOD=AES-128,URI="https://keys.example/k?a=1,b=2"
        #EXTINF:4,
        #EXT-X-BYTERANGE:1000@616
        main.mp4
        #EXT-X-KEY:METHOD=AES-128,URI="k2",IV=0x0102
        #EXTINF:4,
        #EXT-X-BYTERANGE:500
        main.mp4
        #EXT-X-KEY:METHOD=NONE
        #EXTINF:4,
        clear.m4s
        #EXT-X-ENDLIST
        """
        let playlist = try HLSPlaylist(media: media, base: base)
        XCTAssertTrue(playlist.ended)
        XCTAssertEqual(playlist.segments.map(\.sequence), [258, 259, 260])
        XCTAssertEqual(playlist.segments.map(\.resource.range), [616..<1616, 1616..<2116, nil],
                       "a BYTERANGE without an offset continues the last range of that file")
        XCTAssertEqual(playlist.segments[0].map, HLSResource(url: URL(string: "https://radio.example/live/init.mp4")!, range: 0..<616))
        XCTAssertEqual(playlist.segments[0].key?.url.absoluteString, "https://keys.example/k?a=1,b=2", "a quoted URI keeps its commas")
        XCTAssertEqual(playlist.segments[0].key?.iv, [UInt8](repeating: 0, count: 14) + [0x01, 0x02], "no IV: the sequence number (258)")
        XCTAssertEqual(playlist.segments[1].key?.iv, [UInt8](repeating: 0, count: 14) + [0x01, 0x02])
        XCTAssertEqual(playlist.segments[1].key?.url.absoluteString, "https://radio.example/live/k2")
        XCTAssertNil(playlist.segments[2].key)
    }

    func testSampleAESIsRefused() {
        let fairPlay = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://k\"\n#EXTINF:4,\na.ts"
        XCTAssertThrowsError(try HLSPlaylist(media: fairPlay, base: base)) { XCTAssertTrue($0 is HLSPlaylist.Unsupported) }
    }

    func testAnAES128SegmentDecrypts() throws {
        let key = [UInt8](0..<16), iv = HLSPlaylist.ivBytes(7), clear = [UInt8]((0..<100).map { UInt8($0) })
        var sealed = [UInt8](repeating: 0, count: 128)
        var written = 0
        XCTAssertEqual(CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                               key, 16, iv, clear, clear.count, &sealed, sealed.count, &written), Int32(kCCSuccess))
        XCTAssertEqual(try HLSSegment.decryptAES128(Array(sealed.prefix(written)), key: key, iv: iv), clear)
        XCTAssertThrowsError(try HLSSegment.decryptAES128(Array(sealed.prefix(written)), key: [1, 2], iv: iv))
    }

    func testAnFMP4FragmentBecomesADTSFrames() throws {
        // AAC-LC, 44.1 kHz (index 4), stereo: AudioSpecificConfig 0x12 0x10.
        let track = try HLSFragmentedMP4.audioTrack(inInit: initSection(trackID: 2, audioSpecificConfig: [0x12, 0x10]))
        XCTAssertEqual(track, .init(trackID: 2, profile: 1, frequencyIndex: 4, channelConfiguration: 2, defaultSampleSize: 0))

        let samples: [[UInt8]] = [[0xA1, 0xA2, 0xA3], [0xB1, 0xB2]]
        let frames = HLSFragmentedMP4.adtsFrames(inFragment: fragment(trackID: 2, samples: samples), track: track)
        let header0 = HLSFragmentedMP4.adtsHeader(track, payloadSize: 3)
        XCTAssertEqual(frames, header0 + samples[0] + HLSFragmentedMP4.adtsHeader(track, payloadSize: 2) + samples[1])
        XCTAssertEqual(header0, [0xFF, 0xF1, 0x50, 0x80, 0x01, 0x5F, 0xFC], "LC, 44.1 kHz, 2 ch, 10 bytes")
        XCTAssertEqual(HLSFragmentedMP4.adtsFrames(inFragment: fragment(trackID: 9, samples: samples), track: track), [],
                       "another track's samples are left out")
    }

    func testARunWithoutADataOffsetContinuesAfterThePreviousRun() throws {
        let track = try HLSFragmentedMP4.audioTrack(inInit: initSection(trackID: 2, audioSpecificConfig: [0x12, 0x10]))
        let samples: [[UInt8]] = [[0xA1, 0xA2, 0xA3], [0xB1, 0xB2], [0xC1]]
        let tfhd = box("tfhd", [0, 0x02, 0, 0] + be(2, 4))
        func moof(dataOffset: Int) -> [UInt8] {
            // The first run names the data; the second has no data offset and follows the first.
            let first = box("trun", [0, 0, 0x02, 0x01] + be(2, 4) + be(dataOffset, 4) + samples[0...1].flatMap { be($0.count, 4) })
            let second = box("trun", [0, 0, 0x02, 0x00] + be(1, 4) + samples[2...].flatMap { be($0.count, 4) })
            return box("moof", box("mfhd", [0, 0, 0, 0, 0, 0, 0, 1]) + box("traf", tfhd + first + second))
        }
        let fragment = moof(dataOffset: moof(dataOffset: 0).count + 8) + box("mdat", samples.flatMap { $0 })
        let expected = samples.flatMap { HLSFragmentedMP4.adtsHeader(track, payloadSize: $0.count) + $0 }
        XCTAssertEqual(HLSFragmentedMP4.adtsFrames(inFragment: fragment, track: track), expected)
    }

    func testAMalformedAES128IVIsAnErrorNotTheSequenceIV() {
        let media = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-KEY:METHOD=AES-128,URI=\"k\",IV=0xZZ\n#EXTINF:4,\na.aac"
        XCTAssertThrowsError(try HLSPlaylist(media: media, base: base))
    }

    func testMalformedInitBoxesAreRefusedNotTrapped() {
        let tkhd = box("tkhd", [UInt8](repeating: 0, count: 84))
        let hdlr = box("hdlr", [0, 0, 0, 0, 0, 0, 0, 0] + Array("soun".utf8) + [UInt8](repeating: 0, count: 13))
        func moov(stsd: [UInt8]) -> [UInt8] {
            box("moov", box("trak", tkhd + box("mdia", hdlr + box("minf", box("stbl", stsd)))))
        }
        let emptyStsd = box("stsd", [])
        let shortEntry = box("stsd", [0, 0, 0, 0] + be(1, 4) + box("mp4a", [UInt8](repeating: 0, count: 10)))
        let shortESDS = box("stsd", [0, 0, 0, 0] + be(1, 4) + box("mp4a", [UInt8](repeating: 0, count: 28) + box("esds", [0, 0])))
        for stsd in [emptyStsd, shortEntry, shortESDS] {
            XCTAssertThrowsError(try HLSFragmentedMP4.audioTrack(inInit: moov(stsd: stsd)))
        }
    }

    func testHostileBoxAndSampleOffsetsAreSkippedNotTrapped() throws {
        let track = try HLSFragmentedMP4.audioTrack(inInit: initSection(trackID: 2, audioSpecificConfig: [0x12, 0x10]))
        // An extended size of Int.max after an 8-byte box: `p + size` would overflow.
        XCTAssertEqual(HLSFragmentedMP4.adtsFrames(inFragment: box("free", []) + be(1, 4) + Array("mdat".utf8) + be(Int.max, 8),
                                                   track: track), [])
        func fragment(tfhdFlags: [UInt8], base: Int, dataOffset: Int) -> [UInt8] {
            let tfhd = box("tfhd", tfhdFlags + be(2, 4) + (tfhdFlags[3] & 1 == 1 ? be(base, 8) : []))
            let trun = box("trun", [0, 0, 0x02, 0x01] + be(1, 4) + be(dataOffset, 4) + be(1, 4))
            return box("moof", box("mfhd", [0, 0, 0, 0, 0, 0, 0, 1]) + box("traf", tfhd + trun)) + box("mdat", [0xA1])
        }
        // A data offset of -1 from the moof's start, and a base offset of Int.max plus Int32.max, which wraps.
        XCTAssertEqual(HLSFragmentedMP4.adtsFrames(inFragment: fragment(tfhdFlags: [0, 0x02, 0, 0], base: 0, dataOffset: -1),
                                                   track: track), [])
        XCTAssertEqual(HLSFragmentedMP4.adtsFrames(inFragment: fragment(tfhdFlags: [0, 0x02, 0, 0x01], base: Int.max,
                                                                         dataOffset: Int(Int32.max)), track: track), [])
    }

    func testATfhdWithoutADefaultSizeInheritsTheTrexDefault() throws {
        // trex: track 2, default_sample_size 3.
        let trex = box("trex", [0, 0, 0, 0] + be(2, 4) + be(1, 4) + be(0, 4) + be(3, 4) + be(0, 4))
        let track = try HLSFragmentedMP4.audioTrack(inInit: initSection(trackID: 2, audioSpecificConfig: [0x12, 0x10],
                                                                        extra: box("mvex", trex)))
        XCTAssertEqual(track.defaultSampleSize, 3)
        let samples: [[UInt8]] = [[0xA1, 0xA2, 0xA3], [0xB1, 0xB2, 0xB3]]
        let tfhd = box("tfhd", [0, 0x02, 0, 0] + be(2, 4))  // no default size: the trun gives none either
        func moof(dataOffset: Int) -> [UInt8] {
            box("moof", box("mfhd", [0, 0, 0, 0, 0, 0, 0, 1])
                + box("traf", tfhd + box("trun", [0, 0, 0, 0x01] + be(2, 4) + be(dataOffset, 4))))
        }
        let fragment = moof(dataOffset: moof(dataOffset: 0).count + 8) + box("mdat", samples.flatMap { $0 })
        XCTAssertEqual(HLSFragmentedMP4.adtsFrames(inFragment: fragment, track: track),
                       samples.flatMap { HLSFragmentedMP4.adtsHeader(track, payloadSize: 3) + $0 })
    }

    func testMalformedByteRangesAreRefusedNotTrapped() {
        let head = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n"
        for tags in ["#EXT-X-BYTERANGE:-1\n#EXTINF:4,\na.aac",
                     "#EXT-X-BYTERANGE:1@-5\n#EXTINF:4,\na.aac",
                     "#EXT-X-BYTERANGE:1@9223372036854775807\n#EXTINF:4,\na.aac",
                     "#EXT-X-MAP:URI=\"i.mp4\",BYTERANGE=\"-1\"\n#EXTINF:4,\na.m4s"] {
            XCTAssertThrowsError(try HLSPlaylist(media: head + tags, base: base), tags)
        }
    }

    func testAnIVLongerThan16BytesIsAnErrorNotATrap() {
        let media = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-KEY:METHOD=AES-128,URI=\"k\",IV=0x"
            + String(repeating: "1", count: 33) + "\n#EXTINF:4,\na.aac"
        XCTAssertThrowsError(try HLSPlaylist(media: media, base: base))
    }

    func testAPESStreamIDInTheLastByteOfAPacketIsNotRead() {
        // The PES start code fills the packet's last three bytes, so its stream id is in the next packet.
        XCTAssertEqual(HLSSegment.demuxTS(tsPacket(pid: 0x100, start: true, payload: [0, 0, 1])).audio, [])
    }

    func testAShortAES128KeyIsNotCached() async {
        let keyURL = URL(string: "https://radio.example/key.bin")!
        let fetched = URLLog()
        let segment = HLSPlaylist.Segment(resource: HLSResource(url: URL(string: "https://radio.example/seg.aac")!),
                                          sequence: 0, metadata: nil,
                                          key: (keyURL, [UInt8](repeating: 0, count: 16)), map: nil)
        var reader = HLSSegmentReader(fetch: { resource in
            fetched.append(resource.url)
            return (Data([1, 2]), resource.url)  // a two-byte "key"
        })
        for _ in 0..<2 {
            do {
                _ = try await reader.audio(for: segment)
                XCTFail("a two-byte key was accepted")
            } catch {}
        }
        XCTAssertEqual(fetched.urls.filter { $0 == keyURL }.count, 2, "the bad key was cached")
    }

    func testHEAACPlaysAsItsCoreAndOtherCodecsAreRefused() throws {
        // HE-AAC (object type 5), core 24 kHz (index 6), stereo, SBR at 48 kHz (index 3), core LC.
        let heAAC: [UInt8] = [0x2B, 0x11, 0x88, 0x00]
        XCTAssertEqual(HLSFragmentedMP4.adtsTrack(trackID: 1, defaultSampleSize: 0, audioSpecificConfig: heAAC),
                       .init(trackID: 1, profile: 1, frequencyIndex: 6, channelConfiguration: 2, defaultSampleSize: 0))
        XCTAssertNil(HLSFragmentedMP4.adtsTrack(trackID: 1, defaultSampleSize: 0, audioSpecificConfig: [0xF8, 0x00]), "object type 31 escapes")
        var ec3 = initSection(trackID: 1, audioSpecificConfig: [0x12, 0x10])
        let mp4a = ec3.indices.first { ec3[$0..<$0 + 4].elementsEqual("mp4a".utf8) }!
        ec3.replaceSubrange(mp4a..<mp4a + 4, with: Array("ec-3".utf8))
        XCTAssertThrowsError(try HLSFragmentedMP4.audioTrack(inInit: ec3)) { XCTAssertTrue($0 is HLSPlaylist.Unsupported) }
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

    func testAPESHeaderSplitAcrossPacketsIsSkipped() {
        // Stuffing leaves the first packet with 5 payload bytes: the PES header's length byte is in the next one.
        let audio1 = [UInt8](repeating: 0xA1, count: 20), audio2 = [UInt8](repeating: 0xA2, count: 30)
        let header = pes(streamID: 0xC0)
        let segment = tsPacket(pid: 0x100, start: true, payload: Array(header[0..<5]))
            + tsPacket(pid: 0x100, start: false, payload: Array(header[5...]) + audio1)
            + tsPacket(pid: 0x100, start: false, payload: audio2)
        XCTAssertEqual(HLSSegment.demuxTS(segment).audio, audio1 + audio2, "no header bytes in the audio")
    }

    func testASequenceThatOverflowsIsRefusedNotTrapped() throws {
        let head = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n"
        XCTAssertThrowsError(try HLSPlaylist(media: head + "#EXT-X-MEDIA-SEQUENCE:9223372036854775807\n#EXTINF:4,\na.aac", base: base))
        XCTAssertThrowsError(try HLSPlaylist(media: head + "#EXTINF:4,\na.aac\n#EXT-X-MEDIA-SEQUENCE:9223372036854775807", base: base))
        XCTAssertEqual(try HLSPlaylist(media: head + "#EXT-X-MEDIA-SEQUENCE:-9223372036854775808\n#EXTINF:4,\na.aac", base: base).sequence, 0)
        for duration in ["inf", "nan", "1e300"] {
            let playlist = try HLSPlaylist(media: "#EXTM3U\n#EXT-X-TARGETDURATION:\(duration)\n#EXTINF:4,\na.aac", base: base)
            XCTAssertTrue(playlist.targetDuration.isFinite && playlist.targetDuration <= 60, duration)
        }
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

    /// Counts the failed reloads and reports the stream's error.
    private final class FailureDelegate: AudioStreamSourceDelegate {
        let failed: XCTestExpectation
        private(set) var errors: [Error] = []

        init(failed: XCTestExpectation) { self.failed = failed }

        func dataAvailable(source: CoreAudioStreamSource, data: Data) {}
        func errorOccurred(source: CoreAudioStreamSource, error: Error) {
            errors.append(error)
            failed.fulfill()
        }
        func endOfFileOccurred(source: CoreAudioStreamSource) {}
        func metadataReceived(data: [String: String]) {}
    }

    /// The URLs a fake network was asked for, from any thread.
    private final class URLLog: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [URL] = []
        var urls: [URL] { lock.withLock { stored } }
        func append(_ url: URL) { lock.withLock { stored.append(url) } }
    }

    private struct NetworkDown: Error {}

    func testThreeFailedReloadsEndTheStreamWithTheLastError() async {
        // Each reload fails at once; the stream gives up on the third, after two one-second retries.
        let failed = expectation(description: "stream errored")
        let source = HLSAudioSource(playlistURL: base, queue: DispatchQueue(label: "hls-test"),
                                    fetch: { _ in throw NetworkDown() })
        let delegate = FailureDelegate(failed: failed)
        source.delegate = delegate
        source.seek(at: 0)
        await fulfillment(of: [failed], timeout: 10)
        source.close()
        XCTAssertTrue(delegate.errors.first is NetworkDown)
    }

    func testAPlaylistRedirectResolvesItsEntriesAgainstTheFinalURL() async {
        let media = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:1\n#EXTINF:4,\nseg.aac\n"
        let final = URL(string: "https://cdn.radio.example/live/media.m3u8")!
        let fetched = URLLog()
        let segmentFetched = expectation(description: "segment fetched")
        let source = HLSAudioSource(playlistURL: base, queue: DispatchQueue(label: "hls-test"), fetch: { resource in
            fetched.append(resource.url)
            if resource.url.lastPathComponent == "seg.aac" {
                segmentFetched.fulfill()
                return (Data([0xAA]), resource.url)
            }
            return (Data(media.utf8), final)  // the playlist redirected
        })
        source.delegate = FailureDelegate(failed: XCTestExpectation(description: "not expected to fail"))
        source.seek(at: 0)
        await fulfillment(of: [segmentFetched], timeout: 10)
        source.close()
        XCTAssertTrue(fetched.urls.contains(URL(string: "https://cdn.radio.example/live/seg.aac")!))
    }

    func testAPublicStationReachesNoPrivateAddress() async {
        let media = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nhttp://192.168.1.20/private.aac\n"
        let fetched = URLLog()
        let refused = expectation(description: "stream refused")
        let source = HLSAudioSource(playlistURL: base, queue: DispatchQueue(label: "hls-test"), fetch: { resource in
            fetched.append(resource.url)
            return (Data(media.utf8), resource.url)
        })
        let delegate = FailureDelegate(failed: refused)
        source.delegate = delegate
        source.seek(at: 0)
        await fulfillment(of: [refused], timeout: 10)
        source.close()
        XCTAssertTrue(delegate.errors.first is HLSPlaylist.Unsupported)
        XCTAssertEqual(fetched.urls, [base], "only the public playlist was requested")
    }

    private func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
        be(payload.count + 8, 4) + Array(type.utf8) + payload
    }

    private func be(_ value: Int, _ size: Int) -> [UInt8] {
        (0..<size).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }

    /// moov › trak (tkhd, mdia › hdlr `soun`, minf › stbl › stsd › mp4a › esds).
    private func initSection(trackID: Int, audioSpecificConfig: [UInt8], extra: [UInt8] = []) -> [UInt8] {
        let decoderSpecific = [UInt8(5), UInt8(audioSpecificConfig.count)] + audioSpecificConfig
        let decoderConfig = [UInt8(4), UInt8(13 + decoderSpecific.count), 0x40, 0x15] + [UInt8](repeating: 0, count: 11) + decoderSpecific
        let esDescriptor = [UInt8(3), UInt8(3 + decoderConfig.count), 0, 1, 0] + decoderConfig
        let esds = box("esds", [0, 0, 0, 0] + esDescriptor)
        let mp4a = box("mp4a", [UInt8](repeating: 0, count: 6) + [0, 1] + [UInt8](repeating: 0, count: 8)
                       + [0, 2, 0, 16, 0, 0, 0, 0] + be(44100 << 16, 4) + esds)
        let stsd = box("stsd", [0, 0, 0, 0] + be(1, 4) + mp4a)
        let hdlr = box("hdlr", [0, 0, 0, 0, 0, 0, 0, 0] + Array("soun".utf8) + [UInt8](repeating: 0, count: 13))
        let mdia = box("mdia", hdlr + box("minf", box("stbl", stsd)))
        let tkhd = box("tkhd", [0, 0, 0, 0] + [UInt8](repeating: 0, count: 8) + be(trackID, 4) + [UInt8](repeating: 0, count: 68))
        return box("ftyp", Array("iso6".utf8) + [0, 0, 0, 0]) + box("moov", box("trak", tkhd + mdia) + extra)
    }

    /// moof › traf (tfhd default-base-is-moof, trun with data offset and sizes), then mdat.
    private func fragment(trackID: Int, samples: [[UInt8]]) -> [UInt8] {
        let tfhd = box("tfhd", [0, 0x02, 0, 0] + be(trackID, 4))
        func moof(dataOffset: Int) -> [UInt8] {
            let trun = box("trun", [0, 0, 0x02, 0x01] + be(samples.count, 4) + be(dataOffset, 4)
                           + samples.flatMap { be($0.count, 4) })
            return box("moof", box("mfhd", [0, 0, 0, 0, 0, 0, 0, 1]) + box("traf", tfhd + trun))
        }
        let size = moof(dataOffset: 0).count
        return moof(dataOffset: size + 8) + box("mdat", samples.flatMap { $0 })
    }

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
