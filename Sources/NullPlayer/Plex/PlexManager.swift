import Foundation
import AppKit
import NullPlayerCore

/// Singleton managing Plex account linking, server discovery, and state
class PlexManager {
    
    // MARK: - Singleton
    
    static let shared = PlexManager()
    
    // MARK: - Notifications
    
    static let accountDidChangeNotification = Notification.Name("PlexAccountDidChange")
    static let serversDidChangeNotification = Notification.Name("PlexServersDidChange")
    static let libraryDidChangeNotification = Notification.Name("PlexLibraryDidChange")
    static let connectionStateDidChangeNotification = Notification.Name("PlexConnectionStateDidChange")
    
    // MARK: - Account State
    
    /// The linked Plex account (nil if not linked)
    private(set) var account: PlexAccount? {
        didSet {
            NotificationCenter.default.post(name: Self.accountDidChangeNotification, object: self)
        }
    }
    
    /// Whether a Plex account is linked
    var isLinked: Bool {
        account != nil
    }
    
    // MARK: - Server State
    
    /// All discovered servers for the account
    private(set) var servers: [PlexServer] = [] {
        didSet {
            NotificationCenter.default.post(name: Self.serversDidChangeNotification, object: self)
        }
    }
    
    /// Currently selected server
    private(set) var currentServer: PlexServer? {
        didSet {
            // Reset client and library when server changes
            if oldValue?.id != currentServer?.id {
                serverClient = nil
                currentLibrary = nil
                if let server = currentServer, let token = account?.authToken {
                    serverClient = PlexServerClient(server: server, authToken: token)
                }
            }
            // Only save to UserDefaults if we have a valid server (don't overwrite with nil)
            if let serverId = currentServer?.id {
                UserDefaults.standard.set(serverId, forKey: "PlexCurrentServerID")
            }
        }
    }
    
    /// Currently selected library (can be any type - music, movies, or shows)
    private(set) var currentLibrary: PlexLibrary? {
        didSet {
            // Clear cached content when library changes
            if oldValue?.id != currentLibrary?.id {
                clearCachedContent()
            }
            NotificationCenter.default.post(name: Self.libraryDidChangeNotification, object: self)
            // Only save to UserDefaults if we have a valid library (don't overwrite with nil)
            if let libraryId = currentLibrary?.id {
                UserDefaults.standard.set(libraryId, forKey: "PlexCurrentLibraryID")
            }
        }
    }
    
    /// Client for the current server
    private(set) var serverClient: PlexServerClient?
    
    /// All available libraries on the current server (music, movies, shows)
    private(set) var availableLibraries: [PlexLibrary] = []

    /// Task for the initial background server refresh — awaitable by CLI mode
    private(set) var serverRefreshTask: Task<Void, Never>?

    /// The first part of `serverRefreshTask`: finishes once the account's servers are listed, or cannot
    /// be. The rest connects the selected server, which takes a while when it does not answer.
    private(set) var serverListTask: Task<Void, Never>?
    
    // MARK: - Cached Library Content
    
    /// Notification posted when library content is preloaded
    static let libraryContentDidPreloadNotification = Notification.Name("PlexLibraryContentDidPreload")

    /// Posted on main when who listed `cachedPlaylists` is to list them again: one was saved, a fetch brought another
    /// list, or `refreshCachedContent` dropped them. A preload has its own (`libraryContentDidPreloadNotification`).
    static let playlistsDidChangeNotification = Notification.Name("PlexPlaylistsDidChange")
    
    /// Cached artists for music library
    private(set) var cachedArtists: [PlexArtist] = []
    
    /// Cached albums for music library
    private(set) var cachedAlbums: [PlexAlbum] = []
    
    /// Cached movies for movie library
    private(set) var cachedMovies: [PlexMovie] = []
    
    /// Cached TV shows for show library
    private(set) var cachedShows: [PlexShow] = []
    
    /// Cached playlists (not library-specific)
    private(set) var cachedPlaylists: [PlexPlaylist] = []

    /// The list last told of. One like it is no news: readers ask again for an empty one, which would not end.
    /// None since a fetch failed: whoever asked in vain is told of the next, whatever it brings.
    private var toldPlaylists: [PlexPlaylist]?

    /// Counts playlist saves and refreshes, so a list asked for before one does not replace the list fetched after it.
    private var playlistRevision = 0
    
    /// Whether library content has been preloaded
    private(set) var isContentPreloaded: Bool = false
    
    /// Loading state for preload
    private(set) var isPreloading: Bool = false
    
    // MARK: - Connection State
    
    enum ConnectionState {
        case disconnected
        case connecting
        case connected
        case error(Error)
    }
    
    private(set) var connectionState: ConnectionState = .disconnected {
        didSet {
            NotificationCenter.default.post(name: Self.connectionStateDidChangeNotification, object: self)
        }
    }
    
    // MARK: - Private Properties
    
    let authClient: PlexAuthClient
    private var linkingTask: Task<Bool, Error>?
    
    /// The server listing and the connection in flight, used on main only. Whoever wants the same one waits for
    /// it. Each is a task of its own, so cancelling a caller does not cancel it.
    private var listing: Task<Void, Error>?
    private var connecting: (serverID: String, task: Task<Void, Error>)?
    /// The newest connection's number: an older one sets nothing.
    private var connectionNumber = 0
    
    // MARK: - Initialization
    
    private init() {
        authClient = PlexAuthClient()
        loadSavedAccount()
    }
    
    // MARK: - Account Persistence
    
    func loadSavedAccount() {
        guard let savedAccount = KeychainHelper.shared.getPlexAccount() else {
            NSLog("PlexManager: No saved account found in keychain")
            return
        }
        
        self.account = savedAccount
        
        // Restore servers and selection in background
        // Asked for off main, which launch keeps busy.
        let answer = Task.detached { [authClient] in
            try await authClient.fetchResources(token: savedAccount.authToken)
        }
        serverListTask = Task { _ = try? await listServers(answer) }
        serverRefreshTask = Task { await refreshServersInBackground(answer) }
    }
    
    private func saveAccount() {
        guard let account = account else {
            KeychainHelper.shared.clearPlexCredentials()
            return
        }
        _ = KeychainHelper.shared.setPlexAccount(account)
    }
    
    // MARK: - Account Linking (PIN Flow)
    
    /// Start the PIN-based account linking process
    /// - Returns: The PIN to display to the user
    func startLinking() async throws -> PlexPIN {
        // Create a new PIN
        let pin = try await authClient.createPIN()
        return pin
    }
    
    /// Open the plex.tv/link page in the browser
    func openLinkPage() {
        authClient.openLinkPage()
    }
    
    /// Poll for PIN authorization
    /// - Parameters:
    ///   - pin: The PIN from startLinking()
    ///   - onUpdate: Optional callback for progress updates
    /// - Returns: true if authorization succeeded
    @discardableResult
    func pollForAuthorization(pin: PlexPIN, onUpdate: ((PlexPIN) -> Void)? = nil) async throws -> Bool {
        // Cancel any existing linking task
        linkingTask?.cancel()
        
        let task = Task {
            let authorizedPIN = try await authClient.pollForAuthorization(pin: pin, onUpdate: onUpdate)
            
            guard let token = authorizedPIN.authToken else {
                throw PlexAuthError.unauthorized
            }
            
            // Fetch user info
            let userAccount = try await authClient.fetchUser(token: token)
            
            // Update state on main thread
            await MainActor.run {
                self.abandonConnections()
                self.account = userAccount
                self.saveAccount()
            }
            
            // Fetch servers
            try await refreshServers()
            
            return true
        }
        
        linkingTask = task
        return try await task.value
    }
    
    /// Cancel any in-progress linking
    func cancelLinking() {
        linkingTask?.cancel()
        linkingTask = nil
    }
    
    /// Unlink the Plex account and clear all credentials
    func unlinkAccount() {
        // Cancel any operations
        linkingTask?.cancel()
        linkingTask = nil
        abandonConnections()
        
        // Clear state
        account = nil
        servers = []
        currentServer = nil
        currentLibrary = nil
        serverClient = nil
        availableLibraries = []
        connectionState = .disconnected
        
        // Clear cached content
        clearCachedContent()
        
        // Clear saved data
        KeychainHelper.shared.clearPlexCredentials()
        UserDefaults.standard.removeObject(forKey: "PlexCurrentServerID")
        UserDefaults.standard.removeObject(forKey: "PlexCurrentLibraryID")
    }
    
    // MARK: - Server Management
    
    /// Refresh the list of available servers, then connect to the last one used, else the first.
    /// `answer` is plex.tv's, when it has been asked already.
    @MainActor
    func refreshServers(_ answer: Task<[PlexServer], Error>? = nil) async throws {
        try await listServers(answer)
        // A connection already under way is what the user, or the library, asked for.
        let wanted = connecting?.serverID ?? UserDefaults.standard.string(forKey: "PlexCurrentServerID")
        guard let server = servers.first(where: { $0.id == wanted }) ?? servers.first else {
            connectionState = .error(PlexServerError.serverNotFound)
            return
        }
        do {
            try await connect(to: server)
        } catch {
            // Don't throw - we still have the server list, just no active connection
            NSLog("PlexManager: Failed to connect to server %@: %@", server.name, error.localizedDescription.redactingSensitiveURLQueryItems)
        }
    }

    /// Set `servers`, joining a listing in flight. `connectionState` stays `.connecting`: a connection follows.
    @MainActor
    private func listServers(_ answer: Task<[PlexServer], Error>? = nil) async throws {
        guard let token = account?.authToken else { throw PlexAuthError.unauthorized }
        try await (listing ?? startListing(answer, token: token)).value
        // The account can change between the listing's end and here.
        guard account?.authToken == token else { throw CancellationError() }
    }

    @MainActor
    private func startListing(_ answer: Task<[PlexServer], Error>?, token: String) -> Task<Void, Error> {
        connectionState = .connecting
        let task = Task { @MainActor in
            do {
                let fetchedServers = if let answer { try await answer.value } else {
                    try await authClient.fetchResources(token: token)
                }
                try Task.checkCancellation()
                listing = nil
                servers = fetchedServers
            } catch {
                if !Task.isCancelled {
                    listing = nil
                    connectionState = .error(error)
                }
                throw error
            }
        }
        listing = task
        return task
    }

    /// The account changed: what is in flight for the old one no longer sets anything.
    private func abandonConnections() {
        listing?.cancel()
        listing = nil
        connecting?.task.cancel()
        connecting = nil
        connectionNumber += 1
    }

    /// Refresh servers without throwing (for background refresh)
    private func refreshServersInBackground(_ answer: Task<[PlexServer], Error>) async {
        do {
            try await refreshServers(answer)

            // Preload library content in the background without blocking the refresh
            // task itself. Callers that await serverRefreshTask (e.g. the CLI) only need
            // the connection and library selection to be ready, not a full library scan.
            Task.detached(priority: .utility) { [weak self] in
                await self?.preloadLibraryContent()
            }
        } catch {
            NSLog("PlexManager: Background refresh failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
        }
    }
    
    /// Preload library content in the background for faster Plex browser opening
    func preloadLibraryContent() async {
        guard let client = serverClient else {
            NSLog("PlexManager: Cannot preload - no server connected")
            return
        }

        guard !isPreloading else {
            NSLog("PlexManager: Already preloading, skipping")
            return
        }

        await MainActor.run {
            isPreloading = true
        }


        // Preload music from the current library if it's a music library
        if let musicLib = currentLibrary, musicLib.isMusicLibrary {
            do {
                let artists = try await client.fetchAllArtists(libraryID: musicLib.id)
                let albums = try await client.fetchAllAlbums(libraryID: musicLib.id)

                await MainActor.run {
                    if self.currentLibrary?.id == musicLib.id {
                        self.cachedArtists = artists
                        self.cachedAlbums = albums
                    }
                }
            } catch {
                NSLog("PlexManager: Music preload failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }

        // Preload movies from selected movie library, falling back to first movie library
        let movieLib = (currentLibrary?.isMovieLibrary == true ? currentLibrary : nil)
            ?? availableLibraries.first(where: { $0.isMovieLibrary })
        if let movieLib = movieLib {
            do {
                let movies = try await client.fetchAllMovies(libraryID: movieLib.id)
                await MainActor.run {
                    let activeMovieLib = (self.currentLibrary?.isMovieLibrary == true ? self.currentLibrary : nil)
                        ?? self.availableLibraries.first(where: { $0.isMovieLibrary })
                    if activeMovieLib?.id == movieLib.id {
                        self.cachedMovies = movies
                    }
                }
            } catch {
                NSLog("PlexManager: Movie preload failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }

        // Preload shows from selected show library, falling back to first show library
        let showLib = (currentLibrary?.isShowLibrary == true ? currentLibrary : nil)
            ?? availableLibraries.first(where: { $0.isShowLibrary })
        if let showLib = showLib {
            do {
                let shows = try await client.fetchAllShows(libraryID: showLib.id)
                await MainActor.run {
                    let activeShowLib = (self.currentLibrary?.isShowLibrary == true ? self.currentLibrary : nil)
                        ?? self.availableLibraries.first(where: { $0.isShowLibrary })
                    if activeShowLib?.id == showLib.id {
                        self.cachedShows = shows
                    }
                }
            } catch {
                NSLog("PlexManager: Show preload failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }

        await MainActor.run {
            self.isContentPreloaded = true
            self.isPreloading = false
            NotificationCenter.default.post(name: Self.libraryContentDidPreloadNotification, object: self)
        }

        NSLog("PlexManager: Library content preload complete")
    }
    
    /// Clear cached library content (called when library or server changes, or on refresh)
    func clearCachedContent() {
        cachedArtists = []
        cachedAlbums = []
        cachedMovies = []
        cachedShows = []
        cachedPlaylists = []
        cachedGenres = []
        isContentPreloaded = false
    }

    /// The library's Refresh: drops the cached content, and has whoever lists the playlists ask for them again. A list
    /// still on its way is older than the refresh.
    func refreshCachedContent() {
        clearCachedContent()
        playlistRevision += 1
        NotificationCenter.default.post(name: Self.playlistsDidChangeNotification, object: self)
    }
    
    /// Connect to a specific server, joining a connection to it in flight. One to another server is given up,
    /// and its callers wait for this one. The server, its client and its libraries are set together, once it has
    /// answered for all of them: one that cannot list its libraries is not connected, so a retry connects again.
    @MainActor
    func connect(to server: PlexServer) async throws {
        if let connecting, connecting.serverID == server.id { return try await finish(connecting.task) }
        guard account?.authToken != nil else { throw PlexAuthError.unauthorized }
        connecting?.task.cancel()
        connectionNumber += 1
        let number = connectionNumber
        connectionState = .connecting
        let task = Task { @MainActor in
            do {
                let client = try await workingClient(for: server)
                let libraries = try await client.fetchLibraries()
                guard number == connectionNumber else { throw CancellationError() }
                currentServer = server
                serverClient = client
                setLibraries(libraries)
                connecting = nil
                connectionState = .connected
                NSLog("PlexManager: Connected to server '%@'", server.name)
            } catch {
                guard number == connectionNumber else { throw CancellationError() }
                connecting = nil
                connectionState = .error(error)
                throw error
            }
        }
        connecting = (server.id, task)
        try await finish(task)
    }

    /// Waits for a connection, or for the one it was given up for.
    @MainActor
    private func finish(_ connection: Task<Void, Error>) async throws {
        do {
            try await connection.value
        } catch is CancellationError {
            guard let newer = connecting?.task else { throw CancellationError() }
            try await finish(newer)
        }
    }

    /// Connect to the account's server with this ID, listing the servers first when none are.
    @MainActor
    func connect(toServerID id: String) async throws {
        if servers.isEmpty { try await listServers() }
        guard currentServer?.id != id || serverClient == nil else { return }
        guard let server = servers.first(where: { $0.id == id }) else {
            // No connection follows the listing to end its `.connecting`.
            if connecting == nil, case .connecting = connectionState {
                connectionState = .error(PlexServerError.serverNotFound)
            }
            throw PlexServerError.serverNotFound
        }
        try await connect(to: server)
    }

    /// The connected client when `server` is the current one, else a `workingClient(for:)`.
    func client(for server: PlexServer) async throws -> PlexServerClient {
        // On main, where `connect(to:)` sets the two together: a launch may still be connecting.
        if let connected = await MainActor.run(body: { server.id == currentServer?.id ? serverClient : nil }) {
            return connected
        }
        return try await workingClient(for: server)
    }

    /// A client on the first of `server`'s connections that answers: local, then remote, then
    /// relay. Changes no state, so the Model Analysis Index can reach servers other than the
    /// current one (a friend's shared server) with it.
    func workingClient(for server: PlexServer) async throws -> PlexServerClient {
        guard let token = account?.authToken else {
            throw PlexAuthError.unauthorized
        }
        
        for (index, conn) in server.connections.enumerated() {
            NSLog("  Connection %d: %@ (local: %d, relay: %d)", index, conn.uri, conn.local ? 1 : 0, conn.relay ? 1 : 0)
        }
        
        // Try each connection in order until one works
        // Order: local non-relay, remote non-relay, relay
        let sortedConnections = server.connections.sorted { c1, c2 in
            // Prefer local, then non-relay
            if c1.local != c2.local { return c1.local }
            if c1.relay != c2.relay { return !c1.relay }
            return false
        }
        
        var workingClient: PlexServerClient? = nil
        var triedConnections: [String] = []
        
        for connection in sortedConnections {
            guard connection.url != nil else {
                NSLog("PlexManager: Skipping connection with invalid URL: %@", connection.uri.redactingSensitiveURLQueryItems)
                continue
            }
            
            let connType = connection.local ? "local" : (connection.relay ? "relay" : "remote")
            triedConnections.append("\(connType): \(connection.uri)")
            
            // Create a temporary server with just this connection to test it
            let testServer = PlexServer(
                id: server.id,
                name: server.name,
                product: server.product,
                productVersion: server.productVersion,
                platform: server.platform,
                platformVersion: server.platformVersion,
                device: server.device,
                owned: server.owned,
                connections: [connection],
                accessToken: server.accessToken
            )
            
            guard let client = PlexServerClient(server: testServer, authToken: token) else {
                NSLog("PlexManager: Failed to create client for connection: %@", connection.uri.redactingSensitiveURLQueryItems)
                continue
            }
            
            // Check connection with short timeout
            let isOnline = await client.checkConnection()
            if isOnline {
                workingClient = client
                break
            } else {
                NSLog("PlexManager: Connection failed: %@", connection.uri.redactingSensitiveURLQueryItems)
            }
        }
        
        guard let client = workingClient else {
            NSLog("PlexManager: All connections failed for server '%@'", server.name)
            let triedList = triedConnections.joined(separator: "\n")
            throw PlexServerError.allConnectionsFailed(serverName: server.name, tried: triedList)
        }
        return client
    }
    
    // MARK: - Library Management
    
    /// Set the current server's libraries, and select the last one used, else the first with music.
    @MainActor
    private func setLibraries(_ allLibraries: [PlexLibrary]) {
        for lib in allLibraries {
            NSLog("  Library: %@ (type: %@, id: %@)", lib.title, lib.type, lib.id)
        }
        availableLibraries = allLibraries
        
        if let savedLibraryID = UserDefaults.standard.string(forKey: "PlexCurrentLibraryID"),
           let savedLibrary = allLibraries.first(where: { $0.id == savedLibraryID }) {
            // Restore saved library
            currentLibrary = savedLibrary
        } else if let firstMusicLibrary = allLibraries.first(where: { $0.isMusicLibrary }) {
            // Default to first music library
            currentLibrary = firstMusicLibrary
            NSLog("PlexManager: Defaulting to music library: %@", firstMusicLibrary.title)
        } else if let firstLibrary = allLibraries.first {
            // Fall back to first available library
            currentLibrary = firstLibrary
            NSLog("PlexManager: Defaulting to first library: %@", firstLibrary.title)
        }
    }
    
    /// Select a library (any type)
    func selectLibrary(_ library: PlexLibrary) {
        let libraryChanged = currentLibrary?.id != library.id
        currentLibrary = library
        
        // Preload content for the new library in the background
        if libraryChanged {
            Task {
                await preloadLibraryContent()
            }
        }
    }
    
    // MARK: - Content Fetching (Convenience)
    
    /// Fetch artists from the current library (returns empty if not a music library)
    func fetchArtists() async throws -> [PlexArtist] {
        guard let client = serverClient, let library = currentLibrary else {
            return []
        }
        guard library.isMusicLibrary else {
            return []  // Not a music library, return empty
        }
        return try await client.fetchAllArtists(libraryID: library.id)
    }
    
    /// Fetch every album in the current library (returns empty if not a music library)
    func fetchAllAlbums() async throws -> [PlexAlbum] {
        guard let client = serverClient, let library = currentLibrary, library.isMusicLibrary else {
            return []
        }
        return try await client.fetchAllAlbums(libraryID: library.id)
    }

    /// Fetch tracks from the current library (returns empty if not a music library)
    func fetchTracks(offset: Int = 0, limit: Int = 100) async throws -> [PlexTrack] {
        guard let client = serverClient, let library = currentLibrary else {
            return []
        }
        guard library.isMusicLibrary else {
            return []  // Not a music library, return empty
        }
        return try await client.fetchTracks(libraryID: library.id, offset: offset, limit: limit)
    }
    
    /// Fetch albums for an artist (with fallback to library section filter)
    func fetchAlbums(forArtist artist: PlexArtist) async throws -> [PlexAlbum] {
        guard let client = serverClient else {
            return []
        }
        
        // Primary: fetch via /library/metadata/{id}/children
        let albums = try await client.fetchAlbums(forArtist: artist.id)
        if !albums.isEmpty {
            return albums
        }
        
        // Fallback: query library section with artist.id filter
        // This handles cases where the /children endpoint returns empty
        // (compilation artists, metadata agent quirks, etc.)
        guard let library = currentLibrary, library.isMusicLibrary else {
            return []
        }
        NSLog("PlexManager: fetchAlbums /children returned empty for '%@' (id=%@), trying library section filter fallback", artist.title, artist.id)
        return try await client.fetchAlbumsByArtistFilter(artistID: artist.id, libraryID: library.id)
    }
    
    /// Fetch tracks for an artist directly (bypasses album hierarchy)
    /// Used as a last-resort fallback when album fetch returns empty
    func fetchTracks(forArtist artist: PlexArtist) async throws -> [PlexTrack] {
        guard let client = serverClient, let library = currentLibrary, library.isMusicLibrary else {
            return []
        }
        return try await client.fetchTracksByArtistFilter(artistID: artist.id, libraryID: library.id)
    }
    
    /// Fetch tracks for an album
    func fetchTracks(forAlbum album: PlexAlbum) async throws -> [PlexTrack] {
        guard let client = serverClient else {
            return []
        }
        return try await client.fetchTracks(forAlbum: album.id)
    }
    
    /// Search the current library
    func search(query: String, type: SearchType = .all) async throws -> PlexSearchResults {
        guard let client = serverClient, let library = currentLibrary else {
            return PlexSearchResults()
        }
        return try await client.search(query: query, in: library, type: type).results
    }

    /// `search`, with the albums of each matched artist record merged in through
    /// `fetchAlbums(forArtist:)`, as the Artists tab lists them — the album hub is capped. Only in
    /// a music library, where the artist hits are kept to it. For lists that show the album hits.
    func searchWithArtistAlbums(query: String) async throws -> PlexSearchResults {
        guard let client = serverClient, let library = currentLibrary else {
            return PlexSearchResults()
        }
        var (results, artistRecords) = try await client.search(query: query, in: library)
        if library.isMusicLibrary {
            results.albums = await SearchArtistAlbumMerge.merged(
                results.albums, artists: artistRecords, key: \.identityKey
            ) { try await self.fetchAlbums(forArtist: $0) }
        }
        return results
    }
    
    // MARK: - Video Content Fetching
    
    /// The current library if it's a movie library, otherwise the first available movie library
    private var movieLibrary: PlexLibrary? {
        currentLibrary?.isMovieLibrary == true ? currentLibrary : availableLibraries.first(where: { $0.isMovieLibrary })
    }

    /// The current library if it's a show library, otherwise the first available show library
    private var showLibrary: PlexLibrary? {
        currentLibrary?.isShowLibrary == true ? currentLibrary : availableLibraries.first(where: { $0.isShowLibrary })
    }

    /// Fetch every movie in `movieLibrary`
    func fetchAllMovies() async throws -> [PlexMovie] {
        guard let client = serverClient, let library = movieLibrary else { return [] }
        return try await client.fetchAllMovies(libraryID: library.id)
    }

    /// Fetch every show in `showLibrary`
    func fetchAllShows() async throws -> [PlexShow] {
        guard let client = serverClient, let library = showLibrary else { return [] }
        return try await client.fetchAllShows(libraryID: library.id)
    }
    
    /// Fetch seasons for a TV show
    func fetchSeasons(forShow show: PlexShow) async throws -> [PlexSeason] {
        guard let client = serverClient else {
            throw PlexServerError.invalidURL
        }
        return try await client.fetchSeasons(forShow: show.id)
    }
    
    /// Fetch episodes for a season
    func fetchEpisodes(forSeason season: PlexSeason) async throws -> [PlexEpisode] {
        guard let client = serverClient else {
            throw PlexServerError.invalidURL
        }
        return try await client.fetchEpisodes(forSeason: season.id)
    }
    
    // MARK: - Detailed Metadata (includes external IDs)
    
    /// Fetch detailed movie metadata including IMDB/TMDB IDs
    func fetchMovieDetails(movieID: String) async throws -> PlexMovie? {
        guard let client = serverClient else {
            return nil
        }
        return try await client.fetchMovieDetails(movieID: movieID)
    }
    
    /// Fetch detailed show metadata including IMDB/TMDB/TVDB IDs
    func fetchShowDetails(showID: String) async throws -> PlexShow? {
        guard let client = serverClient else {
            return nil
        }
        return try await client.fetchShowDetails(showID: showID)
    }
    
    /// Fetch detailed episode metadata including IMDB ID
    func fetchEpisodeDetails(episodeID: String) async throws -> PlexEpisode? {
        guard let client = serverClient else {
            return nil
        }
        return try await client.fetchEpisodeDetails(episodeID: episodeID)
    }
    
    // MARK: - Playlist Operations
    
    /// Fetch all playlists (not library-specific)
    func fetchPlaylists() async throws -> [PlexPlaylist] {
        guard let client = serverClient else {
            return []
        }
        let revision = await MainActor.run { playlistRevision }
        let playlists: [PlexPlaylist]
        do { playlists = try await client.fetchPlaylists() } catch {
            // Not one given up for a newer: the news that made it give up would be told again, without end.
            if !Task.isCancelled { await MainActor.run { toldPlaylists = nil } }
            throw error
        }
        // On main, where `connect(to:)` changes the server: a list that lands after that is not kept as the
        // new one's. By ID: the same server connected again has a new client.
        await MainActor.run {
            guard serverClient?.server.id == client.server.id, revision == playlistRevision else { return }
            cachedPlaylists = playlists
            guard playlists != toldPlaylists else { return }
            toldPlaylists = playlists
            NotificationCenter.default.post(name: Self.playlistsDidChangeNotification, object: self)
        }
        return playlists
    }

    /// Create an audio playlist of `ratingKeys` and refresh the cached list so it shows at once.
    @MainActor
    func createPlaylist(name: String, ratingKeys: [String]) async throws {
        guard let client = serverClient else { throw PlexServerError.serverOffline }
        try await client.createAudioPlaylist(title: name, ratingKeys: ratingKeys)
        // The playlist exists now: a failed refresh must not fail the save, or a retry duplicates it.
        // An empty cache sends the next reader to the server, but a later save's list stays.
        // A save on a server since left must not advance the revision, or it drops the current server's refresh.
        guard serverClient?.server.id == client.server.id else { return }
        playlistRevision += 1
        let revision = playlistRevision
        // A refresh that fails leaves the cache empty; one that succeeds has already stored its list.
        let refreshFailed = (try? await fetchPlaylists()) == nil
        guard refreshFailed, serverClient?.server.id == client.server.id, revision == playlistRevision else { return }
        cachedPlaylists = []
        NotificationCenter.default.post(name: Self.playlistsDidChangeNotification, object: self)
    }
    
    /// Fetch audio playlists only
    func fetchAudioPlaylists() async throws -> [PlexPlaylist] {
        guard let client = serverClient else {
            return []
        }
        return try await client.fetchAudioPlaylists()
    }
    
    /// Fetch tracks in a playlist
    /// For smart playlists, pass the content URI as fallback
    func fetchPlaylistTracks(playlistID: String, smartContent: String? = nil) async throws -> [PlexTrack] {
        guard let client = serverClient else {
            return []
        }
        return try await client.fetchPlaylistTracks(playlistID: playlistID, smartContent: smartContent)
    }
    
    // MARK: - URL Generation
    
    /// Get streaming URL for a track
    func streamURL(for track: PlexTrack) -> URL? {
        serverClient?.streamURL(for: track)
    }
    
    /// Get artwork URL
    func artworkURL(thumb: String?, size: Int = 300) -> URL? {
        serverClient?.artworkURL(thumb: thumb, width: size, height: size)
    }
    
    /// Get streaming URL for a movie
    func streamURL(for movie: PlexMovie) -> URL? {
        serverClient?.streamURL(for: movie)
    }
    
    /// Get streaming URL for an episode
    func streamURL(for episode: PlexEpisode) -> URL? {
        serverClient?.streamURL(for: episode)
    }
    
    /// Get headers required for streaming (needed for remote/relay connections)
    var streamingHeaders: [String: String]? {
        serverClient?.streamingHeaders
    }

    /// Fetch the audio sample rate for a track via its rating key.
    /// Returns nil if unavailable (network error, server not connected, etc.)
    func fetchSampleRate(for ratingKey: String) async -> Int? {
        guard let client = serverClient,
              let track = try? await client.fetchTrackDetails(trackID: ratingKey) else {
            return nil
        }
        return track.media.first?.audioSampleRate
    }

    static func inferAudioContentType(from media: PlexMedia?) -> String? {
        let candidates = [
            media?.audioCodec,
            media?.container,
            media?.parts.first?.container
        ]

        for candidate in candidates {
            guard let format = candidate?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !format.isEmpty else { continue }

            switch format {
            case "mp3", "mpeg", "mpga":
                return "audio/mpeg"
            case "flac":
                return "audio/flac"
            case "aac", "m4a", "mp4":
                return "audio/mp4"
            case "wav", "wave":
                return "audio/wav"
            case "aiff", "aif":
                return "audio/aiff"
            case "ogg", "oga", "vorbis":
                return "audio/ogg"
            case "opus":
                return "audio/opus"
            case "wma":
                return "audio/x-ms-wma"
            case "alac":
                return "audio/alac"
            default:
                continue
            }
        }

        return nil
    }
    
    // MARK: - Track Conversion
    
    /// Convert one of the current server's tracks to an AudioEngine-compatible Track
    func convertToTrack(_ plexTrack: PlexTrack) -> Track? {
        guard let client = serverClient, let track = Self.track(from: plexTrack, client: client) else {
            NSLog("PlexManager: Cannot convert track '%@' - no stream URL (missing partKey)", plexTrack.title)
            return nil
        }
        return track
    }

    /// The playable track for `plexTrack`, which `client`'s server holds; nil when it has no file to stream.
    static func track(from plexTrack: PlexTrack, client: PlexServerClient) -> Track? {
        guard let streamURL = client.streamURL(for: plexTrack) else { return nil }

        let media = plexTrack.media.first
        // No artist when the title already starts with it (avoid "Artist - Artist - Song")
        var artist = plexTrack.grandparentTitle
        let title = plexTrack.title
        if let artistName = artist, title.lowercased().hasPrefix(artistName.lowercased() + " - ") {
            artist = nil
        }

        return Track(
            url: streamURL,
            title: title,
            artist: artist,
            album: plexTrack.parentTitle,
            duration: plexTrack.durationInSeconds,
            bitrate: media?.bitrate,
            sampleRate: media?.audioSampleRate,
            channels: media?.audioChannels,
            plexRatingKey: plexTrack.id,  // Store rating key for play tracking
            plexServerId: client.server.id,
            artworkThumb: plexTrack.thumb,
            genre: plexTrack.genre,
            contentType: inferAudioContentType(from: media)
        )
    }

    /// Convert multiple Plex tracks to AudioEngine-compatible Tracks
    func convertToTracks(_ plexTracks: [PlexTrack]) -> [Track] {
        plexTracks.compactMap { convertToTrack($0) }
    }
    
    /// Convert a Plex movie to an AudioEngine-compatible Track (video type)
    func convertToTrack(_ movie: PlexMovie) -> Track? {
        guard let streamURL = streamURL(for: movie) else {
            NSLog("PlexManager: Cannot convert movie '%@' - no stream URL", movie.title)
            return nil
        }
        
        return Track(
            url: streamURL,
            title: movie.title,
            artist: nil,  // `displayTitle` puts the artist first; a studio there read "Paramount Pictures - Airplane!"
            album: nil,
            duration: movie.durationInSeconds,
            bitrate: movie.media.first?.bitrate,
            sampleRate: movie.media.first?.audioSampleRate,
            channels: movie.media.first?.audioChannels,
            plexRatingKey: movie.id,
            plexServerId: currentServer?.id,
            artworkThumb: movie.thumb,
            mediaType: .video,
            playHistoryContentTypeOverride: "movie"
        )
    }

    /// Convert a Plex episode to an AudioEngine-compatible Track (video type)
    func convertToTrack(_ episode: PlexEpisode) -> Track? {
        guard let streamURL = streamURL(for: episode) else {
            NSLog("PlexManager: Cannot convert episode '%@' - no stream URL", episode.title)
            return nil
        }
        
        // The show is the artist, so `displayTitle` reads "Show - S01E02 - Episode Title"; the
        // title carrying the show too doubled it.
        let showTitle = episode.grandparentTitle ?? "Unknown Show"
        let episodeTitle = "\(episode.episodeIdentifier) - \(episode.title)"
        
        return Track(
            url: streamURL,
            title: episodeTitle,
            artist: showTitle,  // Use show name as "artist"
            album: episode.parentTitle,  // Use season name as "album"
            duration: episode.durationInSeconds,
            bitrate: episode.media.first?.bitrate,
            sampleRate: episode.media.first?.audioSampleRate,
            channels: episode.media.first?.audioChannels,
            plexRatingKey: episode.id,
            plexServerId: currentServer?.id,
            artworkThumb: episode.thumb,
            mediaType: .video,
            playHistoryContentTypeOverride: "tv"
        )
    }

    /// Convert multiple Plex movies to AudioEngine-compatible Tracks
    func convertToTracks(_ movies: [PlexMovie]) -> [Track] {
        movies.compactMap { convertToTrack($0) }
    }
    
    /// Convert multiple Plex episodes to AudioEngine-compatible Tracks
    func convertToTracks(_ episodes: [PlexEpisode]) -> [Track] {
        episodes.compactMap { convertToTrack($0) }
    }
    
    // MARK: - Radio/Mix Generation
    
    /// Create a track radio based on a seed track
    /// - Parameters:
    ///   - track: The seed track
    ///   - limit: Maximum number of tracks to include
    /// - Returns: Array of tracks for the radio playlist, or empty if unavailable
    func createTrackRadio(from track: PlexTrack, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create track radio") else {
            return []
        }
        
        do {
            let plexTracks = try await client.createTrackRadio(
                trackID: track.id,
                libraryID: library.id,
                limit: limit
            )
            
            let tracks = convertToTracks(plexTracks)
            NSLog("PlexManager: Track radio created with %d tracks", tracks.count)
            return PlexRadioHistory.shared.filterOutHistoryTracks(tracks)
        } catch {
            NSLog("PlexManager: Failed to create track radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Create an artist radio based on a seed artist
    /// - Parameters:
    ///   - artist: The seed artist
    ///   - limit: Maximum number of tracks to include
    /// - Returns: Array of tracks for the radio playlist, or empty if unavailable
    func createArtistRadio(from artist: PlexArtist, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create artist radio") else {
            return []
        }
        
        do {
            let plexTracks = try await client.createArtistRadio(
                artistID: artist.id,
                libraryID: library.id,
                limit: limit
            )
            
            let tracks = convertToTracks(plexTracks)
            NSLog("PlexManager: Artist radio created with %d tracks", tracks.count)
            return PlexRadioHistory.shared.filterOutHistoryTracks(tracks)
        } catch {
            NSLog("PlexManager: Failed to create artist radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Create an album radio based on a seed album
    /// - Parameters:
    ///   - album: The seed album
    ///   - limit: Maximum number of tracks to include
    /// - Returns: Array of tracks for the radio playlist, or empty if unavailable
    func createAlbumRadio(from album: PlexAlbum, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create album radio") else {
            return []
        }
        
        do {
            let plexTracks = try await client.createAlbumRadio(
                albumID: album.id,
                libraryID: library.id,
                limit: limit
            )
            
            let tracks = convertToTracks(plexTracks)
            NSLog("PlexManager: Album radio created with %d tracks", tracks.count)
            return PlexRadioHistory.shared.filterOutHistoryTracks(tracks)
        } catch {
            NSLog("PlexManager: Failed to create album radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Check if radio features are likely available (requires Plex Pass + sonic analysis)
    /// This is a best-effort check; actual availability depends on server configuration
    var isRadioLikelyAvailable: Bool {
        // Radio features require a connected music library
        guard serverClient != nil, currentLibrary?.isMusicLibrary == true else {
            return false
        }
        return true
    }
    
    // MARK: - Genre Fetching
    
    /// Cached genres for the current library
    private var cachedGenres: [String] = []
    
    /// Fetch available genres from the current library
    func fetchGenres() async -> [String] {
        guard let client = serverClient, let library = currentLibrary else {
            NSLog("PlexManager: Cannot fetch genres - no server or library connected")
            return RadioConfig.fallbackGenres
        }
        
        do {
            NSLog("PlexManager: Fetching genres for library '%@' (id=%@ type=%@)",
                  library.title, library.id, library.type)
            let genres = try await client.fetchGenres(libraryID: library.id)
            cachedGenres = genres
            let hasJazz = genres.contains { $0.localizedCaseInsensitiveCompare("Jazz") == .orderedSame }
            NSLog("PlexManager: Cached %d genres for library '%@' (id=%@); contains Jazz=%@; genres=%@",
                  genres.count, library.title, library.id, hasJazz ? "yes" : "no", genres.joined(separator: ", "))
            return genres
        } catch {
            NSLog("PlexManager: Failed to fetch genres: %@, using fallback", error.localizedDescription.redactingSensitiveURLQueryItems)
            return RadioConfig.fallbackGenres
        }
    }
    
    /// Get cached genres or fetch if empty
    func getGenres() async -> [String] {
        if !cachedGenres.isEmpty {
            let hasJazz = cachedGenres.contains { $0.localizedCaseInsensitiveCompare("Jazz") == .orderedSame }
            NSLog("PlexManager: Returning %d cached genres for library '%@' (id=%@); contains Jazz=%@; genres=%@",
                  cachedGenres.count,
                  currentLibrary?.title ?? "nil",
                  currentLibrary?.id ?? "nil",
                  hasJazz ? "yes" : "no",
                  cachedGenres.joined(separator: ", "))
            return cachedGenres
        }
        NSLog("PlexManager: Genre cache empty for library '%@' (id=%@); fetching",
              currentLibrary?.title ?? "nil",
              currentLibrary?.id ?? "nil")
        return await fetchGenres()
    }

    private func radioLibraryContext(logPrefix: String) -> (PlexServerClient, PlexLibrary)? {
        guard let client = serverClient else {
            NSLog("PlexManager: Cannot %@ - no server connected", logPrefix)
            return nil
        }
        if let library = currentLibrary, library.isMusicLibrary {
            return (client, library)
        }
        if let currentLibrary {
            NSLog("PlexManager: %@ requested with non-music library '%@' (type: %@)", logPrefix, currentLibrary.title, currentLibrary.type)
        }
        if let musicLibrary = availableLibraries.first(where: { $0.isMusicLibrary }) {
            NSLog("PlexManager: Falling back to music library '%@' for %@", musicLibrary.title, logPrefix)
            return (client, musicLibrary)
        }
        NSLog("PlexManager: Cannot %@ - no music library available", logPrefix)
        return nil
    }
    
    // MARK: - Extended Radio Methods (Non-Sonic and Sonic Versions)
    
    /// Filter tracks to limit duplicates per artist for better radio variety
    /// - Parameters:
    ///   - tracks: The tracks to filter
    ///   - limit: The desired number of tracks
    ///   - maxPerArtist: Maximum tracks allowed per artist (default from RadioConfig)
    /// - Returns: Filtered tracks with artist variety
    private func filterForArtistVariety(_ tracks: [Track], limit: Int, maxPerArtist: Int = RadioConfig.maxTracksPerArtist) -> [Track] {
        if maxPerArtist <= RadioPlaybackOptions.unlimitedMaxTracksPerArtist {
            let unfiltered = Array(tracks.prefix(limit))
            NSLog("PlexManager: Artist variety filter disabled (unlimited) - input: %d, output: %d",
                  tracks.count, unfiltered.count)
            return unfiltered
        }
        var result: [Track] = []
        var artistCounts: [String: Int] = [:]
        
        for track in tracks {
            // Normalize artist name: trim whitespace and lowercase for comparison
            let artist = track.artist?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "unknown"
            let currentCount = artistCounts[artist, default: 0]
            
            if currentCount < maxPerArtist {
                result.append(track)
                artistCounts[artist] = currentCount + 1
                
                if result.count >= limit {
                    break
                }
            }
        }
        
        // Spread out tracks so same artist isn't back-to-back
        let spreadResult = spreadArtistTracks(result)
        
        NSLog("PlexManager: Artist variety filter - input: %d, output: %d, unique artists: %d", 
              tracks.count, spreadResult.count, artistCounts.count)
        return spreadResult
    }
    
    /// Reorder tracks to avoid same artist playing back-to-back
    private func spreadArtistTracks(_ tracks: [Track]) -> [Track] {
        guard tracks.count > 2 else { return tracks }
        
        var result: [Track] = []
        var remaining = tracks
        var lastArtist: String? = nil
        
        while !remaining.isEmpty {
            // Find a track that's not by the last artist
            let nextIndex = remaining.firstIndex { track in
                let artist = track.artist?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "unknown"
                return artist != lastArtist
            }
            
            if let index = nextIndex {
                let track = remaining.remove(at: index)
                lastArtist = track.artist?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "unknown"
                result.append(track)
            } else {
                // No choice but to add a back-to-back track (all remaining are same artist)
                let track = remaining.removeFirst()
                lastArtist = track.artist?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "unknown"
                result.append(track)
            }
        }
        
        return result
    }

    /// Apply history filtering + artist variety filtering to radio tracks
    private func applyRadioFilters(_ tracks: [Track], limit: Int, maxPerArtist: Int = RadioConfig.maxTracksPerArtist) -> [Track] {
        let historyFiltered = PlexRadioHistory.shared.filterOutHistoryTracks(tracks)
        return filterForArtistVariety(historyFiltered, limit: limit, maxPerArtist: maxPerArtist)
    }

    /// Get a seed track for sonic radio: currently playing Plex track, or random from library
    private func getSonicSeedTrackID() async -> String? {
        // Check if currently playing track is a Plex track
        if let currentTrack = WindowManager.shared.audioEngine.currentTrack,
           let ratingKey = currentTrack.plexRatingKey {
            NSLog("PlexManager: Using current playing track as sonic seed: %@", ratingKey)
            return ratingKey
        }
        
        // Otherwise, pick a truly random track from the library
        guard let (client, library) = radioLibraryContext(logPrefix: "resolve sonic seed") else {
            return nil
        }
        
        do {
            // Use random sort to get a different seed each time
            let queryItems = [
                URLQueryItem(name: "type", value: "10"),
                URLQueryItem(name: "sort", value: "random"),
                URLQueryItem(name: "limit", value: "1")
            ]
            
            guard let request = client.buildRequest(path: "/library/sections/\(library.id)/all", queryItems: queryItems) else {
                return nil
            }
            
            let response: PlexResponse<PlexMetadataResponse> = try await client.performRequest(request)
            if let randomTrack = response.mediaContainer.metadata?.first {
                NSLog("PlexManager: Using random track as sonic seed: %@", randomTrack.ratingKey)
                return randomTrack.ratingKey
            }
        } catch {
            NSLog("PlexManager: Failed to get random seed track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
        }
        
        return nil
    }
    
    // MARK: Library Radio
    
    /// Library Radio - Non-Sonic (random tracks from library)
    func createLibraryRadio(limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create library radio") else {
            return []
        }
        
        do {
            let fetchLimit = RadioPlaybackOptions.candidateFetchLimit(
                for: limit,
                maxPerArtist: RadioConfig.maxTracksPerArtist
            )
            var plexTracks = try await client.createLibraryRadio(libraryID: library.id, limit: fetchLimit)
            if plexTracks.isEmpty && fetchLimit > 0 {
                NSLog("PlexManager: Library radio random query returned 0 tracks, falling back to library track fetch")
                plexTracks = try await client.fetchTracks(libraryID: library.id, offset: 0, limit: fetchLimit).shuffled()
            }
            let allTracks = convertToTracks(plexTracks)
            let tracks = applyRadioFilters(allTracks, limit: limit)
            NSLog("PlexManager: Library radio created with %d tracks", tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create library radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Library Radio - Sonic (sonically similar to seed track)
    func createLibraryRadioSonic(limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create library radio (sonic)") else {
            return []
        }
        
        guard let seedTrackID = await getSonicSeedTrackID() else {
            NSLog("PlexManager: Cannot create library radio (sonic) - no seed track available")
            return []
        }
        
        do {
            let fetchLimit = limit * RadioConfig.overFetchMultiplier
            let plexTracks = try await client.createLibraryRadioSonic(trackID: seedTrackID, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            // Sonic: limit to 1 track per artist for maximum variety
            let tracks = applyRadioFilters(allTracks, limit: limit, maxPerArtist: 1)
            NSLog("PlexManager: Library radio (sonic) created with %d tracks", tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create library radio (sonic): %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    // MARK: Genre Radio
    
    /// Genre Radio - Non-Sonic
    func createGenreRadio(genre: String, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create genre radio") else {
            return []
        }
        
        do {
            let fetchLimit = RadioPlaybackOptions.candidateFetchLimit(
                for: limit,
                maxPerArtist: RadioConfig.maxTracksPerArtist
            )
            let plexTracks = try await client.createGenreRadio(genre: genre, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            let tracks = applyRadioFilters(allTracks, limit: limit)
            NSLog("PlexManager: Genre radio (%@) created with %d tracks", genre, tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create genre radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Genre Radio - Sonic
    func createGenreRadioSonic(genre: String, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create genre radio (sonic)") else {
            return []
        }
        
        guard let seedTrackID = await getSonicSeedTrackID() else {
            NSLog("PlexManager: Cannot create genre radio (sonic) - no seed track available")
            return []
        }
        
        do {
            let fetchLimit = limit * RadioConfig.overFetchMultiplier
            let plexTracks = try await client.createGenreRadioSonic(genre: genre, trackID: seedTrackID, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            // Sonic: limit to 1 track per artist for maximum variety
            let tracks = applyRadioFilters(allTracks, limit: limit, maxPerArtist: 1)
            NSLog("PlexManager: Genre radio (sonic) (%@) created with %d tracks", genre, tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create genre radio (sonic): %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    // MARK: Decade Radio
    
    /// Decade Radio - Non-Sonic
    func createDecadeRadio(startYear: Int, endYear: Int, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create decade radio") else {
            return []
        }
        
        do {
            let fetchLimit = RadioPlaybackOptions.candidateFetchLimit(
                for: limit,
                maxPerArtist: RadioConfig.maxTracksPerArtist
            )
            let plexTracks = try await client.createDecadeRadio(startYear: startYear, endYear: endYear, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            let tracks = applyRadioFilters(allTracks, limit: limit)
            NSLog("PlexManager: Decade radio (%d-%d) created with %d tracks", startYear, endYear, tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create decade radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Decade Radio - Sonic
    func createDecadeRadioSonic(startYear: Int, endYear: Int, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create decade radio (sonic)") else {
            return []
        }
        
        guard let seedTrackID = await getSonicSeedTrackID() else {
            NSLog("PlexManager: Cannot create decade radio (sonic) - no seed track available")
            return []
        }
        
        do {
            let fetchLimit = limit * RadioConfig.overFetchMultiplier
            let plexTracks = try await client.createDecadeRadioSonic(startYear: startYear, endYear: endYear, trackID: seedTrackID, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            // Sonic: limit to 1 track per artist for maximum variety
            let tracks = applyRadioFilters(allTracks, limit: limit, maxPerArtist: 1)
            NSLog("PlexManager: Decade radio (sonic) (%d-%d) created with %d tracks", startYear, endYear, tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create decade radio (sonic): %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    // MARK: Hits Radio
    
    /// Only the Hits Radio - Non-Sonic
    func createHitsRadio(limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create hits radio") else {
            return []
        }
        
        do {
            let fetchLimit = RadioPlaybackOptions.candidateFetchLimit(
                for: limit,
                maxPerArtist: RadioConfig.maxTracksPerArtist
            )
            let plexTracks = try await client.createHitsRadio(libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            let tracks = applyRadioFilters(allTracks, limit: limit)
            NSLog("PlexManager: Hits radio created with %d tracks", tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create hits radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Only the Hits Radio - Sonic
    func createHitsRadioSonic(limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create hits radio (sonic)") else {
            return []
        }
        
        guard let seedTrackID = await getSonicSeedTrackID() else {
            NSLog("PlexManager: Cannot create hits radio (sonic) - no seed track available")
            return []
        }
        
        do {
            let fetchLimit = limit * RadioConfig.overFetchMultiplier
            let plexTracks = try await client.createHitsRadioSonic(trackID: seedTrackID, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            // Sonic: limit to 1 track per artist for maximum variety
            let tracks = applyRadioFilters(allTracks, limit: limit, maxPerArtist: 1)
            NSLog("PlexManager: Hits radio (sonic) created with %d tracks", tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create hits radio (sonic): %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    // MARK: Deep Cuts Radio
    
    /// Deep Cuts Radio - Non-Sonic
    func createDeepCutsRadio(limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create deep cuts radio") else {
            return []
        }
        
        do {
            let fetchLimit = RadioPlaybackOptions.candidateFetchLimit(
                for: limit,
                maxPerArtist: RadioConfig.maxTracksPerArtist
            )
            let plexTracks = try await client.createDeepCutsRadio(libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            let tracks = applyRadioFilters(allTracks, limit: limit)
            NSLog("PlexManager: Deep cuts radio created with %d tracks", tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create deep cuts radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Deep Cuts Radio - Sonic
    func createDeepCutsRadioSonic(limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create deep cuts radio (sonic)") else {
            return []
        }
        
        guard let seedTrackID = await getSonicSeedTrackID() else {
            NSLog("PlexManager: Cannot create deep cuts radio (sonic) - no seed track available")
            return []
        }
        
        do {
            let fetchLimit = limit * RadioConfig.overFetchMultiplier
            let plexTracks = try await client.createDeepCutsRadioSonic(trackID: seedTrackID, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            // Sonic: limit to 1 track per artist for maximum variety
            let tracks = applyRadioFilters(allTracks, limit: limit, maxPerArtist: 1)
            NSLog("PlexManager: Deep cuts radio (sonic) created with %d tracks", tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create deep cuts radio (sonic): %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    // MARK: - Rating Radio
    
    /// Rating Radio - Non-Sonic
    /// Plays tracks the user has rated at or above the minimum rating threshold
    /// - Parameters:
    ///   - minRating: Minimum user rating (0-10 scale, where 10 = 5 stars)
    ///   - limit: Maximum number of tracks to return
    func createRatingRadio(minRating: Double, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create rating radio") else {
            return []
        }
        
        do {
            let fetchLimit = RadioPlaybackOptions.candidateFetchLimit(
                for: limit,
                maxPerArtist: RadioConfig.maxTracksPerArtist
            )
            let plexTracks = try await client.createRatingRadio(minRating: minRating, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            let tracks = applyRadioFilters(allTracks, limit: limit)
            NSLog("PlexManager: Rating radio (%.1f+ stars) created with %d tracks", minRating / 2, tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create rating radio: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
    
    /// Rating Radio - Sonic
    /// Plays tracks sonically similar to the seed that are rated at or above the minimum rating
    /// - Parameters:
    ///   - minRating: Minimum user rating (0-10 scale, where 10 = 5 stars)
    ///   - limit: Maximum number of tracks to return
    func createRatingRadioSonic(minRating: Double, limit: Int = RadioConfig.defaultLimit) async -> [Track] {
        guard let (client, library) = radioLibraryContext(logPrefix: "create rating radio (sonic)") else {
            return []
        }
        
        guard let seedTrackID = await getSonicSeedTrackID() else {
            NSLog("PlexManager: Cannot create rating radio (sonic) - no seed track available")
            return []
        }
        
        do {
            let fetchLimit = limit * RadioConfig.overFetchMultiplier
            let plexTracks = try await client.createRatingRadioSonic(minRating: minRating, trackID: seedTrackID, libraryID: library.id, limit: fetchLimit)
            let allTracks = convertToTracks(plexTracks)
            // Sonic: limit to 1 track per artist for maximum variety
            let tracks = applyRadioFilters(allTracks, limit: limit, maxPerArtist: 1)
            NSLog("PlexManager: Rating radio (sonic, %.1f+ stars) created with %d tracks", minRating / 2, tracks.count)
            return tracks
        } catch {
            NSLog("PlexManager: Failed to create rating radio (sonic): %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }
}
