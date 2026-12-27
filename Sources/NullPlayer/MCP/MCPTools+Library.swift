import AppKit
import NullPlayerCore

/// search, browse, play, radio — over the CLI's `SourceQueries` and `CLISourceResolver`, so every
/// source's lookup rules (library selection, connectivity waits, name matching) live in one place.
extension MCPTools {
    static var library: [MCPTool] { [search, browse, play, radio] }

    static let sources = ["local", "plex", "subsonic", "jellyfin", "emby", "radio"]
    static let sourceSynonyms = ["navidrome": "subsonic", "library": "local", "files": "local", "stations": "radio"]
    static let kinds = ["artist", "album", "track", "playlist", "station"]

    static func describe(_ error: SourceQueryError) -> String {
        switch error {
        case .unsupported(let source): return "\(source) has no such list. Sources: \(sources.joined(separator: ", "))."
        case .artistRequired(let source): return "Pass artist: \(source) lists albums and tracks per artist."
        case .artistNotFound(let artist, let server): return "No artist \"\(artist)\" on \(server). Try search {query:\"\(artist)\"}."
        }
    }

    static func sourceArg(_ args: MCPArgs) throws -> String? {
        try args.choice("source", sources, synonyms: sourceSynonyms)
    }

    // MARK: - Finding things

    struct Hit {
        let label: String
        let target: MCPRefTarget
        let score: Double
    }

    /// What a search asks for: the words, an optional kind, and an optional artist the rows must be by.
    struct Scope {
        let query: String
        let kind: String?
        let artist: String?
        /// Leave each server on the library the app has selected, in the search and in what its rows play.
        let keepsLibrary: Bool

        func wants(_ kind: String) -> Bool { self.kind == nil || self.kind == kind }

        /// Whether a row's artist is the one asked for (or no artist was asked for).
        func by(_ name: String?) -> Bool { artist.map { MCPMatch.score($0, name ?? "") >= 0.75 } ?? true }
    }

    static let perKind = 25

    /// The score from which a name is what was asked for. A hit below it plays only when picked from a list.
    static let closeMatch = 0.6

    /// Ranked hits for a query over one source, or every connected one. A source that fails is
    /// skipped and named in `notes` rather than failing the search. The sources are independent, so
    /// they search at once; their rows are merged in source order before ranking.
    @MainActor
    static func hits(_ query: String, source: String?, kind: String?,
                     artist: String? = nil, keepsLibrary: Bool = false) async -> (hits: [Hit], notes: [String]) {
        let searched: [String]
        if let source { searched = [source] } else { searched = await SourceQueries.sourceStatuses().filter(\.connected).map(\.name) }
        let scope = Scope(query: query, kind: kind, artist: artist, keepsLibrary: keepsLibrary)
        let results = await withTaskGroup(of: (Int, (hits: [Hit], note: String?)).self) { group in
            for (index, src) in searched.enumerated() {
                group.addTask { @MainActor in (index, await sourceHits(src, scope)) }
            }
            var byIndex = [(hits: [Hit], note: String?)](repeating: ([], nil), count: searched.count)
            for await (index, result) in group { byIndex[index] = result }
            return byIndex
        }
        // Stable on ties, so an artist outranks its own album and tracks at the same score.
        let merged = results.flatMap(\.hits)
        let ranked = merged.enumerated().sorted { ($0.element.score, -$0.offset) > ($1.element.score, -$1.offset) }.map(\.element)
        return (ranked, results.compactMap(\.note))
    }

    /// One source's rows for a search. Rows found before a failure are kept; the failure is the note.
    @MainActor
    static func sourceHits(_ src: String, _ scope: Scope) async -> (hits: [Hit], note: String?) {
        if src == "radio" {
            // Stations have no artist, so an artist filter leaves them out.
            guard scope.wants("station"), scope.artist == nil else { return ([], nil) }
            let stations = RadioManager.shared.searchStations(query: scope.query).prefix(perKind).map {
                Hit(label: "station · \($0.name)", target: .station($0), score: MCPMatch.score(scope.query, $0.name))
            }
            return (stations, nil)
        }
        var found: [Hit] = []
        do {
            try await CLISourceResolver.checkConnectivity(source: src)
            try CLISourceResolver.ensureMusicLibrarySelected(source: src, keepingSelection: scope.keepsLibrary)
            if scope.wants("artist"), scope.artist == nil { found += try await artistHits(src, scope) }
            if scope.wants("album") { found += try await albumHits(src, scope) }
            if scope.wants("track") { found += try await trackHits(src, scope) }
            if scope.wants("playlist"), scope.artist == nil, src != "local" { found += try await playlistHits(src, scope) }
        } catch {
            return (found, "\(src): \(error.localizedDescription.redactingSensitiveURLQueryItems)")
        }
        return (found, nil)
    }

    /// The names close to the query, each with its score. Not on the main thread: comparing a large library's
    /// artists takes tens of milliseconds, and the phone remote searches while someone types.
    private static func closeNames(_ names: [String], to query: String) async -> [(name: String, score: Double)] {
        names.map { ($0, MCPMatch.score(query, $0)) }.filter { $0.1 >= closeMatch }
    }

    @MainActor
    private static func artistHits(_ src: String, _ scope: Scope) async throws -> [Hit] {
        await closeNames(try await SourceQueries.artists(source: src), to: scope.query)
            .sorted { $0.score > $1.score }.prefix(perKind)
            .map { Hit(label: "artist · \($0.name) (\(src))",
                       target: .resolve(CLIOptions(source: src, artist: $0.name, keepsLibrary: scope.keepsLibrary)), score: $0.score) }
    }

    @MainActor
    private static func albumHits(_ src: String, _ scope: Scope) async throws -> [Hit] {
        try await SourceQueries.searchAlbums(source: src, query: scope.query)
            // A server finds an album through its artist; some hub rows carry no title. The artist filter
            // comes before the cap, so an eligible album is not cut off by ineligible ones ahead of it.
            .filter { !$0.title.isEmpty && (src == "local" || $0.artist != nil) && scope.by($0.artist) }
            .prefix(perKind)
            .map { album in
                let by = album.artist.map { " – \($0)" } ?? ""
                let year = album.year.map { " \($0)" } ?? ""
                let score = max(MCPMatch.score(scope.query, album.title), MCPMatch.score(scope.query, "\(album.artist ?? "") \(album.title)"))
                return Hit(label: "album · \(album.title)\(by)\(year) (\(src))",
                           target: .resolve(CLIOptions(source: src, artist: album.artist, album: album.title,
                                                       keepsLibrary: scope.keepsLibrary)), score: score)
            }
    }

    @MainActor
    private static func trackHits(_ src: String, _ scope: Scope) async throws -> [Hit] {
        var found = try await SourceQueries.searchTracks(source: src, query: scope.query).filter { scope.by($0.artist) }
        if let artist = scope.artist {
            // A server's search hub caps and trims its rows, so add the artist's own
            // tracks; the hub still finds tracks filed under another album artist.
            // The server's own id: `Track.id` is new on every fetch, a Subsonic URL salted.
            func key(_ t: Track) -> String { t.plexRatingKey ?? t.subsonicId ?? t.jellyfinId ?? t.embyId ?? t.url.absoluteString }
            let seen = Set(found.map(key))
            // Best-effort: a hub hit stands even when the artist's own tracks cannot be fetched.
            if let extra = try? await SourceQueries.tracks(source: src, artist: knownArtist(artist, source: src), album: nil) {
                found += extra.filter { !seen.contains(key($0))
                    && ($0.title.localizedCaseInsensitiveContains(scope.query) || MCPMatch.score(scope.query, $0.title) >= 0.75) }
            }
        } else {
            found = Array(found.prefix(perKind))
        }
        return found.map { track in
            let score = max(MCPMatch.score(scope.query, track.title), MCPMatch.score(scope.query, "\(track.artist ?? "") \(track.title)"))
            return Hit(label: "track · \(MCPText.trackRow(track)) (\(src))", target: .tracks([track]), score: score - 0.01)
        }
    }

    @MainActor
    private static func playlistHits(_ src: String, _ scope: Scope) async throws -> [Hit] {
        await closeNames(try await SourceQueries.playlists(source: src), to: scope.query)
            .map { Hit(label: "playlist · \($0.name) (\(src))", target: .resolve(CLIOptions(source: src, playlist: $0.name)), score: $0.score) }
    }

    // MARK: - Tools

    static let search = MCPTool(
        name: "search",
        description: "Find artists, albums, tracks, playlists or stations. A song by an artist: put the artist in artist. Example: search {query:\"limelight\", artist:\"rush\"}",
        params: [
            .init(name: "query", kind: .string, description: "Words to look for", required: true),
            .init(name: "source", kind: .string, description: "Only this source (default: all connected)", choices: sources),
            .init(name: "kind", kind: .string, description: "Only this kind", choices: kinds),
            .init(name: "artist", kind: .string, description: "Only albums and tracks by this artist; finds every copy of a song"),
            .init(name: "offset", kind: .number, description: "First row"),
            .init(name: "limit", kind: .number, description: "Rows, default 10, max 50"),
        ],
        readOnly: true
    ) { args in
        let query = try args.required("query", hint: "the words to look for")
        let kind = try args.choice("kind", kinds, synonyms: ["song": "track", "songs": "track", "band": "artist", "record": "album"])
        let (found, notes) = await hits(query, source: try sourceArg(args), kind: kind, artist: args.string("artist"))
        let list = try MCPRefs.list(found.map { ($0.label, $0.target) }, args: args, empty: "Nothing found for \"\(query)\".")
        return ([list] + notes.map { "(skipped \($0))" }).joined(separator: "\n")
    }

    static let browseKinds = ["sources", "artists", "albums", "tracks", "playlists", "genres", "stations", "libraries"]
        + historyKinds + indexKinds

    static let browse = MCPTool(
        name: "browse",
        description: "List sources, artists, albums, tracks, playlists, stations; taste: play history; collection, unplayed: what you own. Example: browse {kind:\"taste\"}",
        params: [
            .init(name: "kind", kind: .string, description: "Default: sources, or artists when a source is given. taste, top, recent, forgotten: play history. collection, unplayed, missing (names): every enabled library",
                  choices: browseKinds),
            .init(name: "period", kind: .string, description: "For top and recent: week, month (default), year, all",
                  choices: Array(periods.keys).sorted()),
            .init(name: "source", kind: .string, description: "Default local", choices: sources),
            .init(name: "artist", kind: .string, description: "Narrow albums or tracks to an artist"),
            .init(name: "album", kind: .string, description: "Narrow tracks to an album"),
            .init(name: "genre", kind: .string, description: "For unplayed: only this genre"),
            .init(name: "decade", kind: .string, description: "For unplayed: only this decade, e.g. 1970s"),
            .init(name: "names", kind: .string, description: "For missing: artists to check, comma-separated"),
            .init(name: "library", kind: .string, description: "Select this server library first"),
            .init(name: "offset", kind: .number, description: "First row"),
            .init(name: "limit", kind: .number, description: "Rows, default 10, max 50"),
        ]
        // Not read-only: `library` selects a server library, which the app keeps.
    ) { args in
        let source = try sourceArg(args)
        let kind = try args.choice("kind", browseKinds,
                                   synonyms: ["artist": "artists", "album": "albums", "track": "tracks", "songs": "tracks",
                                              "playlist": "playlists", "genre": "genres", "station": "stations", "library": "libraries",
                                              "favorites": "top", "most-played": "top", "history": "recent", "recently-played": "recent",
                                              "neglected": "forgotten", "old-favorites": "forgotten",
                                              "owned": "collection", "overview": "collection", "never-played": "unplayed",
                                              "unheard": "unplayed", "unplayed-albums": "unplayed",
                                              "lacking": "missing", "not-owned": "missing", "check": "missing"])
            ?? (source == nil ? "sources" : source == "radio" ? "stations" : "artists")
        var src = source ?? "local"
        if source == nil, ["albums", "tracks"].contains(kind), let artist = args.string("artist") {
            // No source named: the first connected one that has the artist, local first.
            for name in await SourceQueries.sourceStatuses().filter(\.connected).map(\.name) where name != "radio" {
                if (try? await knownArtist(artist, source: name)) != nil { src = name; break }
            }
        }
        var rows: [(label: String, target: MCPRefTarget)] = []
        switch kind {
        case "taste":
            return try await tasteSummary()
        case "collection":
            return try await collectionText()
        case "missing":
            return try await missingText(args)
        case "unplayed":
            rows = try await unplayedRows(args)
            if rows.isEmpty {
                return try MCPRefs.list(rows, args: args, empty: "No unplayed albums match. Drop genre, decade or artist.")
            }
        case _ where historyKinds.contains(kind):
            let period = try args.choice("period", Array(periods.keys), synonyms: ["7d": "week", "30d": "month", "ever": "all", "all-time": "all"]) ?? "month"
            rows = try historyRows(kind, period: period)
            if rows.isEmpty {
                return try MCPRefs.list(rows, args: args, empty: "No plays in that period. Try period:\"all\".")
            }
        case "sources":
            rows = await SourceQueries.sourceStatuses().map { ("\($0.name) · \($0.detail)\($0.connected ? "" : " (not set up)")", .info) }
        case "stations":
            rows = RadioManager.shared.stations(inFolder: .allStations).map { ($0.name, .station($0)) }
        case "genres":
            // The genre list is the local library's. Naming a server must not return local rows as its own.
            guard src == "local" else {
                throw MCPToolError("Genre lists are for the local library. On \(src), use radio {mode:\"genre\", seed:\"name\", source:\"\(src)\"}.")
            }
            rows = SourceQueries.genres().map { ($0, .resolve(CLIOptions(source: "local", genre: $0))) }
        default:
            try await CLISourceResolver.checkConnectivity(source: src)
            if let name = args.string("library") {
                try await CLISourceResolver.applyLibrary(source: src, name: name)
            } else if ["artists", "albums", "tracks"].contains(kind) {
                try CLISourceResolver.ensureMusicLibrarySelected(source: src)
            }
            switch kind {
            case "libraries":
                rows = try SourceQueries.libraries(source: src).map { ("\($0.name)\($0.current ? " ✓" : "")", .info) }
            case "playlists":
                rows = try await SourceQueries.playlists(source: src).map { ($0, .resolve(CLIOptions(source: src, playlist: $0))) }
            case "artists":
                rows = try await SourceQueries.artists(source: src).map { ($0, .resolve(CLIOptions(source: src, artist: $0))) }
            case "albums":
                let artist = try await knownArtist(args.string("artist"), source: src)
                rows = try await SourceQueries.albums(source: src, artist: artist)
                    .map { ($0, .resolve(CLIOptions(source: src, artist: artist, album: $0))) }
            default:
                let artist = try await knownArtist(args.string("artist"), source: src)
                rows = try await SourceQueries.tracks(source: src, artist: artist, album: args.string("album"))
                    .map { (MCPText.trackRow($0), .tracks([$0])) }
            }
        }
        return try MCPRefs.list(rows, args: args, empty: "No \(kind) in \(src).")
    }

    /// The source's own spelling of an artist the model typed loosely, or an error with near names.
    @MainActor
    static func knownArtist(_ typed: String?, source: String) async throws -> String? {
        guard let typed else { return nil }
        let names = try await SourceQueries.artists(source: source)
        if let index = MCPMatch.best(typed, in: names) { return names[index] }
        let near = MCPMatch.suggestions(typed, in: names)
        throw MCPToolError("No artist \"\(typed)\" in \(source)." + (near.isEmpty ? "" : " Did you mean: \(near.joined(separator: ", "))?"))
    }

    static let modes = ["now": TrackVerb.play, "next": .playNext, "queue": .addToQueue, "replace": .playAndReplaceQueue]

    static let play = MCPTool(
        name: "play",
        description: "Play by name, link or file path; a movie or episode on a TV (to); or rows of the last list (ref \"1-5\", \"all\"). Example: play {query:\"Aphex Twin\"}",
        params: [
            .init(name: "query", kind: .string, description: "Artist, album, song, playlist, station, movie or episode title, URL or path"),
            .init(name: "ref", kind: .string, description: "Rows from the last search or browse: 2, \"1-5\", \"1,3\", \"all\""),
            .init(name: "source", kind: .string, description: "Only this source", choices: sources),
            .init(name: "kind", kind: .string, description: "Only this kind; movie and episode play on a TV", choices: kinds + videoKinds),
            .init(name: "show", kind: .string, description: "The TV show, with kind episode"),
            .init(name: "to", kind: .string, description: "Speaker or TV to play on (a video needs one)"),
            .init(name: "mode", kind: .string, description: "now (default), next, queue (add at end), replace (whole queue)",
                  choices: ["now", "next", "queue", "replace"]),
            .init(name: "shuffle", kind: .boolean, description: "Turn shuffle on first"),
        ],
        destructive: true
    ) { args in
        let mode = try args.choice("mode", ["now", "next", "queue", "replace"],
                                   synonyms: ["add": "queue", "append": "queue", "later": "queue", "play-next": "next"]) ?? "now"
        let verb = modes[mode]!
        let kind = try args.choice("kind", kinds + videoKinds,
                                   synonyms: ["song": "track", "band": "artist", "record": "album", "film": "movie", "tv": "episode"])
        // A queue-only mode cannot route or cast: those act on what is playing now, not on the queue.
        if !verb.startsPlayback {
            if args.string("to") != nil {
                throw MCPToolError("mode \(mode) only queues, so there is nothing to route yet. Use mode now or replace with to.")
            }
            if let kind, videoKinds.contains(kind) {
                throw MCPToolError("A \(kind) starts at once on a TV. Use mode now with to.")
            }
        }
        if let kind, videoKinds.contains(kind) { return try await playVideo(args, kind: kind) }
        let picked: (label: String, target: MCPRefTarget)
        if args.raw["ref"] == nil, let query = args.string("query"), let url = link(query) {
            if url.isFileURL, LocalFileDiscovery.isSupportedVideoFile(url), let to = args.string("to") {
                // A local movie for a TV is cast as it is: there is no queue for `to` to route.
                try requireFile(url)
                return try await castVideo(.localFile(url, title: url.deletingPathExtension().lastPathComponent), to: to)
            }
            picked = try linkTarget(url)
        } else {
            picked = try await resolvePlay(args, kind: kind)
        }
        // Check the device before playback starts, so a bad name changes nothing.
        if let to = args.string("to") { _ = try await destination(to) }
        if try args.bool("shuffle") == true { engine.shuffleEnabled = true }
        return try await routed(args, try await perform(picked.target, label: picked.label, verb: verb))
    }

    /// What `play` starts when the query is not a link: the rows of the last list, or the best
    /// match for a name.
    @MainActor
    static func resolvePlay(_ args: MCPArgs, kind: String?) async throws -> (label: String, target: MCPRefTarget) {
        // A model that sends [1,2,3] despite the schema means "1,2,3".
        let refs = (args.raw["ref"] as? [Any]).map { $0.map { "\($0)" }.joined(separator: ",") } ?? args.string("ref")
        if let refs {
            let rows = try MCPRefs.targets(refs)
            guard rows.count > 1 else { return rows[0] }
            var tracks: [Track] = []
            for row in rows { tracks += try await MCPTools.tracks(of: row.target, label: row.label) }
            return ("\(rows.count) rows", .tracks(tracks))
        }
        let query = try args.required("query", hint: "what to play, e.g. an artist or album name. Or pass ref from search.")
        let (found, notes) = await hits(query, source: try sourceArg(args), kind: kind)
        guard let top = found.first, top.score >= closeMatch else {
            let near = found.filter { $0.score >= 0.4 }.prefix(5).map(\.label)
            throw MCPToolError("Nothing close to \"\(query)\"." + (near.isEmpty ? "" : " Closest: \(near.joined(separator: "; ")).")
                               + notes.map { " (skipped \($0))" }.joined())
        }
        return (top.label, top.target)
    }

    static let videoKinds = ["movie", "episode"]

    /// Sends what `play` just started to `to`, when the model named a device: route's own work. The
    /// device was checked before playback, so a failure here is a partial outcome, reported as one.
    @MainActor
    static func routed(_ args: MCPArgs, _ reply: String) async throws -> String {
        guard let to = args.string("to") else { return reply }
        do {
            return reply.components(separatedBy: "\n").first! + "\n" + (try await route.run(MCPArgs(["to": to])))
        } catch {
            let why = (error as? MCPToolError)?.message ?? error.localizedDescription
            return reply + "\nPlayback started here, but routing to \(to) failed: \(why)"
        }
    }

    /// A URL or path passed as the query, or nil for a name.
    static func link(_ text: String) -> URL? {
        if text.hasPrefix("/") || text.hasPrefix("~/") { return URL(fileURLWithPath: (text as NSString).expandingTildeInPath) }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "file" { return url }
        return ["http", "https"].contains(scheme) && url.host != nil ? url : nil
    }

    /// What a URL or file plays: a stream, or the tracks of a file or playlist.
    @MainActor
    static func linkTarget(_ url: URL) throws -> (label: String, target: MCPRefTarget) {
        let label = url.isFileURL ? url.lastPathComponent : (url.host ?? "") + url.path
        if let host = url.host?.lowercased(), host.hasSuffix("youtube.com") || host == "youtu.be" {
            throw MCPToolError("A YouTube link is not streamed: download it in the Library's YouTube section, then play it by name.")
        }
        guard url.isFileURL else {
            return (label, .tracks([Track(url: url, title: label, contentType: detectContentType(for: url).contentType)]))
        }
        try requireFile(url)
        let tracks = PlaylistDrop.openedTracks([url])
        guard !tracks.isEmpty else { throw MCPToolError("\(label) is not something NullPlayer plays.") }
        return (label, .tracks(tracks))
    }

    static func requireFile(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw MCPToolError("No file at \(url.path).") }
    }

    /// A movie or episode from the first connected source that has it, cast to `to`.
    @MainActor
    static func playVideo(_ args: MCPArgs, kind: String) async throws -> String {
        let title = try args.required("query", hint: "the \(kind)'s title")
        guard let to = args.string("to") else { throw MCPToolError("A \(kind) plays on a TV: pass to, a TV from devices {}.") }
        let show = kind == "episode" ? try args.required("show", hint: "the TV show the episode is in") : nil
        let videoSources = ["plex", "jellyfin", "emby"]  // the movie and show libraries the resolver reads
        var searched = try sourceArg(args).map { [$0] } ?? []
        if searched.isEmpty {
            searched = await SourceQueries.sourceStatuses().filter(\.connected).map(\.name).filter(videoSources.contains)
        }
        var notes: [String] = []
        for source in searched {
            var opts = CLIOptions(source: source)
            if kind == "movie" { opts.movie = title } else { opts.episode = title; opts.show = show }
            let item: CLIVideoItem
            do {
                guard case .video(let found) = try await CLISourceResolver.resolve(opts) else { continue }
                item = found
            } catch {
                notes.append("\(source): \(error.localizedDescription.redactingSensitiveURLQueryItems)")
                continue
            }
            return try await castVideo(item, to: to)  // a cast failure is the answer, not a reason to try the next source
        }
        guard !searched.isEmpty else { throw MCPToolError("No Plex, Jellyfin or Emby server is connected.") }
        throw MCPToolError("No \(kind) \"\(title)\" found." + notes.map { " (\($0))" }.joined())
    }

    @MainActor
    static func castVideo(_ item: CLIVideoItem, to: String) async throws -> String {
        guard case .cast(let device) = try await target(named: to).target, device.supportsVideo, device.type != .sonos else {
            throw MCPToolError("\(to) cannot show video. Pick a Chromecast or DLNA TV from devices {}.")
        }
        try await item.cast(to: device)
        await settle { CastManager.shared.isCasting }
        return "Casting \(item.displayTitle) to \(device.name)"
    }

    /// The tracks a row stands for; a station or a device is not tracks.
    @MainActor
    static func tracks(of target: MCPRefTarget, label: String) async throws -> [Track] {
        switch target {
        case .tracks(let list): return list
        case .query(let query, let kind, let artist):
            guard let top = await hits(query, source: nil, kind: kind, artist: artist).hits.first, top.score >= closeMatch else {
                throw MCPToolError("\(label) is not in any connected source.")
            }
            return try await tracks(of: top.target, label: top.label)
        case .resolve(let opts):
            guard case .tracks(let list) = try await CLISourceResolver.resolve(opts) else {
                throw MCPToolError("\(label) is not music to queue.")
            }
            return list
        default:
            throw MCPToolError("\(label) is not tracks; play it on its own.")
        }
    }

    @MainActor
    static func perform(_ target: MCPRefTarget, label: String, verb: TrackVerb) async throws -> String {
        if case .station(let station) = target {
            guard verb.startsPlayback else {
                throw MCPToolError("\(station.name) is a station and starts at once; use mode now or replace.")
            }
            RadioManager.shared.play(station: station)
            await settle { engine.state == .playing }
            return "Playing station \(station.name)\n" + statusLine()
        }
        // Claimed before the tracks resolve, as `TrackVerb.run` does: a later play supersedes this one, and this
        // one, resolving late, cannot supersede a play that started after it.
        let epoch = verb.startsPlayback ? TrackVerb.supersedePendingPlays() : nil
        let tracks = try await self.tracks(of: target, label: label)
        if let epoch, !TrackVerb.isCurrentPlay(epoch) { throw MCPToolError("\(label) was superseded by a later play.") }
        guard !tracks.isEmpty else { throw MCPToolError("\(label) has no tracks.") }
        // `loadTracks` leaves out files that are gone, and with none left would put an empty queue in this one's place.
        if verb == .playAndReplaceQueue, !tracks.contains(where: AudioEngine.isLoadable) {
            throw MCPToolError("\(label) was not found: its files are missing. The queue is as it was.")
        }
        let before = engine.currentTrack?.id
        verb.perform(tracks)
        if verb.startsPlayback { await settle { engine.state == .playing && engine.currentTrack?.id != before } }
        let count = tracks.count == 1 ? "" : " (\(tracks.count) tracks)"
        return "\(verb.title): \(label)\(count)\n" + statusLine()
    }

    static let radioModes = ["library", "genre", "decade", "artist", "album", "track", "hits", "deep-cuts", "rating", "favorites"]

    static let radio = MCPTool(
        name: "radio",
        description: "Shuffled library mix replacing the queue (finite, not endless). Seed: genre, decade, artist, album or track. Example: radio {mode:\"artist\", seed:\"Björk\"}",
        params: [
            .init(name: "mode", kind: .string, description: "hits and deep-cuts are Plex only; favorites Jellyfin/Emby",
                  choices: radioModes, required: true),
            .init(name: "seed", kind: .string, description: "Genre, decade (\"1970\" or \"70s\"), artist, album or track"),
            .init(name: "source", kind: .string, description: "Default local", choices: Array(sources.dropLast())),
        ],
        destructive: true
    ) { args in
        guard let mode = try args.choice("mode", radioModes, synonyms: ["deepcuts": "deep-cuts", "favourites": "favorites",
                                                                         "song": "track", "year": "decade", "era": "decade"]) else {
            throw MCPToolError("Pass mode: \(radioModes.joined(separator: ", ")).")
        }
        let source = try sourceArg(args) ?? "local"
        var opts = CLIOptions(source: source)
        opts.radio = mode
        let seed = args.string("seed")
        func needSeed(_ what: String) throws -> String {
            guard let seed else { throw MCPToolError("radio \(mode) needs seed: \(what).") }
            return seed
        }
        switch mode {
        case "genre": opts.genre = try needSeed("a genre name")
        case "decade": opts.decade = try decadeStart(try needSeed("a decade like 1990 or 90s"))
        case "artist": opts.artist = try await knownArtist(try needSeed("an artist name"), source: source)
        case "track": opts.track = try needSeed("a track title")
        case "album":
            let text = try needSeed("an album title")
            guard let album = try await SourceQueries.searchAlbums(source: source, query: text)
                .max(by: { MCPMatch.score(text, $0.title) < MCPMatch.score(text, $1.title) }) else {
                throw MCPToolError("No album like \"\(text)\" in \(source).")
            }
            opts.artist = album.artist
            opts.album = album.title
        default: break
        }
        return try await perform(.resolve(opts), label: "\(mode) radio\(seed.map { " · \($0)" } ?? "")", verb: .playAndReplaceQueue)
    }

    /// "1970", "1970s", "70s", "70" → 1970; "00s" → 2000.
    static func decadeStart(_ text: String) throws -> Int {
        let digits = text.filter(\.isNumber)
        guard let value = Int(digits) else { throw MCPToolError("seed must be a decade like 1990 or 90s, got \"\(text)\"") }
        let year = digits.count <= 2 ? (value < 30 ? 2000 + value : 1900 + value) : value
        let start = year - year % 10
        // The radio resolver computes start + 9; a decade whose end does not fit an Int would trap there.
        guard start <= Int.max - 9 else {
            throw MCPToolError("seed must be a decade like 1990 or 90s, got \"\(text)\"")
        }
        return start
    }
}
