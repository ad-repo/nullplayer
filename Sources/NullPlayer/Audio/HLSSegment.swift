import AudioToolbox
import CommonCrypto
import Foundation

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

    /// An AES-128 segment (CBC, PKCS7 padding) in the clear.
    static func decryptAES128(_ data: [UInt8], key: [UInt8], iv: [UInt8]) throws -> [UInt8] {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128 else { throw URLError(.cannotDecodeContentData) }
        var output = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var written = 0
        let status = CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                             key, key.count, iv, data, data.count, &output, output.count, &written)
        guard status == kCCSuccess else { throw URLError(.cannotDecodeContentData) }
        return Array(output.prefix(written))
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
        var pesHeaders: [Int: PESHeader] = [:]  // per PID, a header that runs past its packet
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
            var startsPES = false
            if unitStart, payload + 3 <= end, bytes[payload] == 0, bytes[payload + 1] == 0, bytes[payload + 2] == 1 {
                startsPES = true
                // ponytail: a stream id that falls in the next packet is not read, so the audio PID waits for the next PES start.
                if audioPID == nil, payload + 4 <= end, (0xC0...0xDF).contains(bytes[payload + 3]) { audioPID = pid }
                pesHeaders[pid] = PESHeader()
            }
            // Stuffing can leave a PES header split across packets, so its bytes are skipped wherever they end.
            if var header = pesHeaders[pid] {
                while payload < end, !header.isComplete {
                    if header.seen == 8 { header.length = 9 + Int(bytes[payload]) }
                    header.seen += 1
                    payload += 1
                }
                pesHeaders[pid] = header.isComplete ? nil : header
            }
            if startsPES, pesHeaders[pid] == nil, id3PID == nil, payload + 3 <= end,
               bytes[payload..<payload + 3].elementsEqual("ID3".utf8) {
                id3PID = pid
            }
            guard payload < end else { continue }
            if pid == audioPID { audio += bytes[payload..<end] } else if pid == id3PID { id3 += bytes[payload..<end] }
        }
        return (audio, id3)
    }

    /// A PES header being read: its bytes so far, and its total length once byte 8 (the header data length) is.
    private struct PESHeader {
        var seen = 0
        var length = 9
        var isComplete: Bool { seen == length }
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
