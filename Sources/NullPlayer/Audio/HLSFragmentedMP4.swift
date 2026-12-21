import Foundation

/// fMP4 (CMAF) HLS audio, turned into the ADTS AAC stream AudioStreaming already plays: the init
/// section names the AAC track and its AudioSpecificConfig, and each fragment's samples get an ADTS
/// header. AudioFileStream cannot parse fragmented MP4 itself. AAC only (LC, and HE-AAC through its
/// LC core); other codecs and CENC-encrypted tracks are refused.
enum HLSFragmentedMP4 {
    /// The audio track of an init section, as ADTS needs it.
    struct AudioTrack: Equatable {
        let trackID: UInt32
        let profile: Int          // ADTS profile: AAC object type - 1
        let frequencyIndex: Int
        let channelConfiguration: Int
        let defaultSampleSize: Int    // moov/mvex/trex default_sample_size; 0 when absent
    }

    static func audioTrack(inInit bytes: [UInt8]) throws -> AudioTrack {
        let unsupported = HLSPlaylist.Unsupported(errorDescription: "This HLS fMP4 stream's audio is not AAC")
        guard let moov = boxes(bytes, in: 0..<bytes.count).first(where: { $0.type == "moov" }) else {
            throw URLError(.cannotParseResponse)
        }
        for trak in boxes(bytes, in: moov.payload) where trak.type == "trak" {
            guard let mdia = child("mdia", of: trak, bytes),
                  let hdlr = child("hdlr", of: mdia, bytes), hdlr.payload.count >= 12,
                  type(bytes, at: hdlr.payload.lowerBound + 8) == "soun",
                  let tkhd = child("tkhd", of: trak, bytes), tkhd.payload.count >= 24 else { continue }
            let trackID = UInt32(integer(bytes, at: tkhd.payload.lowerBound + (bytes[tkhd.payload.lowerBound] == 1 ? 20 : 12), size: 4))
            // Each payload is checked against the length its ranges need before those ranges are formed.
            guard let stsd = path(["minf", "stbl", "stsd"], from: mdia, bytes), stsd.payload.count >= 8,
                  let entry = boxes(bytes, in: stsd.payload.lowerBound + 8..<stsd.payload.upperBound).first,
                  entry.type == "mp4a",  // `enca` is CENC-encrypted; `ec-3`, `Opus`, `fLaC` are not AAC
                  entry.payload.count >= 28,
                  let esds = boxes(bytes, in: entry.payload.lowerBound + 28..<entry.payload.upperBound)
                      .first(where: { $0.type == "esds" }),
                  esds.payload.count >= 4,
                  let config = audioSpecificConfig(inESDS: Array(bytes[esds.payload.lowerBound + 4..<esds.payload.upperBound])),
                  let track = adtsTrack(trackID: trackID, defaultSampleSize: trexDefaultSize(bytes, moov: moov, trackID: trackID),
                                        audioSpecificConfig: config) else { throw unsupported }
            return track
        }
        throw unsupported
    }

    /// The `trex` default sample size of `trackID`, which a `tfhd` without one inherits (0 when absent).
    private static func trexDefaultSize(_ bytes: [UInt8], moov: Box, trackID: UInt32) -> Int {
        guard let mvex = child("mvex", of: moov, bytes),
              let trex = boxes(bytes, in: mvex.payload).first(where: {
                  $0.type == "trex" && $0.payload.count >= 20
                      && UInt32(integer(bytes, at: $0.payload.lowerBound + 4, size: 4)) == trackID
              }) else { return 0 }
        return integer(bytes, at: trex.payload.lowerBound + 16, size: 4)
    }

    /// Every sample of `track` in a media segment's `moof`/`mdat` pairs, each as one ADTS frame.
    static func adtsFrames(inFragment bytes: [UInt8], track: AudioTrack) -> [UInt8] {
        var frames: [UInt8] = []
        let top = boxes(bytes, in: 0..<bytes.count)
        for (index, moof) in top.enumerated() where moof.type == "moof" {
            let mdat = top[(index + 1)...].first { $0.type == "mdat" }
            // Where the next sample is. A run with a data offset sets it; a run without one continues
            // after the previous run, and a traf or run without a base starts at the mdat's payload.
            var cursor = mdat?.payload.lowerBound ?? bytes.count
            for traf in boxes(bytes, in: moof.payload) where traf.type == "traf" {
                guard let tfhd = child("tfhd", of: traf, bytes), tfhd.payload.count >= 8 else { continue }
                var p = tfhd.payload.lowerBound
                let tfhdFlags = integer(bytes, at: p, size: 4) & 0xFFFFFF
                guard UInt32(integer(bytes, at: p + 4, size: 4)) == track.trackID else { continue }
                p += 8
                var base = moof.start  // default-base-is-moof, and CMAF's rule for the first traf
                if tfhdFlags & 0x01 != 0 { base = integer(bytes, at: p, size: 8); p += 8; cursor = base }
                if tfhdFlags & 0x02 != 0 { p += 4 }
                if tfhdFlags & 0x08 != 0 { p += 4 }
                let defaultSize = tfhdFlags & 0x10 != 0 ? integer(bytes, at: p, size: 4) : track.defaultSampleSize
                for trun in boxes(bytes, in: traf.payload) where trun.type == "trun" {
                    var q = trun.payload.lowerBound
                    let flags = integer(bytes, at: q, size: 4) & 0xFFFFFF
                    let count = integer(bytes, at: q + 4, size: 4)
                    q += 8
                    // A hostile base or offset can wrap; a wrapped cursor is negative or past the end, and the guard refuses it.
                    if flags & 0x001 != 0 { cursor = base &+ Int(Int32(truncatingIfNeeded: integer(bytes, at: q, size: 4))); q += 4 }
                    if flags & 0x004 != 0 { q += 4 }
                    for _ in 0..<count {
                        if flags & 0x100 != 0 { q += 4 }
                        let size = flags & 0x200 != 0 ? integer(bytes, at: q, size: 4) : defaultSize
                        if flags & 0x200 != 0 { q += 4 }
                        if flags & 0x400 != 0 { q += 4 }
                        if flags & 0x800 != 0 { q += 4 }
                        guard size > 0, cursor >= 0, size <= bytes.count - cursor, q <= trun.payload.upperBound else { break }
                        frames += adtsHeader(track, payloadSize: size) + bytes[cursor..<cursor + size]
                        cursor += size
                    }
                }
            }
        }
        return frames
    }

    // MARK: - AAC

    /// ISO 14496-1 descriptors: ES_Descriptor (3) → DecoderConfigDescriptor (4) →
    /// DecoderSpecificInfo (5), which is the AudioSpecificConfig.
    static func audioSpecificConfig(inESDS bytes: [UInt8]) -> [UInt8]? {
        var p = 0
        func descriptor() -> (tag: UInt8, body: Range<Int>)? {
            guard p < bytes.count else { return nil }
            let tag = bytes[p]
            p += 1
            var size = 0
            for _ in 0..<4 {
                guard p < bytes.count else { return nil }
                let byte = bytes[p]
                p += 1
                size = size << 7 | Int(byte & 0x7F)
                if byte & 0x80 == 0 { break }
            }
            guard p + size <= bytes.count else { return nil }
            return (tag, p..<p + size)
        }
        guard let es = descriptor(), es.tag == 3, es.body.count >= 3 else { return nil }
        let esFlags = bytes[es.body.lowerBound + 2]
        p = es.body.lowerBound + 3
        if esFlags & 0x80 != 0 { p += 2 }
        if esFlags & 0x40 != 0, p < bytes.count { p += 1 + Int(bytes[p]) }
        if esFlags & 0x20 != 0 { p += 2 }
        guard let decoderConfig = descriptor(), decoderConfig.tag == 4, decoderConfig.body.count >= 13 else { return nil }
        p = decoderConfig.body.lowerBound + 13
        guard let info = descriptor(), info.tag == 5, !info.body.isEmpty else { return nil }
        return Array(bytes[info.body])
    }

    /// The ADTS fields of an AudioSpecificConfig. HE-AAC (object types 5 and 29) plays as its AAC
    /// core at the core rate; the decoder finds the SBR layer itself.
    static func adtsTrack(trackID: UInt32, defaultSampleSize: Int, audioSpecificConfig config: [UInt8]) -> AudioTrack? {
        var bit = 0
        func read(_ count: Int) -> Int? {
            var value = 0
            for _ in 0..<count {
                guard bit / 8 < config.count else { return nil }
                value = value << 1 | Int(config[bit / 8] >> (7 - bit % 8) & 1)
                bit += 1
            }
            return value
        }
        guard var objectType = read(5), let frequencyIndex = read(4), frequencyIndex < 13,
              let channels = read(4), (1...7).contains(channels) else { return nil }
        if objectType == 5 || objectType == 29 {
            guard let extensionIndex = read(4) else { return nil }
            if extensionIndex == 15 { _ = read(24) }
            guard let core = read(5) else { return nil }
            objectType = core
        }
        guard (1...4).contains(objectType) else { return nil }  // what ADTS's two profile bits hold
        return AudioTrack(trackID: trackID, profile: objectType - 1, frequencyIndex: frequencyIndex,
                          channelConfiguration: channels, defaultSampleSize: defaultSampleSize)
    }

    static func adtsHeader(_ track: AudioTrack, payloadSize: Int) -> [UInt8] {
        let length = payloadSize + 7
        return [
            0xFF, 0xF1,  // sync, MPEG-4, layer 0, no CRC
            UInt8(track.profile << 6 | track.frequencyIndex << 2 | track.channelConfiguration >> 2),
            UInt8((track.channelConfiguration & 3) << 6 | (length >> 11) & 3),
            UInt8((length >> 3) & 0xFF),
            UInt8((length & 7) << 5 | 0x1F),
            0xFC,
        ]
    }

    // MARK: - Boxes

    struct Box {
        let type: String
        let start: Int
        let payload: Range<Int>
    }

    /// The boxes laid end to end in `range`; a malformed size ends the list.
    static func boxes(_ bytes: [UInt8], in range: Range<Int>) -> [Box] {
        var result: [Box] = []
        var p = range.lowerBound
        while p + 8 <= range.upperBound {
            var size = integer(bytes, at: p, size: 4)
            var header = 8
            if size == 1, p + 16 <= range.upperBound {
                size = integer(bytes, at: p + 8, size: 8)
                header = 16
            } else if size == 0 {
                size = range.upperBound - p
            }
            guard size >= header, size <= range.upperBound - p else { break }  // not `p + size`: that can overflow
            result.append(Box(type: type(bytes, at: p + 4), start: p, payload: p + header..<p + size))
            p += size
        }
        return result
    }

    private static func child(_ type: String, of box: Box, _ bytes: [UInt8]) -> Box? {
        boxes(bytes, in: box.payload).first { $0.type == type }
    }

    private static func path(_ types: [String], from box: Box, _ bytes: [UInt8]) -> Box? {
        types.reduce(Optional(box)) { box, type in box.flatMap { child(type, of: $0, bytes) } }
    }

    private static func type(_ bytes: [UInt8], at offset: Int) -> String {
        String(decoding: bytes[offset..<offset + 4], as: UTF8.self)
    }

    private static func integer(_ bytes: [UInt8], at offset: Int, size: Int) -> Int {
        guard offset >= 0, offset + size <= bytes.count else { return 0 }
        return bytes[offset..<offset + size].reduce(0) { $0 << 8 | Int($1) }
    }
}
