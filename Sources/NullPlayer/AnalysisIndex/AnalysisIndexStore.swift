import Foundation
import SQLite

/// One library on one source, as the Model Analysis Index records it.
struct AnalysisLibrary: Sendable {
    let source: String        // local, plex, subsonic, jellyfin, emby
    let serverID: String
    let serverName: String
    let libraryID: String
    let libraryName: String
    let kind: String          // music, movie, show, video
    let owned: Bool

    var serverRef: String { "\(source):\(serverID)" }
    var ref: String { "\(serverRef):\(libraryID)" }
}

/// One playable thing in a library: a track, a movie or a show.
struct AnalysisItem: Sendable {
    let id: String
    let kind: String          // track, movie, show
    let title: String
    var artist: String? = nil
    var albumArtist: String? = nil
    var album: String? = nil
    var genre: String? = nil
    var year: Int? = nil
    var trackNumber: Int? = nil
    var discNumber: Int? = nil
    var duration: Double? = nil  // seconds
    var addedAt: Date? = nil
    var rating: Double? = nil    // 0-10
    var playCount: Int? = nil    // the server's own count, which includes other apps
}

/// The Model Analysis Index: every enabled library's contents in one SQLite file
/// (`analysis_index.db`), next to `library.db` but never part of it, so it can be deleted and
/// rebuilt from the servers at any time. `library.db` is attached read-only as `hist` so queries
/// can join the play history.
final class AnalysisIndexStore: @unchecked Sendable {  // SQLite.swift connections are serialized (FULLMUTEX)
    static let shared = AnalysisIndexStore()

    private(set) var db: Connection?
    /// A read-only connection for the small main-thread reads (menu, sync start). `db`'s serial
    /// queue holds for a whole bulk-write transaction, so reads on it would wait for the sync.
    private var reader: Connection?
    private var historyURL: URL?
    /// Whether `library.db` is attached as `hist`, so the play history can be joined.
    private(set) var hasHistory = false
    /// Serializes the queries, which rebuild shared temp tables (`AnalysisIndexQuery.swift`).
    let queryLock = NSLock()
    /// What `temp.albums` was last built from; see `withAlbums`.
    var albumsSignature: String?

    func open() {
        guard db == nil,
              let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let dir = appSupport.appendingPathComponent("NullPlayer")
        open(at: dir.appendingPathComponent("analysis_index.db"),
             historyDB: dir.appendingPathComponent("library.db"))
    }

    /// Opens the index at `url`; `historyDB` is the `library.db` whose `play_events` is joined.
    func open(at url: URL, historyDB: URL?) {
        do {
            let connection = try Connection(url.path)
            try connection.execute("""
                PRAGMA journal_mode=WAL;
                PRAGMA synchronous=NORMAL;
                CREATE TABLE IF NOT EXISTS libraries (
                    ref TEXT PRIMARY KEY, source TEXT NOT NULL, server_name TEXT NOT NULL,
                    library_name TEXT NOT NULL, kind TEXT NOT NULL, owned INTEGER NOT NULL,
                    enabled INTEGER NOT NULL, item_count INTEGER NOT NULL DEFAULT 0, last_synced_at REAL);
                CREATE TABLE IF NOT EXISTS items (
                    library_ref TEXT NOT NULL, item_id TEXT NOT NULL, kind TEXT NOT NULL,
                    title TEXT NOT NULL, artist TEXT, album_artist TEXT, album TEXT, genre TEXT,
                    year INTEGER, track_no INTEGER, disc_no INTEGER, duration REAL, added_at REAL,
                    rating REAL, play_count INTEGER,
                    title_key TEXT NOT NULL, artist_key TEXT NOT NULL,
                    album_artist_key TEXT NOT NULL, album_key TEXT NOT NULL,
                    PRIMARY KEY (library_ref, item_id));
                CREATE INDEX IF NOT EXISTS idx_items_album ON items(album_artist_key, album_key);
                CREATE INDEX IF NOT EXISTS idx_items_artist ON items(artist_key);
                CREATE INDEX IF NOT EXISTS idx_items_genre ON items(genre);
                """)
            connection.busyTimeout = 5
            connection.createFunction("npkey", argumentCount: 1, deterministic: true) { args in
                Self.key(args[0] as? String)
            }
            historyURL = historyDB
            attachHistoryIfNeeded()
            reader = try Connection(url.path, readonly: true)
            reader?.busyTimeout = 5
            db = connection
        } catch {
            NSLog("AnalysisIndexStore: Failed to open %@: %@", url.path, error.localizedDescription)
        }
    }

    /// Attaches `library.db` as `hist` once it exists. Called at open, and again before each query
    /// (under `queryLock`), since the index can open before the library does on a fresh install.
    func attachHistoryIfNeeded() {
        guard let db, !hasHistory, let historyURL, FileManager.default.fileExists(atPath: historyURL.path) else { return }
        do {
            try db.attach(.uri(historyURL.path, parameters: [.mode(.readOnly)]), as: "hist")
            hasHistory = true
        } catch {
            NSLog("AnalysisIndexStore: Failed to attach %@: %@", historyURL.path, error.localizedDescription)
        }
    }

    /// Records `library` (keeping the user's enabled choice once made; a new library starts
    /// enabled only when it is the user's own) and returns whether it is enabled.
    @discardableResult
    func register(_ library: AnalysisLibrary) throws -> Bool {
        guard let db else { return false }
        try db.run("""
            INSERT INTO libraries (ref, source, server_name, library_name, kind, owned, enabled)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(ref) DO UPDATE SET server_name = excluded.server_name,
                library_name = excluded.library_name, kind = excluded.kind, owned = excluded.owned
            """, library.ref, library.source, library.serverName, library.libraryName, library.kind,
            library.owned ? 1 : 0, library.owned ? 1 : 0)
        return (try db.scalar("SELECT enabled FROM libraries WHERE ref = ?", library.ref) as? Int64) == 1
    }

    /// Replaces everything indexed for `ref` with `items`. Returns false, writing nothing, when the
    /// library was switched off meanwhile (checked inside the transaction, so a row drop that has
    /// already run is not undone by a late sync).
    // ponytail: full replace per sync; switch to updated-since cursors if sync time hurts.
    @discardableResult
    func replaceItems(ref: String, with items: [AnalysisItem]) throws -> Bool {
        guard let db else { return false }
        var wrote = false
        try db.transaction {
            guard (try db.scalar("SELECT enabled FROM libraries WHERE ref = ?", ref) as? Int64) == 1 else { return }
            try db.run("DELETE FROM items WHERE library_ref = ?", ref)
            let insert = try db.prepare("""
                INSERT OR REPLACE INTO items (library_ref, item_id, kind, title, artist, album_artist, album,
                    genre, year, track_no, disc_no, duration, added_at, rating, play_count,
                    title_key, artist_key, album_artist_key, album_key)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """)
            for item in items {
                let artistKey = Self.key(item.artist ?? item.albumArtist)
                // An empty album artist (a server's "") falls back to the track artist, as a missing one does.
                let albumArtistKey = Self.key(item.albumArtist).isEmpty ? artistKey : Self.key(item.albumArtist)
                try insert.run(ref, item.id, item.kind, item.title, item.artist, item.albumArtist, item.album,
                               item.genre, item.year, item.trackNumber, item.discNumber, item.duration,
                               item.addedAt?.timeIntervalSince1970, item.rating, item.playCount,
                               Self.key(item.title), artistKey, albumArtistKey, Self.key(item.album))
            }
            try db.run("UPDATE libraries SET item_count = ?, last_synced_at = ? WHERE ref = ?",
                       items.count, Date().timeIntervalSince1970, ref)
            wrote = true
        }
        return wrote
    }

    /// Drops the libraries of `reachedServers` that are not in `keeping`, and returns their refs.
    func prune(reachedServers: Set<String>, keeping: Set<String>) throws -> [String] {
        guard let db else { return [] }
        let gone = try db.prepare("SELECT ref FROM libraries").compactMap { $0[0] as? String }.filter { ref in
            !keeping.contains(ref) && reachedServers.contains { ref.hasPrefix($0 + ":") }
        }
        for ref in gone {
            try db.run("DELETE FROM items WHERE library_ref = ?", ref)
            try db.run("DELETE FROM libraries WHERE ref = ?", ref)
        }
        return gone
    }

    /// Switches a library on or off. Switching it off does not drop its rows: `dropItems` does,
    /// off the main thread, since a big library is hundreds of thousands of rows.
    func setEnabled(_ enabled: Bool, ref: String) throws {
        guard let db else { return }
        try db.run("UPDATE libraries SET enabled = ? WHERE ref = ?", enabled ? 1 : 0, ref)
    }

    /// Drops what was indexed for `ref`.
    func dropItems(ref: String) throws {
        guard let db else { return }
        try db.run("DELETE FROM items WHERE library_ref = ?", ref)
    }

    /// When the least recently synced enabled library was synced; nil when one never was, or
    /// none is known yet.
    func lastSynced() -> Date? {
        guard let reader,
              let row = try? reader.prepare("""
                  SELECT count(*), count(last_synced_at), min(last_synced_at) FROM libraries WHERE enabled = 1
                  """).failableNext(),
              let known = row[0] as? Int64, known > 0, row[1] as? Int64 == known,
              let oldest = row[2] as? Double else { return nil }
        return Date(timeIntervalSince1970: oldest)
    }

    struct LibraryRow {
        let ref: String
        let label: String     // "plex · Home · Music"
        let owned: Bool
        let enabled: Bool
        let itemCount: Int
        let lastSynced: Date?
    }

    func libraries() -> [LibraryRow] {
        guard let reader, let rows = try? reader.prepare("""
            SELECT ref, source, server_name, library_name, owned, enabled, item_count, last_synced_at
            FROM libraries ORDER BY source, server_name, library_name
            """) else { return [] }
        return rows.map { row in
            LibraryRow(ref: row[0] as? String ?? "",
                       label: [row[1], row[2], row[3]].compactMap { $0 as? String }.joined(separator: " · "),
                       owned: row[4] as? Int64 == 1, enabled: row[5] as? Int64 == 1,
                       itemCount: Int(row[6] as? Int64 ?? 0),
                       lastSynced: (row[7] as? Double).map { Date(timeIntervalSince1970: $0) })
        }
    }

    /// The match key for names: case, accents, punctuation, a leading "The" and bracketed
    /// suffixes like "(Remastered 2011)" are ignored, so the same album on two servers, or a
    /// history row and an indexed track, compare equal.
    static func key(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: " and ")
        let unbracketed = folded.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        let words = { (text: String) -> [Substring] in
            String(text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " })
                .split(separator: " ")
        }
        var kept = words(unbracketed)
        if kept.isEmpty { kept = words(folded) }
        if kept.count > 1, kept.first == "the" { kept.removeFirst() }
        return kept.joined(separator: " ")
    }
}
