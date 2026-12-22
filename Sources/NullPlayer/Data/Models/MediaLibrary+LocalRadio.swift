import Foundation

/// Local radio: the queues the Library, Genre, Decade, Artist and Track radios play, built from
/// the library's own tracks.
extension MediaLibrary {
    func createLocalLibraryRadio(limit: Int = RadioPlaybackOptions.playlistLength) -> [Track] {
        let pool = tracksSnapshot.shuffled()
        let tracks = pool.map { $0.toTrack() }
        let historyFiltered = LocalRadioHistory.shared.filterOutHistoryTracks(tracks)
        return filterLocalForArtistVariety(historyFiltered, limit: limit)
    }

    func createLocalGenreRadio(genre: String, limit: Int = RadioPlaybackOptions.playlistLength) -> [Track] {
        var filter = LibraryFilter()
        filter.genres = Set([genre])
        let pool = filteredTracks(filter: filter, sortBy: .title, ascending: true).shuffled()
        let tracks = pool.map { $0.toTrack() }
        let historyFiltered = LocalRadioHistory.shared.filterOutHistoryTracks(tracks)
        return filterLocalForArtistVariety(historyFiltered, limit: limit)
    }

    func createLocalGenreRadioSimilar(seedTrack: Track?, genre: String, limit: Int = RadioPlaybackOptions.playlistLength) -> [Track] {
        return createLocalGenreRadio(genre: genre, limit: limit)
    }

    func createLocalDecadeRadio(start: Int, end: Int, limit: Int = RadioPlaybackOptions.playlistLength) -> [Track] {
        var filter = LibraryFilter()
        filter.yearRange = start...end
        let pool = filteredTracks(filter: filter, sortBy: .title, ascending: true).shuffled()
        let tracks = pool.map { $0.toTrack() }
        let historyFiltered = LocalRadioHistory.shared.filterOutHistoryTracks(tracks)
        return filterLocalForArtistVariety(historyFiltered, limit: limit)
    }

    func createLocalDecadeRadioSimilar(start: Int, end: Int, seedTrack: Track?, limit: Int = RadioPlaybackOptions.playlistLength) -> [Track] {
        return createLocalDecadeRadio(start: start, end: end, limit: limit)
    }

    func createLocalArtistRadio(artist: String, limit: Int = RadioPlaybackOptions.playlistLength) -> [Track] {
        let pool = tracksSnapshot
            .filter { track in
                // Match via track.artists (populated) or fall back to raw field for pre-backfill tracks
                let albumArtistNames = track.artists.filter { $0.role == .albumArtist }.map { $0.name }
                if albumArtistNames.isEmpty {
                    return (track.albumArtist ?? track.artist ?? "").localizedCaseInsensitiveCompare(artist) == .orderedSame
                }
                return albumArtistNames.contains { $0.localizedCaseInsensitiveCompare(artist) == .orderedSame }
            }
            .shuffled()
        let tracks = pool.map { $0.toTrack() }
        let filtered = LocalRadioHistory.shared.filterOutHistoryTracks(tracks)
        return Array(filtered.prefix(limit))
    }

    /// Tracks like `seed`, with the seed first and the closest matches after it.
    ///
    /// Ranks the rest of the library with `LocalTrackSimilarity`, then applies the radio history
    /// filter and the per-artist variety cap as the other local radios do. A seed whose tags
    /// match nothing yields just the seed.
    func createLocalTrackRadio(from seed: LibraryTrack, limit: Int = RadioPlaybackOptions.playlistLength) -> [Track] {
        let ranked = LocalTrackSimilarity(seed: seed).ranked(tracksSnapshot).map { $0.toTrack() }
        let historyFiltered = LocalRadioHistory.shared.filterOutHistoryTracks(ranked)
        return filterLocalForArtistVariety([seed.toTrack()] + historyFiltered, limit: limit)
    }

    private func filterLocalForArtistVariety(_ tracks: [Track], limit: Int, maxPerArtist: Int = RadioPlaybackOptions.maxTracksPerArtist) -> [Track] {
        if maxPerArtist <= RadioPlaybackOptions.unlimitedMaxTracksPerArtist {
            return Array(tracks.prefix(limit))
        }
        var result: [Track] = []
        var artistCounts: [String: Int] = [:]
        for track in tracks {
            let artist = track.artist ?? ""
            let count = artistCounts[artist] ?? 0
            if count < maxPerArtist {
                result.append(track)
                artistCounts[artist] = count + 1
            }
            if result.count >= limit { break }
        }
        return result
    }
}
