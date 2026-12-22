import AppKit

/// The artwork fetches both library browser views make the same way, and the one cache they share.
@MainActor
enum LibraryArtwork {
    static let cache = NSCache<NSString, NSImage>()

    /// A row's art cache key and loader, as `LibraryBrowserArt.itemArtwork` returns it.
    typealias ItemArtwork = (cacheKey: String?, load: () async -> NSImage?)

    /// Every request this file makes goes through here, so a `--ui-testing` launch, which promises
    /// no network, makes none (iTunes, TMDb, Deezer, server art).
    private static func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        guard AppDelegate.networkAllowed() else { throw URLError(.notConnectedToInternet) }
        return try await URLSession.shared.data(for: request)
    }

    private static func fetch(_ url: URL) async throws -> (Data, URLResponse) {
        try await fetch(URLRequest(url: url))
    }

    /// An http(s) image, cached under `cacheNamespace`. A favicon passes without an image MIME type.
    static func remote(urlString: String, cacheNamespace: String) async -> NSImage? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }

        let cacheKey = NSString(string: "\(cacheNamespace):\(trimmed)")
        if let cached = cache.object(forKey: cacheKey) { return cached }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            let (data, response) = try await fetch(request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let looksLikeIcon = url.path.lowercased().hasSuffix(".ico") || mime.contains("icon")
            guard mime.contains("image") || looksLikeIcon else { return nil }
            guard let image = NSImage(data: data) else { return nil }
            cache.setObject(image, forKey: cacheKey)
            return image
        } catch {
            return nil
        }
    }

    /// A station's art: the track's own, then the station icon, then the stream host's favicon.
    static func radio(for track: Track, station: RadioStation? = nil) async -> NSImage? {
        if let thumb = track.artworkThumb,
           let image = await remote(urlString: thumb, cacheNamespace: "radio") {
            return image
        }

        let activeStation = station ?? RadioManager.shared.currentStation
        if let iconURL = activeStation?.iconURL?.absoluteString,
           let image = await remote(urlString: iconURL, cacheNamespace: "radio") {
            return image
        }

        var hosts = Set<String>()
        if let host = track.url.host, !host.isEmpty { hosts.insert(host) }
        if let host = activeStation?.url.host, !host.isEmpty { hosts.insert(host) }

        var candidates: [String] = []
        for host in hosts {
            candidates.append("https://\(host)/favicon.ico")
            if !host.lowercased().hasPrefix("www.") {
                candidates.append("https://www.\(host)/favicon.ico")
            }
            candidates.append("http://\(host)/favicon.ico")
        }

        for candidate in candidates {
            if let image = await remote(urlString: candidate, cacheNamespace: "radio-favicon") {
                return image
            }
        }

        return nil
    }

    /// The Primary image of a Jellyfin item (an `artworkItemId`).
    static func jellyfin(itemId: String) async -> NSImage? {
        await serverImage(cacheKey: "jellyfin:\(itemId)",
                          url: JellyfinManager.shared.imageURL(itemId: itemId, imageTag: nil, size: 400))
    }

    /// The Primary image of an Emby item (an `artworkItemId`).
    static func emby(itemId: String) async -> NSImage? {
        await serverImage(cacheKey: "emby:\(itemId)",
                          url: EmbyManager.shared.imageURL(itemId: itemId, imageTag: nil, size: 400))
    }

    /// A Jellyfin row's art, from its `artworkItemId` (nil when the item has no picture).
    static func jellyfinItem(_ itemId: String?) -> ItemArtwork {
        guard let itemId else { return (nil, { nil }) }
        return ("jellyfin:\(itemId)", { await jellyfin(itemId: itemId) })
    }

    /// An Emby row's art, from its `artworkItemId` (nil when the item has no picture).
    static func embyItem(_ itemId: String?) -> ItemArtwork {
        guard let itemId else { return (nil, { nil }) }
        return ("emby:\(itemId)", { await emby(itemId: itemId) })
    }

    /// A Plex image by its thumb path, sent with the Plex streaming headers.
    static func plex(thumb: String, cacheKey: String) async -> NSImage? {
        var request = PlexManager.shared.artworkURL(thumb: thumb, size: 400).map { URLRequest(url: $0) }
        for (key, value) in PlexManager.shared.streamingHeaders ?? [:] {
            request?.setValue(value, forHTTPHeaderField: key)
        }
        return await serverImage(cacheKey: cacheKey, request: request)
    }

    /// A Subsonic cover by its cover-art id.
    static func subsonic(coverArt: String, cacheKey: String) async -> NSImage? {
        await serverImage(cacheKey: cacheKey,
                          url: SubsonicManager.shared.coverArtURL(coverArtId: coverArt, size: 400))
    }

    /// The image cached under `key`, else `load`'s, cached when it finds one.
    static func cached(_ key: String, _ load: () async -> NSImage?) async -> NSImage? {
        let cacheKey = NSString(string: key)
        if let cached = cache.object(forKey: cacheKey) { return cached }
        guard let image = await load() else { return nil }
        cache.setObject(image, forKey: cacheKey)
        return image
    }

    /// The iTunes Search request for one term, matched against `entity` (album or song). The term
    /// is a query item, so `&` and `+` in an artist or album name stay in the term instead of
    /// splitting the query.
    static func itunesSearchURL(term: String, entity: String = "album") -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: entity),
            URLQueryItem(name: "limit", value: "1"),
        ]
        return components?.url
    }

    /// An album cover from the iTunes Search API, for a track with no art of its own.
    static func web(artist: String?, album: String?, title: String?) async -> NSImage? {
        let searchTerm: String
        if let artist, !artist.isEmpty, let album, !album.isEmpty {
            searchTerm = "\(artist) \(album)"
        } else if let artist, !artist.isEmpty, let title, !title.isEmpty {
            searchTerm = "\(artist) \(title)"
        } else if let album, !album.isEmpty {
            searchTerm = album
        } else {
            return nil
        }
        return await itunesArtwork(term: searchTerm, entity: "album")
    }

    /// The cover of the song a radio stream names ("Artist - Title"). A song search, since a
    /// single's title rarely names its album. The caller checks the title names a song.
    static func song(streamTitle: String) async -> NSImage? {
        return await itunesArtwork(term: streamTitle.replacingOccurrences(of: " - ", with: " "), entity: "song")
    }

    /// The first iTunes Search result's cover, at 600x600, cached by term.
    private static func itunesArtwork(term searchTerm: String, entity: String) async -> NSImage? {
        let cacheKey = NSString(string: "web:\(entity):\(searchTerm)")
        if let cached = cache.object(forKey: cacheKey) { return cached }
        guard let url = itunesSearchURL(term: searchTerm, entity: entity) else { return nil }

        do {
            let (data, _) = try await fetch(url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (json["results"] as? [[String: Any]])?.first,
                  let artworkURL = first["artworkUrl100"] as? String,
                  // 600x600 instead of the 100x100 the search returns.
                  let highRes = URL(string: artworkURL.replacingOccurrences(of: "100x100", with: "600x600")) else {
                return nil
            }
            let (imageData, _) = try await fetch(highRes)
            guard let image = NSImage(data: imageData) else { return nil }
            cache.setObject(image, forKey: cacheKey)
            return image
        } catch {
            NSLog("LibraryArtwork: Failed to load web artwork: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return nil
        }
    }

    /// One Deezer artist whose name matches: their picture, and the counts that tell same-named
    /// artists apart (Deezer has five called "Rush").
    struct WebArtistImage {
        let data: Data
        let albums: Int
        let fans: Int
    }

    /// The pictures of the first six Deezer artists named `artist` (ignoring case, accents and
    /// punctuation, so "All Stars" finds "All-Stars"), in Deezer's search order. Leaves out an artist
    /// with no photo: Deezer's image server sends a grey silhouette for one, under the empty hash and
    /// under real-looking hashes alike, so it is caught by its bytes.
    static func webArtistImages(artist: String) async -> [WebArtistImage] {
        var components = URLComponents(string: "https://api.deezer.com/search/artist")
        components?.queryItems = [URLQueryItem(name: "q", value: artist), URLQueryItem(name: "limit", value: "25")]
        guard let url = components?.url else { return [] }
        let wanted = artistMatchKey(artist)
        do {
            let (data, _) = try await fetch(url)
            let results = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]] ?? []
            // The empty-hash silhouette is dropped by its URL here, before `prefix(6)`, so it takes no
            // slot and costs no download; only the real-hash silhouettes need the byte comparison.
            let matches: [(picture: String, albums: Int, fans: Int)] = results.compactMap { result in
                guard (result["name"] as? String).map(artistMatchKey) == wanted,
                      let picture = result["picture_xl"] as? String, !picture.contains("/artist//") else { return nil }
                return (picture, result["nb_album"] as? Int ?? 0, result["nb_fan"] as? Int ?? 0)
            }
            let candidates = Array(matches.prefix(6))
            guard let first = candidates.first.flatMap({ URL(string: $0.picture) }) else { return [] }
            // The silhouette at the same size: a picture URL with its hash emptied.
            let hash = first.deletingLastPathComponent().lastPathComponent
            let silhouetteURL = URL(string: first.absoluteString.replacingOccurrences(of: "/\(hash)/", with: "//")) ?? first
            async let placeholder = try? await fetch(silhouetteURL)
            let pictures = await withTaskGroup(of: (Int, Data?).self) { group in
                for (index, candidate) in candidates.enumerated() {
                    group.addTask {
                        guard let url = URL(string: candidate.picture) else { return (index, nil) }
                        return (index, try? await fetch(url).0)
                    }
                }
                return await group.reduce(into: [Int: Data]()) { $0[$1.0] = $1.1 }
            }
            // Without a valid silhouette to compare against, no picture can be told apart from one: fail the lookup.
            guard case let (silhouette, response)? = await placeholder,
                  (response as? HTTPURLResponse)?.statusCode == 200, NSImage(data: silhouette) != nil else { return [] }
            return candidates.enumerated().compactMap { index, candidate in
                guard let picture = pictures[index], picture != silhouette, NSImage(data: picture) != nil else { return nil }
                return WebArtistImage(data: picture, albums: candidate.albums, fans: candidate.fans)
            }
        } catch {
            NSLog("LibraryArtwork: Failed to load web artist images: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return []
        }
    }

    /// An artist name folded for matching: lowercased, accents dropped, letters and digits only.
    static func artistMatchKey(_ name: String) -> String {
        String(name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
    }

    /// TMDb's movie search for `title`, built from query items so a "&" stays inside the title.
    static func tmdbMovieSearchURL(title: String, year: Int?) -> URL? {
        var components = URLComponents(string: "https://api.themoviedb.org/3/search/movie")
        components?.queryItems = [URLQueryItem(name: "query", value: title)]
            + (year.map { [URLQueryItem(name: "year", value: String($0))] } ?? [])
        return components?.url
    }

    /// A movie poster from TMDb, for a movie with no art of its own.
    static func moviePoster(title: String, year: Int?) async -> NSImage? {
        // Build search query
        var searchTerm = title
        if let year = year {
            searchTerm += " \(year)"
        }
        
        // Check cache first
        let cacheKey = NSString(string: "tmdb:\(searchTerm)")
        if let cached = LibraryArtwork.cache.object(forKey: cacheKey) {
            return cached
        }
        
        // Use TMDb Search API
        // Note: This uses the public search endpoint which works without authentication for basic queries
        guard let url = tmdbMovieSearchURL(title: title, year: year) else { return nil }

        do {
            var request = URLRequest(url: url)
            // TMDb requires an API key - use the read-only public key for search
            // This is a standard read-only key that allows basic search functionality
            request.setValue("Bearer eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiJlNjUyZmJjMjE3NTcxYTZjNzU4NmYwNzE1MWQ4ZmRjOCIsInN1YiI6IjY1YjUyYTc3MGYyZmJkMDE3YzQ0OGU1OSIsInNjb3BlcyI6WyJhcGlfcmVhZCJdLCJ2ZXJzaW9uIjoxfQ.tWcXq_3A4N4gP4Jz5MJNqVWfHBNZdEbwLZZGpZU9hTw", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            
            let (data, _) = try await fetch(request)
            
            // Parse JSON response
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let firstResult = results.first,
               let posterPath = firstResult["poster_path"] as? String {
                
                // Fetch poster image (w500 is a good size for display)
                let posterUrlString = "https://image.tmdb.org/t/p/w500\(posterPath)"
                
                if let posterUrl = URL(string: posterUrlString) {
                    let (imageData, _) = try await fetch(posterUrl)
                    if let image = NSImage(data: imageData) {
                        // Cache the result
                        LibraryArtwork.cache.setObject(image, forKey: cacheKey)
                        NSLog("LibraryArtwork: Loaded TMDb poster for: %@", title)
                        return image
                    }
                }
            }
        } catch {
            NSLog("LibraryArtwork: Failed to load TMDb poster: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
        }
        
        return nil
    }

    private static func serverImage(cacheKey: String, url: URL?) async -> NSImage? {
        await serverImage(cacheKey: cacheKey, request: url.map { URLRequest(url: $0) })
    }

    private static func serverImage(cacheKey: String, request: URLRequest?) async -> NSImage? {
        await cached(cacheKey) {
            guard let request, let (data, response) = try? await fetch(request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return NSImage(data: data)
        }
    }
}
