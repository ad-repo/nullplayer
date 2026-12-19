import AppKit

/// The playlist rows of the AIMP skin's audio host: rebuilt on a change, and the local files' sizes read off main.
extension AIMPSkinAudioEngineHost {
    /// The playlist, a track's tags, or Show Artist / Show Album changed: the rows are rebuilt at
    /// the next `refreshPlaylist`, once for a burst of changes.
    func playlistChanged() {
        playlistDirty = true
        // A size that could not be read (a volume away) is tried again on the next change.
        unreadableSizes = []
        playlistChanges += 1
    }

    /// Each entry's identity after a change, from the entries `before` it and their `identities`: an
    /// entry that was there keeps its own, wherever it moved; one replaced where it stands (a
    /// stream's address refreshed, its tags read again, a placeholder resolved:
    /// `AudioEngine.replaceTrack` gives it a fresh ID) keeps the one it replaced, so the playing
    /// track is still the same one; a new entry is its own. Rows count as replaced only when the
    /// playlist keeps its length, every changed row holds an entry new to it, and some row is as it
    /// was: a new playlist of the same length, or an edit that shifts rows, brings new entries.
    /// Reload Tags on every row, or a one-row playlist, reads as a new playlist.
    static func entryIdentities(_ ids: [Track.ID], after before: [Track.ID], _ identities: [UUID]) -> [UUID] {
        let kept = Dictionary(zip(before, identities), uniquingKeysWith: { first, _ in first })
        let changed = ids.indices.filter { $0 >= before.count || ids[$0] != before[$0] }
        let replaced = ids.count == before.count && !changed.isEmpty && changed.count < ids.count
            && changed.allSatisfy { kept[ids[$0]] == nil }
        return ids.indices.map { kept[ids[$0]] ?? (replaced ? identities[$0] : ids[$0]) }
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
        let rows = engine.playlist.map { track -> AIMPSkinPlayerSnapshot.Playlist.Row in
            let key = PlaylistKey(track, fields: fields)
            let text = texts[key] ?? playlistTextCache[key] ?? (fields.text(for: track),
                                                                track.duration.map(Self.seconds) ?? 0)
            texts[key] = text
            let bytes = fileSizes[track.url]
            if bytes == nil, track.url.isFileURL, !unreadableSizes.contains(track.url) { unsized.append(track.url) }
            // Grouped as AIMP groups a playlist by default: by the file's folder; a stream by its album.
            let group = track.url.isFileURL ? track.url.deletingLastPathComponent().lastPathComponent : track.album ?? ""
            return .init(title: text.title, seconds: text.seconds, bytes: bytes ?? 0, group: group,
                         codec: track.url.pathExtension.uppercased(), sampleRate: track.sampleRate ?? 0, bitrate: track.bitrate ?? 0)
        }
        playlistTextCache = texts
        // A rebuild that changes nothing (a track change re-reads every row) is the same playlist;
        // its entries move (`order`) only when they are other entries, not ones replaced in place.
        let ids = engine.playlist.map(\.id)
        let old = playlistIDs.map { playlistIdentities[$0] ?? $0 }
        let identities = Self.entryIdentities(ids, after: playlistIDs, old)
        if rows != playlistRows.rows || identities != old {
            playlistRows = .init(rows: rows, generation: playlistRows.generation + 1,
                                 order: playlistRows.order + (identities != old ? 1 : 0))
        }
        playlistIDs = ids
        playlistIdentities = Dictionary(zip(ids, identities), uniquingKeysWith: { first, _ in first })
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
