import Foundation
import NullPlayerCore

/// Fills the Model Analysis Index. Each library is registered (so it shows up and can be
/// switched on), and only enabled ones are fetched. Plex covers every server on the account,
/// friends' shared ones included; Subsonic, Jellyfin and Emby cover their connected server.
///
/// Logs only what matters: the start, each failure, each library dropped, and one summary line.
@MainActor
enum AnalysisIndexSync {
    static let staleAfter: TimeInterval = 24 * 3600

    /// The sync in progress, if any; one at a time.
    private(set) static var running: Task<Void, Never>?

    /// Syncs in the background unless one is running; `force` false skips an index synced in
    /// the last day. `only` fetches just those libraries (a library just ticked) while every
    /// library is still listed. Started when the MCP server starts, by Model Analysis Index ▸
    /// Sync Now, and by ticking a library.
    static func start(force: Bool, only: Set<String>? = nil) {
        guard running == nil else {
            // A forced request during a run is kept and started when the run ends.
            if force {
                if let only { queuedOnly.formUnion(only) } else { queuedAll = true }
            }
            return
        }
        let store = AnalysisIndexStore.shared
        store.open()
        if !force, let synced = store.lastSynced(), Date().timeIntervalSince(synced) < staleAfter { return }
        let dropped = dropping
        running = Task {
            await dropped?.value
            await run(store: store, only: only) { NSLog("AnalysisIndex: %@", $0) }
            running = nil
            startQueued()
        }
    }

    /// Forced requests that arrived during a run: a full sync if one was asked for, else the
    /// libraries ticked meanwhile.
    private static var queuedAll = false
    private static var queuedOnly: Set<String> = []

    private static func startQueued() {
        guard queuedAll || !queuedOnly.isEmpty else { return }
        let only: Set<String>? = queuedAll ? nil : queuedOnly
        queuedAll = false
        queuedOnly = []
        start(force: true, only: only)
    }

    /// The row drop of a library switched off, run off the main thread; a sync started after it
    /// waits, so the drop cannot delete rows that sync just wrote.
    private static var dropping: Task<Void, Never>?

    static func drop(ref: String) {
        let store = AnalysisIndexStore.shared
        let previous = dropping
        dropping = Task.detached(priority: .utility) {
            await previous?.value
            do { try store.dropItems(ref: ref) } catch { NSLog("AnalysisIndex: failed to drop %@: %@", ref, error.localizedDescription) }
        }
    }

    /// The servers reached and the libraries they listed in this run, so a library a server no
    /// longer lists is dropped while an unreachable server's libraries are kept.
    private static var reachedServers: Set<String> = []
    private static var listedLibraries: Set<String> = []
    private static var onlyLibraries: Set<String>?
    private static var tally = (synced: 0, items: 0, off: 0, failed: 0)

    /// Syncs every source; `log` gets the major events.
    static func run(store: AnalysisIndexStore = .shared, only: Set<String>? = nil, log: (String) -> Void) async {
        reachedServers = []
        listedLibraries = []
        onlyLibraries = only
        tally = (0, 0, 0, 0)
        let started = Date()
        log(only == nil ? "sync started" : "sync started for \(only!.count) library")
        await syncLocal(store, log)
        await syncPlex(store, log)
        await syncSubsonic(store, log)
        await syncJellyfin(store, log)
        await syncEmby(store, log)
        do {
            // Off the main thread: a vanished library can be hundreds of thousands of rows.
            let (reached, listed) = (reachedServers, listedLibraries)
            let gone = try await Task.detached(priority: .utility) {
                try store.prune(reachedServers: reached, keeping: listed)
            }.value
            for gone in gone {
                log("dropped \(gone): its server no longer lists it")
            }
        } catch {
            log("failed to drop vanished libraries: \(error.localizedDescription)")
        }
        let seconds = Int(Date().timeIntervalSince(started))
        log("sync done in \(seconds / 60)m\(String(format: "%02d", seconds % 60))s: \(tally.synced) libraries, "
            + "\(tally.items) items; \(tally.off) switched off, \(tally.failed) failed")
    }

    // MARK: - One library

    private static func sync(_ library: AnalysisLibrary, _ store: AnalysisIndexStore, _ log: (String) -> Void,
                             fetch: @escaping @Sendable () async throws -> [AnalysisItem]) async {
        let label = "\(library.source) / \(library.serverName) / \(library.libraryName)"
        reachedServers.insert(library.serverRef)
        listedLibraries.insert(library.ref)
        do {
            guard try store.register(library) else {
                tally.off += 1
                return
            }
            if let only = onlyLibraries, !only.contains(library.ref) { return }
            // Fetching, mapping, keying and writing all run off the main thread: a big library is
            // hundreds of thousands of rows. `fetch` is `@Sendable`, so it is not main-actor bound.
            // nil when the library was switched off during the fetch, so nothing was written.
            let count = try await Task.detached(priority: .utility) { () async throws -> Int? in
                let items = try await fetch()
                return try store.replaceItems(ref: library.ref, with: items) ? items.count : nil
            }.value
            if let count {
                tally.synced += 1
                tally.items += count
            }
        } catch {
            tally.failed += 1
            log("failed \(label): \(firstLine(error))")
        }
    }

    /// Pages through a listing; shared libraries are fetched gently, a pause between pages.
    nonisolated private static func allPages<Item>(owned: Bool, pageSize: Int = 500,
                                       _ page: (_ offset: Int, _ limit: Int) async throws -> [Item]) async throws -> [Item] {
        try await PlexServerClient.fetchAllPages(pageSize: pageSize) { offset, limit in
            if !owned && offset > 0 { try await Task.sleep(nanoseconds: 500_000_000) }
            let items = try await page(offset, limit)
            return (items, items.count)
        }
    }

    // MARK: - Sources

    private static func syncLocal(_ store: AnalysisIndexStore, _ log: (String) -> Void) async {
        let library = MediaLibraryStore.shared
        await sync(AnalysisLibrary(source: "local", serverID: "local", serverName: "This Mac",
                                   libraryID: "music", libraryName: "Music", kind: "music", owned: true), store, log) {
            library.allTracks().map {
                AnalysisItem(id: $0.url.path, kind: "track", title: $0.title, artist: $0.artist,
                             albumArtist: $0.albumArtist, album: $0.album, genre: $0.genre, year: $0.year,
                             trackNumber: $0.trackNumber, discNumber: $0.discNumber, duration: $0.duration,
                             addedAt: $0.dateAdded, rating: $0.rating.map(Double.init), playCount: $0.playCount)
            }
        }
        await sync(AnalysisLibrary(source: "local", serverID: "local", serverName: "This Mac",
                                   libraryID: "video", libraryName: "Video", kind: "video", owned: true), store, log) {
            let movies = library.allMovies().map {
                AnalysisItem(id: $0.url.path, kind: "movie", title: $0.title, year: $0.year,
                             duration: $0.duration, addedAt: $0.dateAdded)
            }
            let shows = Dictionary(grouping: library.allEpisodes(), by: \.showTitle).map { title, episodes in
                AnalysisItem(id: "show:\(title)", kind: "show", title: title,
                             duration: episodes.reduce(0) { $0 + $1.duration },
                             addedAt: episodes.map(\.dateAdded).min())
            }
            return movies + shows
        }
    }

    private static func syncPlex(_ store: AnalysisIndexStore, _ log: (String) -> Void) async {
        let manager = PlexManager.shared
        guard manager.isLinked else { return }
        await manager.serverRefreshTask?.value
        for server in manager.servers {
            let client: PlexServerClient
            let sections: [PlexLibrary]
            do {
                if server.id == manager.currentServer?.id, let current = manager.serverClient {
                    client = current
                } else {
                    client = try await manager.workingClient(for: server)
                }
                // A fresh listing each sync: libraries added or removed since connecting show up.
                sections = try await client.fetchLibraries()
            } catch {
                // Unreachable: its libraries stay as last synced.
                tally.failed += 1
                log("failed plex / \(server.name): \(firstLine(error))")
                continue
            }
            reachedServers.insert("plex:\(server.id)")
            await syncPlexServer(server, client, sections, store, log)
        }
    }

    private static func syncPlexServer(_ server: PlexServer, _ client: PlexServerClient, _ sections: [PlexLibrary],
                                       _ store: AnalysisIndexStore, _ log: (String) -> Void) async {
        for section in sections {
            let kind = section.isMusicLibrary ? "music" : section.isMovieLibrary ? "movie" : section.isShowLibrary ? "show" : nil
            guard let kind else { continue }
            let library = AnalysisLibrary(source: "plex", serverID: server.id, serverName: server.name,
                                          libraryID: section.id, libraryName: section.title, kind: kind, owned: server.owned)
            await sync(library, store, log) {
                switch kind {
                case "music":
                    return try await allPages(owned: server.owned) { offset, limit in
                        try await client.fetchTracks(libraryID: section.id, offset: offset, limit: limit)
                    }.map {
                        AnalysisItem(id: $0.id, kind: "track", title: $0.title, artist: $0.grandparentTitle,
                                     album: $0.parentTitle, genre: $0.genre, year: $0.parentYear,
                                     trackNumber: $0.index, discNumber: $0.parentIndex,
                                     duration: $0.durationInSeconds, addedAt: $0.addedAt, rating: $0.userRating)
                    }
                case "movie":
                    return try await client.fetchAllMovies(libraryID: section.id).map {
                        AnalysisItem(id: $0.id, kind: "movie", title: $0.title, year: $0.year,
                                     duration: $0.durationInSeconds, addedAt: $0.addedAt)
                    }
                default:
                    return try await client.fetchAllShows(libraryID: section.id).map {
                        AnalysisItem(id: $0.id, kind: "show", title: $0.title, year: $0.year, addedAt: $0.addedAt)
                    }
                }
            }
        }
    }

    private static func syncSubsonic(_ store: AnalysisIndexStore, _ log: (String) -> Void) async {
        let manager = SubsonicManager.shared
        await manager.serverConnectTask?.value
        guard case .connected = manager.connectionState,
              let client = manager.serverClient, let server = manager.currentServer else { return }
        let listed: [SubsonicMusicFolder]
        do {
            listed = try await client.fetchMusicFolders()
        } catch {
            tally.failed += 1
            log("failed subsonic / \(server.name): \(firstLine(error))")
            return
        }
        reachedServers.insert("subsonic:\(server.id)")
        // No folders means the server exposes one library: everything.
        let folders: [SubsonicMusicFolder?] = listed.isEmpty ? [nil] : listed
        for folder in folders {
            let library = AnalysisLibrary(source: "subsonic", serverID: server.id, serverName: server.name,
                                          libraryID: folder?.id ?? "all", libraryName: folder?.name ?? "Music",
                                          kind: "music", owned: true)
            await sync(library, store, log) {
                try await allPages(owned: true) { offset, limit in
                    try await client.fetchSongsPage(offset: offset, count: limit, musicFolderId: folder?.id)
                }.map {
                    AnalysisItem(id: $0.id, kind: "track", title: $0.title, artist: $0.artist,
                                 albumArtist: $0.albumArtist, album: $0.album, genre: $0.genre, year: $0.year,
                                 trackNumber: $0.track, discNumber: $0.discNumber, duration: Double($0.duration),
                                 addedAt: $0.created,
                                 rating: $0.userRating.map { Double($0) * 2 } ?? ($0.starred == nil ? nil : 10),
                                 playCount: $0.playCount)
                }
            }
        }
    }

    private static func syncJellyfin(_ store: AnalysisIndexStore, _ log: (String) -> Void) async {
        let manager = JellyfinManager.shared
        await manager.serverConnectTask?.value
        guard case .connected = manager.connectionState,
              let client = manager.serverClient, let server = manager.currentServer else { return }
        let music: [JellyfinMusicLibrary], videos: [JellyfinMusicLibrary]
        do {
            (music, videos) = try await (client.fetchMusicLibraries(), client.fetchVideoLibraries())
        } catch {
            tally.failed += 1
            log("failed jellyfin / \(server.name): \(firstLine(error))")
            return
        }
        reachedServers.insert("jellyfin:\(server.id)")
        for section in music where isMusic(section.collectionType) {
            let library = AnalysisLibrary(source: "jellyfin", serverID: server.id, serverName: server.name,
                                          libraryID: section.id, libraryName: section.name, kind: "music", owned: true)
            await sync(library, store, log) {
                try await allPages(owned: true) { offset, limit in
                    try await client.fetchSongsPage(libraryId: section.id, startIndex: offset, limit: limit)
                }.map {
                    AnalysisItem(id: $0.id, kind: "track", title: $0.title, artist: $0.artist,
                                 albumArtist: $0.albumArtist, album: $0.album, genre: $0.genre, year: $0.year,
                                 trackNumber: $0.track, discNumber: $0.discNumber, duration: Double($0.duration),
                                 addedAt: $0.created, rating: favoriteRating($0.userRating, $0.isFavorite),
                                 playCount: $0.playCount)
                }
            }
        }
        for section in videos {
            let library = AnalysisLibrary(source: "jellyfin", serverID: server.id, serverName: server.name,
                                          libraryID: section.id, libraryName: section.name, kind: "video", owned: true)
            await sync(library, store, log) {
                let movies = try await client.fetchMovies(libraryId: section.id).map {
                    AnalysisItem(id: $0.id, kind: "movie", title: $0.title, year: $0.year,
                                 duration: $0.duration.map(Double.init),
                                 rating: favoriteRating(nil, $0.isFavorite), playCount: $0.playCount)
                }
                let shows = try await client.fetchShows(libraryId: section.id).map {
                    AnalysisItem(id: $0.id, kind: "show", title: $0.title, year: $0.year,
                                 rating: favoriteRating(nil, $0.isFavorite))
                }
                return movies + shows
            }
        }
    }

    private static func syncEmby(_ store: AnalysisIndexStore, _ log: (String) -> Void) async {
        let manager = EmbyManager.shared
        await manager.serverConnectTask?.value
        guard case .connected = manager.connectionState,
              let client = manager.serverClient, let server = manager.currentServer else { return }
        let music: [EmbyMusicLibrary], videos: [EmbyMusicLibrary]
        do {
            (music, videos) = try await (client.fetchMusicLibraries(), client.fetchVideoLibraries())
        } catch {
            tally.failed += 1
            log("failed emby / \(server.name): \(firstLine(error))")
            return
        }
        reachedServers.insert("emby:\(server.id)")
        for section in music where isMusic(section.collectionType) {
            let library = AnalysisLibrary(source: "emby", serverID: server.id, serverName: server.name,
                                          libraryID: section.id, libraryName: section.name, kind: "music", owned: true)
            await sync(library, store, log) {
                try await allPages(owned: true) { offset, limit in
                    try await client.fetchSongsPage(libraryId: section.id, startIndex: offset, limit: limit)
                }.map {
                    AnalysisItem(id: $0.id, kind: "track", title: $0.title, artist: $0.artist,
                                 albumArtist: $0.albumArtist, album: $0.album, genre: $0.genre, year: $0.year,
                                 trackNumber: $0.track, discNumber: $0.discNumber, duration: Double($0.duration),
                                 addedAt: $0.created, rating: favoriteRating($0.userRating, $0.isFavorite),
                                 playCount: $0.playCount)
                }
            }
        }
        for section in videos {
            let library = AnalysisLibrary(source: "emby", serverID: server.id, serverName: server.name,
                                          libraryID: section.id, libraryName: section.name, kind: "video", owned: true)
            await sync(library, store, log) {
                let movies = try await client.fetchMovies(libraryId: section.id).map {
                    AnalysisItem(id: $0.id, kind: "movie", title: $0.title, year: $0.year,
                                 duration: $0.duration.map(Double.init),
                                 rating: favoriteRating(nil, $0.isFavorite), playCount: $0.playCount)
                }
                let shows = try await client.fetchShows(libraryId: section.id).map {
                    AnalysisItem(id: $0.id, kind: "show", title: $0.title, year: $0.year,
                                 rating: favoriteRating(nil, $0.isFavorite))
                }
                return movies + shows
            }
        }
    }

    /// An error's first line: Plex's connection failure goes on to list every address it
    /// tried, which `PlexManager` already logs.
    private static func firstLine(_ error: Error) -> String {
        String(error.localizedDescription.redactingSensitiveURLQueryItems.prefix { $0 != "\n" })
    }

    /// Jellyfin's and Emby's `musicLibraries` are every view the user has (Live TV, Movies too),
    /// and a non-music view ignores `parentId`, returning the whole server's audio. An untyped
    /// view (mixed folders) may hold music, so it stays.
    private static func isMusic(_ collectionType: String?) -> Bool {
        (collectionType ?? "music").lowercased() == "music"
    }

    /// Jellyfin and Emby rate 0-100; a favourite with no rating counts as a 10.
    nonisolated private static func favoriteRating(_ rating: Int?, _ favorite: Bool) -> Double? {
        rating.map { Double($0) / 10 } ?? (favorite ? 10 : nil)
    }
}
