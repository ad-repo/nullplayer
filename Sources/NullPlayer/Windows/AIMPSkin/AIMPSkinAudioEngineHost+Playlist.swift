import AppKit

/// The playlist rows of the AIMP skin's audio host: rebuilt on a change, and the local files' sizes read off main.
extension AIMPSkinAudioEngineHost {
    /// A playlist entry as the host last built it: the engine's track, the entry's identity
    /// (`entries`), its own ID or the one it replaced, and the tracks it replaced where it stands. The engine's playing track stays the one it loaded when its row is replaced, so it
    /// is still found by one of those.
    struct PlaylistEntry: Equatable {
        let id: Track.ID
        let identity: UUID
        var replaced: Set<Track.ID> = []

        func holds(_ track: Track.ID) -> Bool { id == track || replaced.contains(track) }
    }

    /// The playlist, a track's tags, or Show Artist / Show Album changed: the rows are rebuilt at
    /// the next `refreshPlaylist`, once for a burst of changes.
    func playlistChanged() {
        playlistDirty = true
        // A size that could not be read (a volume away) is tried again on the next change.
        unreadableSizes = []
        playlistChanges += 1
    }

    /// Reload Tags (`AIMPSkinPlaylistMenuTarget.reloadSelectedTags`) is about to put each `new`
    /// track in `old`'s row: told before the engine changes, so the next rebuild keeps each row's
    /// entry however many rows were read again. A row read again twice before the rebuild leads
    /// back to the track the rebuild last saw there.
    func noteReplacements(_ replacements: [(old: Track.ID, new: Track.ID)]) {
        for each in replacements {
            pendingReplacements[each.new] = pendingReplacements.removeValue(forKey: each.old) ?? each.old
        }
    }

    /// The playlist's entries after a change, from `tracks`, the entries `before` it, and the
    /// replacements the host was told of (`replaced`, new to old). An entry that was there keeps
    /// its identity, wherever it moved. One replaced where it stands (`AudioEngine.replaceTrack`
    /// gives it a fresh ID: its tags read again, a stream's address refreshed, a placeholder
    /// resolved) keeps the identity of the entry it replaced, so the playing track is still the
    /// same one; a new entry is its own. A row is replaced when the host was told so, or, read
    /// from the rows alone, when the playlist keeps its length, every changed row holds a new
    /// entry where the one it held has left, and some row is as it was: a new playlist of the
    /// same length, or an edit that shifts rows, brings new entries. A one-row playlist whose
    /// stream address is refreshed reads as a new playlist.
    static func entries(_ tracks: [Track.ID], after before: [PlaylistEntry],
                        replaced told: [Track.ID: Track.ID] = [:]) -> [PlaylistEntry] {
        let kept = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = Set(tracks)
        // The entry at `row` before, when a new one has taken its place (it left the playlist).
        let left = { (row: Int) -> PlaylistEntry? in
            guard row < before.count, kept[tracks[row]] == nil, !ids.contains(before[row].id) else { return nil }
            return before[row]
        }
        let changed = tracks.indices.filter { $0 >= before.count || tracks[$0] != before[$0].id }
        let shapeKept = tracks.count == before.count && !changed.isEmpty && changed.count < tracks.count
            && changed.allSatisfy { left($0) != nil }
        return tracks.indices.map { row in
            let track = tracks[row]
            if let entry = kept[track] {
                return PlaylistEntry(id: track, identity: entry.identity, replaced: entry.replaced)
            }
            if let old = told[track], let replaced = kept[old], !ids.contains(old) {
                return PlaylistEntry(id: track, identity: replaced.identity,
                                     replaced: replaced.replaced.union([replaced.id]))
            }
            if let replaced = left(row), shapeKept {
                return PlaylistEntry(id: track, identity: replaced.identity,
                                     replaced: replaced.replaced.union([replaced.id]))
            }
            return PlaylistEntry(id: track, identity: track)
        }
    }

    /// The one row of the playing track, which its ID alone does not tell: a track queued again keeps its ID. As
    /// `identity(of:)` finds it, the engine's row, else wherever the track is.
    private var playingRow: Int? {
        guard let playing = engine.currentTrack?.id else { return nil }
        let row = engine.currentIndex, playlist = engine.playlist
        if playlist.indices.contains(row), playlist[row].id == playing { return row }
        return playlist.firstIndex { $0.id == playing }
    }

    /// Rebuilds the rows if the playlist changed since the last time, before a snapshot is taken.
    /// Each track's text is made once per key, so a change costs only the tracks it brings in;
    /// local files' sizes (for the totals) are read on the background queue and fill in after.
    func refreshPlaylist() {
        guard playlistDirty else { return }
        playlistDirty = false
        let fields = PlaylistRowFields.current
        var texts: [PlaylistKey: (title: String, seconds: Int)] = [:]
        var unsized: [URL] = []
        // AIMP 5.40 writes a station's song into the row that is playing.
        let song = engine.radioSong, playingRow = song == nil ? nil : self.playingRow
        let rows = engine.playlist.enumerated().map { row, entry -> AIMPSkinPlayerSnapshot.Playlist.Row in
            let track = song.flatMap { row == playingRow ? entry.playing($0) : nil } ?? entry
            let key = PlaylistKey(track, fields: fields)
            let text = texts[key] ?? playlistTextCache[key] ?? (fields.text(for: track),
                                                                track.duration.map(Self.seconds) ?? 0)
            texts[key] = text
            let bytes = fileSizes[track.url]
            if bytes == nil, track.url.isFileURL, !unreadableSizes.contains(track.url) { unsized.append(track.url) }
            // Grouped as AIMP groups a playlist by default: by the file's folder; a stream by its album.
            let group = track.url.isFileURL ? track.url.deletingLastPathComponent().lastPathComponent : entry.album ?? ""
            return .init(title: text.title, seconds: text.seconds, bytes: bytes ?? 0, group: group,
                         codec: track.url.pathExtension.uppercased(), sampleRate: track.sampleRate ?? 0, bitrate: track.bitrate ?? 0)
        }
        playlistTextCache = texts
        // A rebuild that changes nothing (a track change re-reads every row) is the same playlist;
        // its entries move (`order`) only when they are other entries, not ones replaced in place.
        let entries = Self.entries(engine.playlist.map(\.id), after: playlistEntries, replaced: pendingReplacements)
        pendingReplacements = [:]
        let moved = entries.map(\.identity) != playlistEntries.map(\.identity)
        if rows != playlistRows.rows || moved {
            playlistRows = .init(rows: rows, generation: playlistRows.generation + 1, order: playlistRows.order + (moved ? 1 : 0))
        }
        playlistEntries = entries
        guard !unsized.isEmpty else { return }
        let pending = unsized.filter { sizing.insert($0).inserted }
        guard !pending.isEmpty else { return }
        let change = playlistChanges
        Self.background.async { [weak self] in
            let sizes = pending.map { url in
                (url, ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // A playlist change since the reads began asked for failed ones again (a volume
                    // come back): they are read again now, not kept as unreadable.
                    let superseded = change != self.playlistChanges
                    for (url, size) in sizes {
                        // A failed read is not a zero-byte file: not kept, so a later change reads it again.
                        if let size { self.fileSizes[url] = size } else if !superseded { self.unreadableSizes.insert(url) }
                        self.sizing.remove(url)
                    }
                    guard sizes.contains(where: { $0.1 != nil }) || superseded else { return }
                    self.playlistDirty = true
                    self.onBackgroundUpdate()
                }
            }
        }
    }

    struct PlaylistKey: Hashable {
        var id: Track.ID
        var title: String
        var artist: String?
        var album: String?
        var duration: TimeInterval?
        var video: Bool
        var showArtist: Bool
        var showAlbum: Bool

        init(_ track: Track, fields: PlaylistRowFields) {
            id = track.id
            title = track.title
            artist = track.artist
            album = track.album
            duration = track.duration
            video = track.mediaType == .video
            showArtist = fields.showArtist
            showAlbum = fields.showAlbum
        }
    }
}
