import Foundation

/// Playlist files, split once by what they hold: the radio streams they list, or the local
/// tracks they name. Pure file reading, so it runs off the main actor.
enum PlaylistFileClassifier {

    struct Result {
        /// The stations of every file that lists a stream.
        var streams: [RadioStation] = []
        /// Files that list entries but no streams: local playlists for `MediaLibrary`.
        var localFiles: [URL] = []
        /// Files that could not be read at all.
        var unreadable: [URL] = []
    }

    /// Reads each file once. A file that cannot be read, or has no entries, is skipped and logged;
    /// an unreadable one is also listed in `unreadable`, for the caller to say so.
    nonisolated static func classify(_ urls: [URL]) -> Result {
        var result = Result()
        for url in urls {
            let content: String
            do {
                content = try Playlist.text(of: url)
            } catch {
                NSLog("Failed to read playlist file %@: %@", url.path, error.localizedDescription.redactingSensitiveURLQueryItems)
                result.unreadable.append(url)
                continue
            }
            let stations = RadioStation.stations(inPlaylist: content, sourceURL: url)
            if !stations.isEmpty {
                result.streams += stations
            } else if hasEntry(content) {
                result.localFiles.append(url)
            } else {
                NSLog("Skipping empty playlist file %@", url.path)
            }
        }
        return result
    }

    /// Whether the playlist text lists at least one entry. A PLS file needs a nonempty `FileN`
    /// line, since its `NumberOfEntries` and `Version` lines are metadata. Otherwise a line that is
    /// neither blank, a `#` comment nor a `[section]` header counts as an entry.
    static func hasEntry(_ content: String) -> Bool {
        let lines = content.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        if content.lowercased().contains("[playlist]") {
            return lines.contains { line in
                guard let equals = line.firstIndex(of: "=") else { return false }
                let key = line[..<equals].lowercased()
                let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                return key.hasPrefix("file") && Int(key.dropFirst(4)) != nil && !value.isEmpty
            }
        }
        return lines.contains { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("[") }
    }
}
