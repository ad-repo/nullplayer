import Foundation
import SQLite

/// What the Model Analysis Index answers: the collection at a glance, and the albums in it that
/// were never played. Albums are the unit — one row per album however many enabled libraries
/// hold it — and "played" means any play in NullPlayer's history or any server play count.
extension AnalysisIndexStore {

    struct AlbumFilter: Sendable {
        var genre: String?
        var decade: Int?
        var artist: String?
    }

    struct AlbumRow: Sendable {
        let artist: String
        let album: String
        let year: Int?
        let genre: String?
        let tracks: Int
        let sources: [String]
    }

    struct Tally: Sendable {
        let name: String
        let albums: Int
        let unplayed: Int
    }

    struct Summary: Sendable {
        let libraries: Int
        let artists: Int
        let albums: Int
        let unplayed: Int
        let tracks: Int
        let movies: Int
        let shows: Int
        let genres: [Tally]
        let decades: [Tally]
    }

    /// The collection at a glance; nil when nothing is indexed yet.
    func summary() throws -> Summary? {
        guard let s = try withAlbums({ db -> Summary in
            let totals = try db.prepare("SELECT count(*), coalesce(sum(1 - played), 0), count(DISTINCT aak), coalesce(sum(tracks), 0) FROM temp.albums")
                .failableNext() ?? []
            let albums = totals[0] as? Int64 ?? 0
            func tallies(_ sql: String) throws -> [Tally] {
                try db.prepare(sql).map {
                    Tally(name: "\($0[0].map { "\($0)" } ?? "")", albums: Int($0[1] as? Int64 ?? 0), unplayed: Int($0[2] as? Int64 ?? 0))
                }
            }
            var video: [String: Int] = [:]
            for row in try db.prepare("""
                SELECT i.kind, count(DISTINCT i.title_key || '|' || coalesce(i.year, '')) FROM items i
                JOIN libraries l ON l.ref = i.library_ref AND l.enabled = 1
                WHERE i.kind IN ('movie', 'show') GROUP BY i.kind
                """) {
                video[row[0] as? String ?? ""] = Int(row[1] as? Int64 ?? 0)
            }
            let libraries = try db.scalar("SELECT count(*) FROM libraries WHERE enabled = 1 AND item_count > 0") as? Int64 ?? 0
            return Summary(
                libraries: Int(libraries), artists: Int(totals[2] as? Int64 ?? 0), albums: Int(albums),
                unplayed: Int(totals[1] as? Int64 ?? 0), tracks: Int(totals[3] as? Int64 ?? 0),
                movies: video["movie"] ?? 0, shows: video["show"] ?? 0,
                genres: try tallies("""
                    SELECT genre, count(*), sum(1 - played) FROM temp.albums WHERE npkey(genre) <> ''
                    GROUP BY npkey(genre) ORDER BY 2 DESC LIMIT 12
                    """),
                decades: try tallies("""
                    SELECT (year / 10 * 10) || 's', count(*), sum(1 - played) FROM temp.albums
                    WHERE year BETWEEN 1000 AND CAST(strftime('%Y', 'now') AS INTEGER) + 1
                    GROUP BY year / 10 ORDER BY year / 10
                    """))
        }) else { return nil }
        // Nothing indexed: no albums and no movies or shows (each kind has a row per title when present).
        return s.albums > 0 || s.movies + s.shows > 0 ? s : nil
    }

    /// Albums never played, newest additions first, up to `limit`.
    func unplayedAlbums(_ filter: AlbumFilter, limit: Int = 500) throws -> [AlbumRow] {
        var conditions = ["played = 0"]
        var params: [Binding?] = []
        if let genre = filter.genre { conditions.append("genre LIKE ?"); params.append("%\(genre)%") }
        if let decade = filter.decade { conditions.append("year BETWEEN ? AND ?"); params += [decade, decade + 9] }
        if let artist = filter.artist {
            // The album artist, or any of its tracks' artists, as `ownedArtists` matches.
            conditions.append("(albums.aak = ? OR EXISTS (SELECT 1 FROM temp.album_artists x WHERE x.aak = albums.aak AND x.ak = albums.ak AND x.ark = ?))")
            params += [Self.key(artist), Self.key(artist)]
        }
        params.append(limit)
        return try withAlbums { db in
            try db.prepare("""
                SELECT artist, album, year, genre, tracks, sources FROM temp.albums
                WHERE \(conditions.joined(separator: " AND ")) ORDER BY added DESC LIMIT ?
                """, params).map { row in
                AlbumRow(artist: row[0] as? String ?? "", album: row[1] as? String ?? "",
                         year: (row[2] as? Int64).map(Int.init), genre: row[3] as? String,
                         tracks: Int(row[4] as? Int64 ?? 0),
                         sources: (row[5] as? String ?? "").split(separator: ",").map(String.init))
            }
        } ?? []
    }

    struct OwnedArtist: Sendable {
        let artist: String
        let albums: Int
        let unplayed: Int
    }

    /// For each name, the owned artist it matches, or nil. A name matches an album artist or a
    /// track artist by key, or one whose key starts with it ("tony williams" finds "The Tony
    /// Williams Lifetime"), the one with most albums winning.
    func ownedArtists(_ names: [String]) throws -> [(asked: String, owned: OwnedArtist?)] {
        try withAlbums { db in
            // An album matches by its album artist, or by any of its tracks' artists.
            let lookup = try db.prepare("""
                SELECT a.artist, count(*), sum(1 - a.played) FROM temp.albums a
                WHERE a.aak = ?1 OR a.aak LIKE ?1 || ' %' OR EXISTS (
                    SELECT 1 FROM temp.album_artists x WHERE x.aak = a.aak AND x.ak = a.ak
                    AND (x.ark = ?1 OR x.ark LIKE ?1 || ' %'))
                GROUP BY a.aak ORDER BY (a.aak = ?1) DESC, count(*) DESC LIMIT 1
                """)
            return try names.map { name in
                let key = Self.key(name)
                guard !key.isEmpty, let row = try lookup.bind(key).failableNext() else { return (name, nil) }
                return (name, OwnedArtist(artist: row[0] as? String ?? name,
                                          albums: Int(row[1] as? Int64 ?? 0), unplayed: Int(row[2] as? Int64 ?? 0)))
            }
        } ?? names.map { ($0, nil) }
    }

    /// Runs `body` over `temp.albums`: one row per album in the enabled libraries, with `played`.
    /// The table is rebuilt (~4 s for 900k indexed tracks) only when a sync, a library switch or a
    /// new play has changed what it is made from; the lock keeps two calls from rebuilding at once.
    private func withAlbums<T>(_ body: (Connection) throws -> T) throws -> T? {
        guard let db else { return nil }
        queryLock.lock()
        defer { queryLock.unlock() }
        attachHistoryIfNeeded()
        // The enabled set by its refs, not a rowid sum: {4,5} and {3,6} must not share a signature.
        let libraries = try db.prepare("""
            SELECT count(*), max(last_synced_at),
                (SELECT group_concat(ref, char(10)) FROM (SELECT ref FROM libraries WHERE enabled = 1 ORDER BY ref))
            FROM libraries
            """).failableNext() ?? []
        let lastPlay = hasHistory ? try db.scalar("SELECT max(id) FROM hist.play_events") : nil
        let signature = "\(libraries.map { "\($0 ?? "")" })|\(lastPlay ?? "")"
        if signature == albumsSignature { return try body(db) }
        let history = hasHistory ? """
            SELECT npkey(event_artist) AS artist_key, npkey(event_album) AS album_key FROM hist.play_events
            WHERE coalesce(content_type, 'music') = 'music' AND coalesce(event_album, '') <> '' GROUP BY 1, 2
            """ : "SELECT '' AS artist_key, '' AS album_key WHERE 0"
        try db.execute("""
            DROP TABLE IF EXISTS temp.heard;
            CREATE TEMP TABLE heard AS \(history);
            CREATE INDEX temp.idx_heard ON heard(album_key, artist_key);
            DROP TABLE IF EXISTS temp.album_artists;
            CREATE TEMP TABLE album_artists AS
            SELECT DISTINCT i.album_artist_key AS aak, i.album_key AS ak, i.artist_key AS ark
            FROM items i JOIN libraries l ON l.ref = i.library_ref AND l.enabled = 1
            WHERE i.kind = 'track' AND i.album_key <> '' AND i.artist_key <> '';
            CREATE INDEX temp.idx_album_artists ON album_artists(aak, ak, ark);
            DROP TABLE IF EXISTS temp.albums;
            CREATE TEMP TABLE albums AS
            WITH g AS (
                SELECT i.album_artist_key AS aak, i.album_key AS ak,
                       coalesce(min(i.album_artist), min(i.artist)) AS artist, min(i.album) AS album,
                       max(i.year) AS year, max(i.genre) AS genre,
                       -- A track is its disc and track number; one without a track number is its title.
                       count(DISTINCT CASE WHEN i.track_no IS NULL THEN 't:' || i.title_key
                                           ELSE coalesce(i.disc_no, 1) || ':' || i.track_no END) AS tracks,
                       sum(coalesce(i.play_count, 0)) AS server_plays, max(i.added_at) AS added,
                       group_concat(DISTINCT l.source) AS sources
                FROM items i JOIN libraries l ON l.ref = i.library_ref AND l.enabled = 1
                WHERE i.kind = 'track' AND i.album_key <> ''
                GROUP BY i.album_artist_key, i.album_key)
            SELECT g.*, (g.server_plays > 0 OR EXISTS (
                SELECT 1 FROM temp.heard h WHERE h.album_key = g.ak
                AND h.artist_key IN (SELECT x.ark FROM temp.album_artists x WHERE x.aak = g.aak AND x.ak = g.ak))) AS played
            FROM g;
            """)
        albumsSignature = signature
        return try body(db)
    }
}
