import Foundation

/// The tag dialog after a rip or an AIMP recording: which of a file's own tags it edits, and the
/// one thing a rip needs beyond `FileTags`, keeping a sibling .cue's PERFORMER lines in step.
enum RipFileTags {
    /// The editable tags, as TagLib names them, in form order.
    static let keys: [(key: String, label: String)] = [
        ("TITLE", "Title"), ("ARTIST", "Artist"), ("ALBUM", "Album"), ("ALBUMARTIST", "Album Artist"),
        ("GENRE", "Genre"), ("DATE", "Year"), ("TRACKNUMBER", "Track #"), ("COMMENT", "Comment"),
    ]

    /// Writes `tags` into the file (an empty value clears that tag), under the file's lock (`FileTags.withFileLock`)
    /// so it cannot interleave with a library batch save of the same file. With a sibling .cue, its
    /// PERFORMER lines follow the artist, since the splitter prefers them to the file's own; a
    /// cleared artist removes them.
    static func write(_ tags: [String: String], to file: URL) throws {
        try FileTags.withFileLock(file) { try FileTags.write(tags, to: file) }

        let cue = file.deletingPathExtension().appendingPathExtension("cue")
        if let artist = tags["ARTIST"], let text = try? String(contentsOf: cue, encoding: .utf8) {
            let quoted = artist.replacingOccurrences(of: "\"", with: "'")
            let lines = text.components(separatedBy: "\n").compactMap { line -> String? in
                let indent = line.prefix { $0 == " " || $0 == "\t" }
                guard line.dropFirst(indent.count).hasPrefix("PERFORMER ") else { return line }
                return artist.isEmpty ? nil : "\(indent)PERFORMER \"\(quoted)\""
            }
            try lines.joined(separator: "\n").write(to: cue, atomically: true, encoding: .utf8)
        }
    }
}
