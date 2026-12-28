import Foundation

/// Source for browsing content. Persisted under `"BrowserSource"`, so the case names are
/// part of the saved format.
enum LibraryBrowserSource: Equatable, Codable {
    case local
    case plex(serverId: String)
    case subsonic(serverId: String)
    case jellyfin(serverId: String)
    case emby(serverId: String)
    case radio
    case youtube

    /// Whether this is the local library
    var isLocal: Bool {
        if case .local = self { return true }
        return false
    }

    /// Whether this is a Plex source
    var isPlex: Bool {
        if case .plex = self { return true }
        return false
    }
    
    /// Whether this is a radio source
    var isRadio: Bool {
        if case .radio = self { return true }
        return false
    }

    /// Whether this is a YouTube source
    var isYouTube: Bool {
        if case .youtube = self { return true }
        return false
    }

    /// YouTube reuses the Internet Radio tab's UI to list its channels/videos.
    var usesRadioTab: Bool { isRadio || isYouTube }

    /// Whether it can have playlists: stations and channels have none.
    var hasPlaylists: Bool { !usesRadioTab }

    /// The server of a remote source
    var serverId: String? {
        switch self {
        case .local, .radio, .youtube:
            return nil
        case .plex(let id), .subsonic(let id), .jellyfin(let id), .emby(let id):
            return id
        }
    }
    
    /// Whether its manager is connected to the server it names. The browser saves a source before that connects.
    var isConnected: Bool {
        switch self {
        case .local, .radio, .youtube: return true
        case .plex(let id): return PlexManager.shared.currentServer?.id == id
        case .subsonic(let id): return SubsonicManager.shared.currentServer?.id == id
        case .jellyfin(let id): return JellyfinManager.shared.currentServer?.id == id
        case .emby(let id): return EmbyManager.shared.currentServer?.id == id
        }
    }

    /// Persistence key
    static let userDefaultsKey = "BrowserSource"
    
    /// Save to UserDefaults
    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.userDefaultsKey)
        }
    }
    
    /// Load from UserDefaults
    static func load() -> LibraryBrowserSource? {
        guard let data = UserDefaults.standard.data(forKey: userDefaultsKey),
              let source = try? JSONDecoder().decode(LibraryBrowserSource.self, from: data) else {
            return nil
        }
        return source
    }

    /// The saved source, or Local when its server is not configured: what the library browser opens on, and
    /// what a `.wmz` skin's catalog holds. Plex lists its servers only after launch: until then a linked
    /// account's saved server stands (`plexServerDidChange`).
    static func restored() -> LibraryBrowserSource {
        guard let saved = load() else {
            if PlexManager.shared.isLinked, let first = PlexManager.shared.servers.first {
                return .plex(serverId: first.id)
            }
            return .local
        }
        if saved.isPlex && !PlexManager.shared.isLinked { return .local }
        return saved.configured() ?? (saved.isPlex ? saved : .local)
    }

    /// This source if its server is configured, else the first configured server of its kind; nil
    /// when there is none. Local, Internet Radio and YouTube are always configured.
    func configured() -> LibraryBrowserSource? {
        let servers: [String]
        let first: (String) -> LibraryBrowserSource
        switch self {
        case .local, .radio, .youtube: return self
        case .plex: servers = PlexManager.shared.servers.map(\.id); first = LibraryBrowserSource.plex
        case .subsonic: servers = SubsonicManager.shared.servers.map(\.id); first = LibraryBrowserSource.subsonic
        case .jellyfin: servers = JellyfinManager.shared.servers.map(\.id); first = LibraryBrowserSource.jellyfin
        case .emby: servers = EmbyManager.shared.servers.map(\.id); first = LibraryBrowserSource.emby
        }
        if let serverId, servers.contains(serverId) { return self }
        return servers.first.map(first)
    }
}
