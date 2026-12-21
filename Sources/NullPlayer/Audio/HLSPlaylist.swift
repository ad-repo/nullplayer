import Foundation

/// Where a segment, init section or key lives: a URL and, for a `BYTERANGE`, the bytes of it.
struct HLSResource: Equatable {
    let url: URL
    var range: Range<Int>?
}

/// An HLS media playlist: its segments in order, and what a reload needs.
struct HLSPlaylist {
    struct Unsupported: LocalizedError {
        let errorDescription: String?
    }

    struct Segment {
        let resource: HLSResource
        let sequence: Int
        let metadata: [String: String]?
        /// AES-128: the key's URL and the IV (the playlist's, else the sequence number).
        let key: (url: URL, iv: [UInt8])?
        /// fMP4: the init section the segment's fragments need.
        let map: HLSResource?
    }

    var targetDuration: Double = 10
    var sequence = 0
    var ended = false
    var segments: [Segment] = []

    init(media text: String, base: URL) throws {
        guard text.contains("#EXT-X-TARGETDURATION") else {
            throw URLError(.cannotParseResponse)
        }
        var metadata: [String: String]?
        var key: (url: URL, iv: [UInt8]?)?
        var map: HLSResource?
        var byteRange: (length: Int, offset: Int?)?
        var lastRange: (url: URL, end: Int)?  // a BYTERANGE with no offset continues the last one
        for line in text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let value = line.value(after: "#EXT-X-TARGETDURATION:") {
                // A reload waits half of it: `inf` or a huge value would trap turning into a Duration.
                if let seconds = Double(value), seconds.isFinite { targetDuration = min(max(seconds, 0), 60) }
            } else if let value = line.value(after: "#EXT-X-MEDIA-SEQUENCE:") {
                // RFC 8216: the tag comes before the first segment. Later it would renumber segments already recorded.
                guard segments.isEmpty else { throw URLError(.cannotParseResponse) }
                sequence = max(0, Int(value) ?? 0)  // negative would overflow the segment numbering below
            } else if line.hasPrefix("#EXT-X-ENDLIST") || line == "#EXT-X-PLAYLIST-TYPE:VOD" {
                ended = true
            } else if let value = line.value(after: "#EXTINF:") {
                metadata = Self.metadata(inTitle: value)
            } else if let value = line.value(after: "#EXT-X-KEY:") {
                let attributes = Self.attributes(value)
                switch attributes["METHOD"] {
                case "NONE": key = nil
                case "AES-128":
                    guard let uri = attributes["URI"], let url = URL(string: uri, relativeTo: base)?.absoluteURL else {
                        throw URLError(.cannotParseResponse)
                    }
                    // A malformed IV would decrypt to garbage under the sequence-number IV, so it is an error.
                    let iv = try attributes["IV"].map { value -> [UInt8] in
                        guard let bytes = Self.hexBytes(value) else { throw URLError(.cannotParseResponse) }
                        return bytes
                    }
                    key = (url, iv)
                default:
                    // SAMPLE-AES is Apple's FairPlay DRM: only Apple's own players get its keys.
                    throw Unsupported(errorDescription: "HLS \(attributes["METHOD"] ?? "") encryption is not supported")
                }
            } else if let value = line.value(after: "#EXT-X-MAP:") {
                let attributes = Self.attributes(value)
                guard let uri = attributes["URI"], let url = URL(string: uri, relativeTo: base)?.absoluteURL else {
                    throw URLError(.cannotParseResponse)
                }
                let range = try attributes["BYTERANGE"].flatMap(Self.byteRange).map {
                    try Self.byteSpan(start: $0.offset ?? 0, length: $0.length)
                }
                map = HLSResource(url: url, range: range)
            } else if let value = line.value(after: "#EXT-X-BYTERANGE:") {
                byteRange = Self.byteRange(value)
            } else if !line.isEmpty, !line.hasPrefix("#"), let url = URL(string: line, relativeTo: base)?.absoluteURL {
                let range = try byteRange.map { length, offset -> Range<Int> in
                    let start = offset ?? lastRange.flatMap { $0.url == url ? $0.end : nil } ?? 0
                    return try Self.byteSpan(start: start, length: length)
                }
                if let range { lastRange = (url, range.upperBound) }
                let (number, overflow) = sequence.addingReportingOverflow(segments.count)
                guard !overflow else { throw URLError(.cannotParseResponse) }
                segments.append(Segment(resource: HLSResource(url: url, range: range), sequence: number,
                                        metadata: metadata, key: key.map { ($0.url, $0.iv ?? Self.ivBytes(number)) },
                                        map: map))
                metadata = nil
                byteRange = nil
            }
        }
        // The range the source plays is `sequence..<sequence + count`; a tag after the segments can raise it too.
        guard !sequence.addingReportingOverflow(segments.count).overflow else { throw URLError(.cannotParseResponse) }
    }

    /// `<length>[@<offset>]`.
    private static func byteRange(_ value: String) -> (length: Int, offset: Int?)? {
        let parts = value.split(separator: "@")
        guard let length = parts.first.flatMap({ Int($0) }) else { return nil }
        return (length, parts.count > 1 ? Int(parts[1]) : nil)
    }

    /// `start..<start + length`, refused unless the start is not negative, the length is positive,
    /// and the end fits an Int (a remote playlist can declare any of these).
    private static func byteSpan(start: Int, length: Int) throws -> Range<Int> {
        let (end, overflow) = start.addingReportingOverflow(length)
        guard start >= 0, length > 0, !overflow else { throw URLError(.cannotParseResponse) }
        return start..<end
    }

    /// The default AES-128 IV: the media sequence number, big-endian in 16 bytes.
    static func ivBytes(_ sequence: Int) -> [UInt8] {
        [UInt8](repeating: 0, count: 8) + (0..<8).reversed().map { UInt8(truncatingIfNeeded: UInt64(sequence) >> ($0 * 8)) }
    }

    private static func hexBytes(_ value: String) -> [UInt8]? {
        var hex = value.lowercased()
        guard hex.hasPrefix("0x") else { return nil }
        hex.removeFirst(2)
        guard hex.count <= 32 else { return nil }  // more than 16 bytes: the pair loop would step past the end
        hex = String(repeating: "0", count: 32 - hex.count) + hex
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes.count == 16 ? bytes : nil
    }

    /// A tag's `NAME=value` list. Quoted values keep their commas and lose their quotes.
    static func attributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var name = "", value = "", inValue = false, quoted = false
        func flush() {
            if !name.isEmpty { result[name.trimmingCharacters(in: .whitespaces)] = value }
            name = ""; value = ""; inValue = false
        }
        for character in text {
            if quoted {
                if character == "\"" { quoted = false } else { value.append(character) }
            } else if character == "\"", inValue {
                quoted = true
            } else if character == "," {
                flush()
            } else if character == "=", !inValue {
                inValue = true
            } else if inValue {
                value.append(character)
            } else {
                name.append(character)
            }
        }
        flush()
        return result
    }

    /// A master playlist's highest-bandwidth variant, or nil for a media playlist.
    static func bestVariant(in text: String, base: URL) -> URL? {
        var best: (bandwidth: Int, url: URL)?
        var pending: Int?
        for line in text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let value = line.value(after: "#EXT-X-STREAM-INF:") {
                pending = Self.attributes(value)["BANDWIDTH"].flatMap { Int($0) } ?? 0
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
        // An attribute starts the title or follows a comma or space, so `title=` does not match in `subtitle=`.
        func attribute(_ name: String) -> String? {
            var search = title.startIndex..<title.endIndex
            while let found = title.range(of: "\(name)=\"", range: search) {
                if found.lowerBound == title.startIndex || [",", " "].contains(title[title.index(before: found.lowerBound)]),
                   let end = title[found.upperBound...].firstIndex(of: "\"") {
                    return String(title[found.upperBound..<end])
                }
                search = found.upperBound..<title.endIndex
            }
            return nil
        }
        if let song = attribute("title") {
            return ["title": song].merging(attribute("artist").map { ["artist": $0] } ?? [:]) { $1 }
        }
        return title.isEmpty ? nil : ["StreamTitle": title]
    }
}

private extension String {
    func value(after prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
