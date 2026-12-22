import Foundation

/// Represents a playlist of tracks
struct Playlist: Identifiable, Codable {
    let id: UUID
    var name: String
    var trackURLs: [URL]
    var createdAt: Date
    var modifiedAt: Date
    
    init(name: String, trackURLs: [URL] = []) {
        self.id = UUID()
        self.name = name
        self.trackURLs = trackURLs
        self.createdAt = Date()
        self.modifiedAt = Date()
    }
    
    mutating func addTrack(url: URL) {
        trackURLs.append(url)
        modifiedAt = Date()
    }
    
    mutating func removeTrack(at index: Int) {
        guard index >= 0 && index < trackURLs.count else { return }
        trackURLs.remove(at: index)
        modifiedAt = Date()
    }
    
    mutating func moveTrack(from source: Int, to destination: Int) {
        guard source >= 0 && source < trackURLs.count,
              destination >= 0 && destination < trackURLs.count else { return }
        let url = trackURLs.remove(at: source)
        trackURLs.insert(url, at: destination)
        modifiedAt = Date()
    }
}

// MARK: - Entry Resolution

extension Playlist {
    /// One playlist entry — a stream URL, an absolute path, or a path relative to the playlist's
    /// own directory — resolved to the URL it names.
    ///
    /// **`URL(string:)` is not a path parser.** On current Foundation it happily accepts
    /// `01 - Those Hills.flac` and returns a *schemeless, non-file* URL: `isFileURL` is false and
    /// nothing downstream can open it. Every call site that tested that initialiser for nil to
    /// decide "absolute or relative" therefore took the absolute branch for **every** entry, and
    /// the relative branch was dead code. That is how a playlist of bare filenames — the ordinary
    /// spelling of an `.m3u` written next to its music — became a playlist of unplayable entries,
    /// and it is why absolute entries were broken too: `/Users/…/a b.flac` came back schemeless
    /// as well, so it matched neither `isFileURL` nor an `http` scheme at playback time.
    ///
    /// Only a scheme longer than one character counts, so a Windows drive letter (`C:\Music\…`)
    /// is not mistaken for a `c:` URL scheme.
    ///
    /// A path's backslashes are read as separators: Windows players (Winamp, foobar2000, MusicBee)
    /// write relative entries as `sub\track.m4a`. A file literally named with a `\` on macOS still
    /// resolves: the literal path wins when it exists.
    static func resolveEntry(_ entry: String, relativeTo directory: URL) -> URL? {
        let trimmed = entry.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }

        if let parsed = URL(string: trimmed), let scheme = parsed.scheme, scheme.count > 1 {
            return scheme == "file" ? URL(fileURLWithPath: parsed.path) : parsed
        }

        // `\` is a legal filename character on macOS: keep the literal path when that file exists, and
        // read Windows separators as `/` otherwise.
        func url(_ path: String) -> URL {
            path.hasPrefix("/") ? URL(fileURLWithPath: path) : directory.appendingPathComponent(path).standardizedFileURL
        }
        let literal = url(trimmed)
        if trimmed.contains("\\"), FileManager.default.fileExists(atPath: literal.path) {
            return literal
        }
        return url(trimmed.replacingOccurrences(of: "\\", with: "/"))
    }

    /// A playlist file's text. Windows players save `.m3u` and `.pls` as Windows-1252, so a file
    /// that is not UTF-8 is read as that. The five bytes Windows-1252 leaves undefined fall back to
    /// a lossy UTF-8 read, so this throws only when the file cannot be read.
    static func text(of url: URL) throws -> String {
        text(decoding: try Data(contentsOf: url))
    }

    static func text(decoding data: Data) -> String {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
    }

    /// The local entries that resolved to a file that is not there.
    ///
    /// Resolution is a guess — a relative entry is resolved against the playlist file's own
    /// directory, which is right only while the playlist sits beside its music — and nothing used
    /// to check the guess. A playlist that had moved away from its tracks produced a full set of
    /// entries that all looked fine and none of which could play.
    var missingFileEntries: [URL] {
        trackURLs.filter { $0.isFileURL && !FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Parse an `.m3u`, `.m3u8` or `.pls` file, or return nil for anything else.
    static func load(from url: URL) -> Playlist? {
        switch url.pathExtension.lowercased() {
        case "m3u", "m3u8": return try? Playlist.fromM3U(url: url)
        case "pls":         return try? Playlist.fromPLS(url: url)
        default:            return nil
        }
    }
}

// MARK: - M3U Support

extension Playlist {
    /// Create playlist from M3U file
    static func fromM3U(url: URL) throws -> Playlist {
        let content = try text(of: url)
        let lines = content.components(separatedBy: .newlines)
        
        let baseURL = url.deletingLastPathComponent()
        let trackURLs = lines.compactMap { resolveEntry($0, relativeTo: baseURL) }

        let name = url.deletingPathExtension().lastPathComponent
        return Playlist(name: name, trackURLs: trackURLs)
    }
    
    /// An extended M3U of `tracks`. A stream or server track keeps its full URL, which
    /// `fromM3U` reads back; its path alone would not play.
    static func m3u(for tracks: [Track]) -> String {
        let entries = tracks.flatMap { track in
            ["#EXTINF:\(Int(track.duration ?? 0)),\(track.displayTitle)",
             track.url.isFileURL ? track.url.path : track.url.absoluteString]
        }
        return (["#EXTM3U"] + entries + [""]).joined(separator: "\n")
    }
}

// MARK: - PLS Support

extension Playlist {
    /// Create playlist from PLS file
    static func fromPLS(url: URL) throws -> Playlist {
        let content = try text(of: url)
        let lines = content.components(separatedBy: .newlines)
        
        var trackURLs: [URL] = []
        let baseURL = url.deletingLastPathComponent()
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            // Look for File entries
            if trimmed.lowercased().hasPrefix("file") {
                if let equalsIndex = trimmed.firstIndex(of: "=") {
                    let path = String(trimmed[trimmed.index(after: equalsIndex)...])
                    if let trackURL = resolveEntry(path, relativeTo: baseURL) {
                        trackURLs.append(trackURL)
                    }
                }
            }
        }
        
        let name = url.deletingPathExtension().lastPathComponent
        return Playlist(name: name, trackURLs: trackURLs)
    }
}
