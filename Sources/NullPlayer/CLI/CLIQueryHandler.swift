import Foundation
import NullPlayerCore

struct CLIQueryHandler {

    static func handle(_ opts: CLIOptions) async throws {
        if opts.listSources {
            try await listSources(json: opts.json)
            return
        }
        if opts.listLibraries {
            let source = opts.source ?? "local"
            try await CLISourceResolver.checkConnectivity(source: source)
            listLibraries(source: source, json: opts.json)
            return
        }
        if opts.listEQ {
            listEQ(json: opts.json)
            return
        }
        if opts.listOutputs {
            listOutputs(json: opts.json)
            return
        }
        if opts.listDevices {
            try await listDevices(castType: opts.castType, json: opts.json)
            return
        }
        if opts.listStations {
            listStations(folder: opts.folder, genre: opts.genre,
                        channel: opts.channel, region: opts.region,
                        search: opts.search, json: opts.json)
            return
        }

        // Search query (--search without playback flags, or --search-albums → print results and exit)
        if opts.isSearchQuery || opts.searchAlbums != nil {
            let source = opts.source ?? "local"
            try await CLISourceResolver.checkConnectivity(source: source)
            // Server search is scoped to the selected library, so honor --library (or
            // fall back to a music library) — otherwise search runs against whatever
            // non-music section was last selected and returns nothing.
            if let libraryName = opts.library {
                try await CLISourceResolver.applyLibrary(source: source, name: libraryName)
            } else {
                try CLISourceResolver.ensureMusicLibrarySelected(source: source)
            }
            if let query = opts.searchAlbums {
                try await searchAlbumsAndPrint(source: source, query: query, json: opts.json)
            } else {
                try await searchAndPrint(source: source, query: opts.search!, json: opts.json)
            }
            return
        }

        if opts.listQueue {
            try await listQueue(opts)
            return
        }

        // Source-dependent queries
        let source = opts.source ?? "local"
        try await CLISourceResolver.checkConnectivity(source: source)
        if let libraryName = opts.library {
            try await CLISourceResolver.applyLibrary(source: source, name: libraryName)
        } else if opts.listArtists || opts.listAlbums || opts.listTracks {
            // These queries are music-only; make sure a music library is selected
            // (or surface a clear "specify --library" message) instead of returning empty.
            try CLISourceResolver.ensureMusicLibrarySelected(source: source)
        }

        if opts.listArtists {
            try await listArtists(source: source, json: opts.json)
        } else if opts.listAlbums {
            try await listAlbums(source: source, artist: opts.artist, json: opts.json)
        } else if opts.listTracks {
            try await listTracks(source: source, artist: opts.artist, album: opts.album, json: opts.json)
        } else if opts.listGenres {
            listGenres(json: opts.json)
        } else if opts.listPlaylists {
            try await listPlaylists(source: source, json: opts.json)
        }
    }

    // MARK: - Source-Independent Queries

    private static func listSources(json: Bool) async throws {
        let sources = await SourceQueries.sourceStatuses()
        if json {
            CLIDisplay.printJSON(sources)
        } else {
            CLIDisplay.printTable(
                headers: ["Source", "Status", "Detail"],
                rows: sources.map { [$0.name, $0.connected ? "Connected" : "Not configured", $0.detail] }
            )
        }
    }

    private static func listLibraries(source: String, json: Bool) {
        let libs: [(name: String, current: Bool)]
        do { libs = try SourceQueries.libraries(source: source) } catch {
            try? report(error, flag: "--list-libraries")  // only ever a SourceQueryError
            return
        }
        if json {
            CLIDisplay.printJSON(libs.map { ["name": $0.name, "current": $0.current ? "true" : "false"] })
        } else {
            CLIDisplay.printTable(
                headers: [source == "subsonic" ? "Folder" : "Library", "Current"],
                rows: libs.map { [$0.name, $0.current ? "*" : ""] }
            )
        }
    }

    private static func listEQ(json: Bool) {
        let names = EQPreset.allPresets.map { $0.name }
        if json {
            CLIDisplay.printJSON(names)
        } else {
            print("Available EQ Presets:")
            for name in names {
                print("  \(name)")
            }
        }
    }

    private static func listOutputs(json: Bool) {
        let devices = AudioOutputManager.shared.outputDevices
        if json {
            CLIDisplay.printJSON(devices.map { ["name": $0.name] })
        } else {
            CLIDisplay.printTable(
                headers: ["Name"],
                rows: devices.map { [$0.name] }
            )
        }
    }

    private static func listDevices(castType: String?, json: Bool) async throws {
        CastManager.shared.startDiscovery()

        // Wait for discovery (5s)
        try await Task.sleep(nanoseconds: 5_000_000_000)

        var devices = CastManager.shared.discoveredDevices
        if let typeStr = castType {
            switch typeStr.lowercased() {
            case "sonos": devices = devices.filter { $0.type == .sonos }
            case "chromecast": devices = devices.filter { $0.type == .chromecast }
            case "dlna": devices = devices.filter { $0.type == .dlnaTV }
            default: break
            }
        }

        struct DeviceRow: Encodable {
            let name: String
            let type: String
            let id: String
            let supportsVideo: Bool
            let address: String
            let port: Int
        }

        if json {
            CLIDisplay.printJSON(devices.map {
                DeviceRow(name: $0.name, type: "\($0.type)", id: $0.id,
                          supportsVideo: $0.supportsVideo, address: $0.address, port: $0.port)
            })
        } else {
            CLIDisplay.printTable(
                headers: ["Name", "Type", "ID"],
                rows: devices.map { [$0.name, "\($0.type)", $0.id] }
            )
        }
    }

    private static func listStations(folder: String?, genre: String?,
                                      channel: String?, region: String?,
                                      search: String?, json: Bool) {
        var stations: [RadioStation]

        if let query = search {
            stations = RadioManager.shared.searchStations(query: query)
        } else {
            let folderKind = mapFolderKind(folder: folder, genre: genre, channel: channel, region: region)
            stations = RadioManager.shared.stations(inFolder: folderKind)
        }

        if json {
            CLIDisplay.printJSON(stations.map { ["name": $0.name, "url": $0.url.absoluteString] })
        } else {
            CLIDisplay.printTable(
                headers: ["Station", "URL"],
                rows: stations.map { [$0.name, $0.url.absoluteString] }
            )
        }
    }

    private static func mapFolderKind(folder: String?, genre: String?, channel: String?, region: String?) -> RadioFolderKind {
        guard let folder else { return .allStations }
        switch folder {
        case "all": return .allStations
        case "favorites": return .favorites
        case "top-rated": return .topRated
        case "unrated": return .unrated
        case "recent": return .recentlyPlayed
        case "channels": return .byChannel
        case "genres": return .byGenre
        case "regions": return .byRegion
        case "genre":
            if let name = genre { return .genre(name) }
            return .byGenre
        case "channel":
            if let name = channel { return .channel(name) }
            return .byChannel
        case "region":
            if let name = region { return .region(name) }
            return .byRegion
        default:
            return .allStations
        }
    }

    // MARK: - Source-Dependent Queries

    private static func listArtists(source: String, json: Bool) async throws {
        do { printNames(try await SourceQueries.artists(source: source), noun: "artist", json: json) }
        catch { try report(error, flag: "--list-artists") }
    }

    private static func listAlbums(source: String, artist: String?, json: Bool) async throws {
        do { printNames(try await SourceQueries.albums(source: source, artist: artist), noun: "album", json: json) }
        catch { try report(error, flag: "--list-albums") }
    }

    /// Resolves `--radio` exactly as playback would and prints the queue instead of playing it.
    private static func listQueue(_ opts: CLIOptions) async throws {
        guard opts.radio != nil else {
            throw CLISourceError.missingRequiredArg("--list-queue", "--radio <mode>")
        }
        guard case .tracks(let tracks) = try await CLISourceResolver.resolve(opts) else {
            throw CLISourceError.noTracksFound("for --radio \(opts.radio ?? "")")
        }
        let rows = tracks.map { track -> String in
            let album = track.album.map { " (\($0))" } ?? ""
            return "\(track.artist ?? "Unknown") - \(track.title)\(album)"
        }
        if opts.json { CLIDisplay.printJSON(rows) }
        else {
            for (index, row) in rows.enumerated() { print("\(index + 1). \(row)") }
            print("\n\(rows.count) track(s)")
        }
    }

    private static func listTracks(source: String, artist: String?, album: String?, json: Bool) async throws {
        do {
            let tracks = try await SourceQueries.tracks(source: source, artist: artist, album: album)
            printNames(tracks.map { "\($0.artist ?? "Unknown") - \($0.title)" }, noun: "track", json: json)
        } catch { try report(error, flag: "--list-tracks") }
    }

    private static func listGenres(json: Bool) {
        printNames(SourceQueries.genres(), noun: "genre", json: json)
    }

    private static func searchAndPrint(source: String, query: String, json: Bool) async throws {
        if source == "radio" {
            let stations = RadioManager.shared.searchStations(query: query)
            if json {
                CLIDisplay.printJSON(stations.map { ["name": $0.name, "url": $0.url.absoluteString] })
            } else {
                CLIDisplay.printTable(
                    headers: ["Station", "URL"],
                    rows: stations.map { [$0.name, $0.url.absoluteString] }
                )
            }
            return
        }
        do {
            let tracks = try await SourceQueries.searchTracks(source: source, query: query)
            printNames(tracks.map { "\($0.artist ?? "Unknown") - \($0.title)" }, noun: "result", json: json)
        } catch { try report(error, flag: "--search") }
    }

    private static func searchAlbumsAndPrint(source: String, query: String, json: Bool) async throws {
        do {
            let albums = try await SourceQueries.searchAlbums(source: source, query: query)
            printNames(albums.map { album in
                "\(album.artist ?? "Unknown") - \(album.title)" + (album.year.map { " (\($0))" } ?? "")
            }, noun: "album", json: json)
        } catch { try report(error, flag: "--search-albums") }
    }

    private static func listPlaylists(source: String, json: Bool) async throws {
        do { printNames(try await SourceQueries.playlists(source: source), noun: "playlist", json: json) }
        catch { try report(error, flag: "--list-playlists") }
    }

    // MARK: - Output

    /// One name per line and a count, or a JSON array.
    private static func printNames(_ names: [String], noun: String, json: Bool) {
        if json { CLIDisplay.printJSON(names) }
        else {
            for name in names { print(name) }
            print("\n\(names.count) \(noun)(s)")
        }
    }

    /// Prints a `SourceQueryError` in the CLI's words (the query then ends with nothing printed);
    /// rethrows anything else.
    private static func report(_ error: Error, flag: String) throws {
        guard let error = error as? SourceQueryError else { throw error }
        let message: String
        switch error {
        case .unsupported(let source): message = "\(flag) not supported for source '\(source)'"
        case .artistRequired(let source): message = "\(flag) for \(source) requires --artist <name>"
        case .artistNotFound(let artist, let server): message = "Artist '\(artist)' not found on \(server)"
        }
        fputs("Error: \(message)\n", cliStderr)
    }
}
