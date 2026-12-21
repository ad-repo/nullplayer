import Foundation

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
