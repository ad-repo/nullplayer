import Foundation

/// Playlist files, split once by what they hold: the radio streams they list, or the local
/// tracks they name. Pure file reading, so it runs off the main actor.
enum PlaylistFileClassifier {

    struct Result {
        /// The stations of every file that lists a stream.
        var streams: [RadioStation] = []
        /// Files that list entries but no streams: local playlists for `MediaLibrary`.
        var localFiles: [URL] = []
    }

    /// Reads each file once. A file that cannot be read, or has no entries, is skipped and logged.
    nonisolated static func classify(_ urls: [URL]) -> Result {
        var result = Result()
        for url in urls {
            let content: String
            do {
                content = try String(contentsOf: url, encoding: .utf8)
            } catch {
                NSLog("Failed to read playlist file %@: %@", url.path, error.localizedDescription.redactingSensitiveURLQueryItems)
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

    /// Whether the playlist text has a line that is neither blank, a `#` comment nor a `[section]` header.
    static func hasEntry(_ content: String) -> Bool {
        content.components(separatedBy: .newlines).contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && !trimmed.hasPrefix("#") && !trimmed.hasPrefix("[")
        }
    }
}
