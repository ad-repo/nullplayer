import Foundation
import taglib_c

/// A media file's own tags, read and written with TagLib. Every route that edits a file's tags
/// comes here: the library's Edit Tags, Edit Album Tags and movie/episode panels with Write Tags
/// to File ticked (the AIMP tag editor opens the same panels), and the tag dialog after a Stream
/// Ripper rip or an AIMP recording. Keys are TagLib's property names (TITLE, ALBUMARTIST, DATE,
/// TRACKNUMBER, …), which it maps to each format's own frames: ID3v2, MP4 atoms, Vorbis comments.
enum FileTags {
    /// The tag editors' Write Tags to File checkbox, shared by every library panel.
    static var writeToFile: Bool {
        get { UserDefaults.standard.bool(forKey: "tagEditor.writeToFile") }
        set { UserDefaults.standard.set(newValue, forKey: "tagEditor.writeToFile") }
    }

    /// The file's tags, the first value of each; nil when TagLib cannot open the file.
    static func read(_ file: URL) -> [String: String]? {
        guard let handle = open(file) else { return nil }
        defer { taglib_file_free(handle) }
        var tags: [String: String] = [:]
        // TagLib returns NULL for a file with no tag properties at all: that is an empty tag set, not a failure.
        guard let keys = taglib_property_keys(handle) else { return tags }
        defer { taglib_property_free(keys) }
        var i = 0
        while let key = keys[i] {
            let name = String(cString: key)
            tags[name] = firstValue(handle, name)
            i += 1
        }
        return tags
    }

    // ponytail: on APFS `copyItem` clones (a 2 GB file in 0.000 s, no space used); on a volume that
    // cannot clone (an SMB share, an HFS+ or exFAT drive) a movie's tag save copies the whole file,
    // the price of never leaving it half-written. Copy-free would need TagLib to write a journal.
    /// Sets each tag in `tags`, an empty value removing it; every other tag, the cover included,
    /// stays as it was. By default the write goes to a copy beside the file, which then replaces
    /// it, so a failure never leaves a half-written file. `inPlace` skips that copy, for a file
    /// the caller just wrote and will discard on failure (a cue split's track). A symbolic link is
    /// followed first: the copy and the swap then act on the file itself, and the link stays a link.
    /// `beforeCheck` runs once the copy is saved, before the changed-on-disk check (a test's seam).
    static func write(_ tags: [String: String], to target: URL, inPlace: Bool = false,
                      beforeCheck: () -> Void = {}) throws {
        guard !tags.isEmpty else { return }
        let file = target.resolvingSymlinksInPath()
        // The swap below needs only a writable folder, so it would replace a locked file.
        guard FileManager.default.fileExists(atPath: file.path) else { throw failure("The file is missing.") }
        guard FileManager.default.isWritableFile(atPath: file.path) else { throw failure("The file is read-only.") }
        let before = version(of: file)
        let temp = file.deletingLastPathComponent()
            .appendingPathComponent(".nullplayer-tags-\(UUID().uuidString).\(file.pathExtension)")
        if !inPlace { try FileManager.default.copyItem(at: file, to: temp) }
        defer { if !inPlace { try? FileManager.default.removeItem(at: temp) } }
        let target = inPlace ? file : temp
        guard let handle = open(target) else { throw failure("NullPlayer can't write tags to this kind of file.") }
        for (key, var value) in tags {
            // The editors edit a track or disc number alone: keep the file's total ("4/10" -> "7/10").
            if ["TRACKNUMBER", "DISCNUMBER"].contains(key), !value.isEmpty, !value.contains("/"),
               let total = firstValue(handle, key)?.split(separator: "/").dropFirst().first {
                value += "/\(total)"
            }
            if value.isEmpty { taglib_property_set(handle, key, nil) } else { taglib_property_set(handle, key, value) }
        }
        let saved = taglib_file_save(handle) != 0
        taglib_file_free(handle)
        guard saved else { throw failure("TagLib could not save the tags.") }
        beforeCheck()
        // A newer version written while the copy was edited would be replaced by this copy: refuse.
        if !inPlace {
            guard version(of: file) == before else { throw failure("The file changed on disk, so its tags were not written.") }
            _ = try FileManager.default.replaceItemAt(file, withItemAt: temp)
        }
    }

    /// The separator a file writes between a value and its suffix: "2026-03-04" holds the year,
    /// "3/9" the track number.
    private static let separators = ["DATE": "-", "TRACKNUMBER": "/", "DISCNUMBER": "/"]

    /// What to write so a file matches an edit: every filled-in field the file does not already
    /// hold, and every field the edit cleared. An empty field the edit did not clear is left in the
    /// file: the library does not read every tag a file can hold (an MP3's comment, say).
    static func changes(saved: [String: String], edited: [String: String], file: [String: String]) -> [String: String] {
        edited.filter { key, value in
            guard let current = file[key] else { return !value.isEmpty }
            if value.isEmpty { return !saved[key, default: ""].isEmpty }
            // A file's "2026-03-04" already holds the year 2026, and its "3/9" the track number 3.
            let holds = separators[key].map { current.hasPrefix(value + $0) } ?? false
            return current != value && !holds
        }
    }

    /// Brings the file in line with an edit (see `changes`). The caller holds the file's lock (`withFileLock`),
    /// so the read, the changes and the write see no other save of the file in between.
    static func update(_ file: URL, saved: [String: String], edited: [String: String]) throws {
        // A file that cannot be read is a failure, not an empty tag set: a readable untagged file reads as [:],
        // and its edits still go in.
        guard let current = read(file) else {
            let exists = FileManager.default.fileExists(atPath: file.path)
            throw failure(exists ? "NullPlayer can't read this file." : "The file is missing.")
        }
        try write(changes(saved: saved, edited: edited, file: current), to: file)
    }

    /// The one entry point that takes a file's lock: a library tag save (`WriteTagsToFile.run`) and
    /// `RipFileTags.write` both run their read-write under it, so two saves of one file cannot interleave and
    /// lose an edit. Not reentrant (NSLock), so `write(_:to:)` and `update` never take it.
    static func withFileLock<T>(_ file: URL, _ body: () throws -> T) rethrows -> T {
        let gate = lock(for: file.resolvingSymlinksInPath())
        gate.lock()
        defer { gate.unlock() }
        return try body()
    }

    // ponytail: one lock per edited file, never removed; a few hundred NSLocks for a long session.
    private static let locksGuard = NSLock()
    private static var locks: [String: NSLock] = [:]

    private static func lock(for file: URL) -> NSLock {
        locksGuard.lock()
        defer { locksGuard.unlock() }
        if let existing = locks[file.path] { return existing }
        let created = NSLock()
        locks[file.path] = created
        return created
    }

    /// A file's size and modification time, to tell whether it changed since.
    private static func version(of file: URL) -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? -1
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? -1
        return "\(size)@\(modified)"
    }

    private static func firstValue(_ handle: UnsafeMutablePointer<TagLib_File>, _ key: String) -> String? {
        guard let values = taglib_property_get(handle, key) else { return nil }
        defer { taglib_property_free(values) }
        return values[0].map { String(cString: $0) }
    }

    private static func open(_ file: URL) -> UnsafeMutablePointer<TagLib_File>? {
        guard let handle = taglib_file_new(file.path) else { return nil }
        guard taglib_file_is_valid(handle) != 0 else { taglib_file_free(handle); return nil }
        return handle
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "FileTags", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// A library row a tag panel edits: its fields as file tags, and the row with only the tag fields an edit
/// changed taken from it, so a save rebased onto the library's row as it is now (`WriteTagsToFile.Edit`)
/// never undoes a change made to that row since the panel opened.
protocol TagEditable {
    var url: URL { get }
    var fileTags: [String: String] { get }
    func withTagFields(of edited: Self, changedFrom original: Self) -> Self
}

extension TagEditable {
    /// Takes `field` from `edited` when the edit changed it from `original`.
    fileprivate mutating func take<Value: Equatable>(_ field: WritableKeyPath<Self, Value>, from edited: Self,
                                                     changedFrom original: Self) {
        if original[keyPath: field] != edited[keyPath: field] { self[keyPath: field] = edited[keyPath: field] }
    }
}

extension LibraryTrack: TagEditable {
    /// The library's fields as file tags; a field with no value is "".
    var fileTags: [String: String] {
        func text(_ value: String?) -> String { value ?? "" }
        func number(_ value: Int?) -> String { value.map(String.init) ?? "" }
        return ["TITLE": title, "ARTIST": text(artist), "ALBUM": text(album), "ALBUMARTIST": text(albumArtist),
                "GENRE": text(genre), "DATE": number(year), "TRACKNUMBER": number(trackNumber),
                "DISCNUMBER": number(discNumber), "COMPOSER": text(composer), "COMMENT": text(comment),
                "GROUPING": text(grouping), "BPM": number(bpm), "INITIALKEY": text(musicalKey),
                "ISRC": text(isrc), "COPYRIGHT": text(copyright),
                "MUSICBRAINZ_TRACKID": text(musicBrainzRecordingID), "MUSICBRAINZ_ALBUMID": text(musicBrainzReleaseID),
                "LABEL": text(discogsLabel), "CATALOGNUMBER": text(discogsCatalogNumber)]
    }
}

extension LibraryTrack {
    /// This track with the tag fields `edited` changed from `original` (`EditTagsPanel.Field`, the
    /// artwork URL included) taken from `edited`. A field the edit left alone keeps this track's
    /// value, as does everything else (rating, play count, the file's size): a tag save never undoes
    /// a change made to the row while its file was being written, nor another panel's save of another field.
    func withTagFields(of edited: LibraryTrack, changedFrom original: LibraryTrack) -> LibraryTrack {
        var track = self
        func take<Value: Equatable>(_ field: WritableKeyPath<LibraryTrack, Value>) {
            track.take(field, from: edited, changedFrom: original)
        }
        take(\.title); take(\.artist); take(\.album); take(\.albumArtist); take(\.genre); take(\.year)
        take(\.trackNumber); take(\.discNumber); take(\.composer); take(\.comment); take(\.grouping)
        take(\.bpm); take(\.musicalKey); take(\.isrc); take(\.copyright); take(\.musicBrainzRecordingID)
        take(\.musicBrainzReleaseID); take(\.discogsReleaseID); take(\.discogsMasterID); take(\.discogsLabel)
        take(\.discogsCatalogNumber); take(\.artworkURL)
        return track
    }
}

extension LocalVideo: TagEditable {
    var fileTags: [String: String] { ["TITLE": title, "DATE": year.map(String.init) ?? ""] }

    /// This movie with the fields `EditVideoTagsPanel` edits taken from `edited` where it changed them.
    func withTagFields(of edited: LocalVideo, changedFrom original: LocalVideo) -> LocalVideo {
        var movie = self
        movie.take(\.title, from: edited, changedFrom: original)
        movie.take(\.year, from: edited, changedFrom: original)
        return movie
    }
}

extension LocalEpisode: TagEditable {
    var fileTags: [String: String] {
        ["TITLE": title, "TVSHOW": showTitle, "TVSEASON": String(seasonNumber),
         "TVEPISODE": episodeNumber.map(String.init) ?? ""]
    }

    /// This episode with the fields `EditVideoTagsPanel` edits taken from `edited` where it changed them.
    func withTagFields(of edited: LocalEpisode, changedFrom original: LocalEpisode) -> LocalEpisode {
        var episode = self
        episode.take(\.title, from: edited, changedFrom: original)
        episode.take(\.showTitle, from: edited, changedFrom: original)
        episode.take(\.seasonNumber, from: edited, changedFrom: original)
        episode.take(\.episodeNumber, from: edited, changedFrom: original)
        return episode
    }
}
