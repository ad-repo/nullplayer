import AppKit

struct CLIOptions {
    // Mode
    var json = false
    var help = false
    var version = false

    // Source
    var source: String?

    // Content filters
    var artist: String?
    var album: String?
    var track: String?
    var genre: String?
    var decade: Int?
    var playlist: String?
    var search: String?
    var searchAlbums: String?
    var radio: String?
    var station: String?
    var file: String?
    var movie: String?
    var show: String?
    var episode: String?
    var season: Int?
    var number: Int?

    // Query commands
    var listSources = false
    var listLibraries = false
    var listArtists = false
    var listAlbums = false
    var listTracks = false
    var listQueue = false
    var listGenres = false
    var listPlaylists = false
    var listStations = false
    var listDevices = false
    var listOutputs = false
    var listEQ = false

    // Library selection
    var library: String?

    // Radio folder
    var folder: String?
    var channel: String?
    var region: String?

    // Playback
    var shuffle = false
    var repeatAll = false
    var repeatOne = false
    var art = true
    // Album art rendering. Default (both false) auto-detects the terminal's color
    // support and picks color or a monochrome ramp accordingly. The flags force it.
    var artColor = false   // --color-art: force color half-block art
    var artAscii = false   // --ascii-art: force monochrome character ramp
    var verbose = false    // --verbose: keep framework NSLog output (handled in main.swift)
    var volume: Int?

    // Casting
    var cast: String?
    var castType: String?
    var sonosRooms: String?

    // Audio
    var eq: String?
    var output: String?

    // Reference Tuning
    var tuning: String?            // "432" | "440" | "off" | numeric Hz
    var tuningSource: String?      // numeric Hz; default 440
    var tuningOffsetCents: Double? // direct override in cents

    var isQueryMode: Bool {
        listSources || listLibraries || listArtists || listAlbums || listTracks || listQueue ||
        listGenres || listPlaylists || listStations || listDevices ||
        listOutputs || listEQ || isSearchQuery || searchAlbums != nil
    }

    /// --search without playback flags (--artist/--album/--playlist/--radio/--station)
    /// is treated as a query: print results and exit.
    var isSearchQuery: Bool {
        search != nil && artist == nil && album == nil && playlist == nil && radio == nil && station == nil
            && file == nil && movie == nil && episode == nil
    }

    /// Every flag that takes a value. `parse` uses it to tell a value flag missing its value from
    /// an unknown flag; `CLIOptionsTests` checks each one parses.
    static let valueFlags: Set<String> = [
        "--source", "--library", "--artist", "--album", "--track", "--genre", "--decade", "--playlist",
        "--search", "--search-albums", "--radio", "--station", "--file", "--movie", "--show", "--episode",
        "--season", "--number", "--folder", "--channel", "--region", "--volume", "--cast", "--cast-type",
        "--sonos-rooms", "--eq", "--output", "--tuning", "--tuning-source", "--tuning-offset-cents",
    ]

    /// Parses the CLI's arguments, index 0 being the executable. Throws on the first bad one, so
    /// the caller decides how to report it and tests can check it.
    static func parse(_ args: [String]) throws -> CLIOptions {
        var opts = CLIOptions()
        var i = 1
        func integer(_ flag: String, _ value: String, _ hint: String) throws -> Int {
            guard let number = Int(value) else { throw CLIOptionsError.invalidValue("\(flag) requires \(hint)") }
            return number
        }
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--json": opts.json = true
            case "--help": opts.help = true
            case "--version": opts.version = true
            case "--shuffle": opts.shuffle = true
            case "--repeat-all": opts.repeatAll = true
            case "--repeat-one": opts.repeatOne = true
            case "--no-art": opts.art = false
            case "--color-art": opts.artColor = true
            case "--ascii-art": opts.artAscii = true
            case "--verbose": opts.verbose = true
            case "--list-sources": opts.listSources = true
            case "--list-libraries": opts.listLibraries = true
            case "--list-artists": opts.listArtists = true
            case "--list-albums": opts.listAlbums = true
            case "--list-tracks": opts.listTracks = true
            case "--list-queue": opts.listQueue = true
            case "--list-genres": opts.listGenres = true
            case "--list-playlists": opts.listPlaylists = true
            case "--list-stations": opts.listStations = true
            case "--list-devices": opts.listDevices = true
            case "--list-outputs": opts.listOutputs = true
            case "--list-eq": opts.listEQ = true
            case "--cli": break // already handled in main.swift
            default:
                guard arg.hasPrefix("--") else {
                    // `-key value` is AppKit's defaults argument domain (Xcode, launchers): skip both.
                    if arg.hasPrefix("-") {
                        if i + 1 < args.count, !args[i + 1].hasPrefix("-") { i += 1 }
                        break
                    }
                    throw CLIOptionsError.unexpectedArgument(arg)
                }
                guard valueFlags.contains(arg) else { throw CLIOptionsError.unknownFlag(arg) }
                guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else { throw CLIOptionsError.missingValue(arg) }
                let value = args[i + 1]
                switch arg {
                case "--source": opts.source = value
                case "--library": opts.library = value
                case "--artist": opts.artist = value
                case "--album": opts.album = value
                case "--track": opts.track = value
                case "--genre": opts.genre = value
                case "--decade": opts.decade = try integer(arg, value, "an integer value (e.g. 1970)")
                case "--playlist": opts.playlist = value
                case "--search": opts.search = value
                case "--search-albums": opts.searchAlbums = value
                case "--radio": opts.radio = value
                case "--station": opts.station = value
                case "--file": opts.file = value
                case "--movie": opts.movie = value
                case "--show": opts.show = value
                case "--episode": opts.episode = value
                case "--season": opts.season = try integer(arg, value, "an integer value")
                case "--number": opts.number = try integer(arg, value, "an integer value")
                case "--folder": opts.folder = value
                case "--channel": opts.channel = value
                case "--region": opts.region = value
                case "--volume": opts.volume = try integer(arg, value, "an integer value (0-100)")
                case "--cast": opts.cast = value
                case "--cast-type": opts.castType = value
                case "--sonos-rooms": opts.sonosRooms = value
                case "--eq": opts.eq = value
                case "--output": opts.output = value
                case "--tuning": opts.tuning = value
                case "--tuning-source": opts.tuningSource = value
                case "--tuning-offset-cents":
                    guard let cents = Double(value) else {
                        throw CLIOptionsError.invalidValue("--tuning-offset-cents requires a number")
                    }
                    opts.tuningOffsetCents = cents
                default:
                    // In valueFlags but not handled above: a flag added to one list and not the other.
                    throw CLIOptionsError.unknownFlag(arg)
                }
                i += 1 // skip value
            }
            i += 1
        }
        return opts
    }
}

/// A command line `CLIOptions.parse` refuses; `errorDescription` is printed after "Error: ".
enum CLIOptionsError: LocalizedError, Equatable {
    case invalidValue(String)
    case unknownFlag(String)
    case missingValue(String)
    case unexpectedArgument(String)

    var errorDescription: String? {
        switch self {
        case .invalidValue(let message): return message
        case .unknownFlag(let flag): return "Unknown flag '\(flag)'"
        case .missingValue(let flag): return "Flag '\(flag)' requires a value"
        case .unexpectedArgument(let arg): return "Unexpected argument '\(arg)' (every option starts with --; quote values with spaces)"
        }
    }
}

class CLIMode: NSObject, NSApplicationDelegate {
    private var player: CLIPlayer?
    private var keyboard: CLIKeyboard?
    private var sigintSource: DispatchSourceSignal?
    private var sigtermSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AudioEngine.isHeadless = true

        let opts: CLIOptions
        do {
            opts = try CLIOptions.parse(CommandLine.arguments)
        } catch {
            fputs("Error: \(error.localizedDescription)\n", cliStderr)
            CLIPlayer.exitAndRestoreTerminal(code: 1)
        }

        // Signal handlers (must use DispatchSourceSignal — signal() requires C function pointers)
        sigintSource = installQuitSignal(SIGINT, code: 130)
        sigtermSource = installQuitSignal(SIGTERM, code: 0)

        // Help
        if opts.help {
            CLIDisplay.printHelp()
            CLIPlayer.exitAndRestoreTerminal(code: 0)
        }

        // Version
        if opts.version {
            CLIDisplay.printVersion()
            CLIPlayer.exitAndRestoreTerminal(code: 0)
        }

        // Validate mutually exclusive flags
        if opts.repeatAll && opts.repeatOne {
            fputs("Error: --repeat-all and --repeat-one are mutually exclusive\n", cliStderr)
            CLIPlayer.exitAndRestoreTerminal(code: 1)
        }

        // Query mode
        if opts.isQueryMode {
            Task { @MainActor in
                do {
                    try await CLIQueryHandler.handle(opts)
                    CLIPlayer.exitAndRestoreTerminal(code: 0)
                } catch {
                    fputs("Error: \(error.localizedDescription.redactingSensitiveURLQueryItems)\n", cliStderr)
                    CLIPlayer.exitAndRestoreTerminal(code: 1)
                }
            }
            return
        }

        // Playback mode
        Task { @MainActor in
            do {
                let cliPlayer = CLIPlayer(options: opts)
                self.player = cliPlayer

                let result = try await CLISourceResolver.resolve(opts)

                // Radio stations are handled directly by RadioManager (returns .radioStation)
                switch result {
                case .tracks(let tracks):
                    if tracks.isEmpty {
                        fputs("Error: No tracks found for the given criteria.\n", cliStderr)
                        CLIPlayer.exitAndRestoreTerminal(code: 1)
                    }
                    cliPlayer.play(tracks: tracks)
                    cliPlayer.castAudioIfRequested()
                case .radioStation:
                    // RadioManager is already playing; CLIPlayer just monitors
                    cliPlayer.monitorRadio()
                    cliPlayer.castAudioIfRequested()
                case .video(let item):
                    try await cliPlayer.castVideo(item, castValue: opts.cast)
                }

                let kb = CLIKeyboard(player: cliPlayer)
                self.keyboard = kb
                kb.start()
            } catch {
                fputs("Error: \(error.localizedDescription.redactingSensitiveURLQueryItems)\n", cliStderr)
                CLIPlayer.exitAndRestoreTerminal(code: 1)
            }
        }
    }

    /// Routes a signal through `CLIPlayer.quit(code:)` so a cast device is stopped before exit.
    private func installQuitSignal(_ sig: Int32, code: Int32) -> DispatchSourceSignal {
        signal(sig, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        source.setEventHandler { [weak self] in
            guard let player = self?.player else { CLIPlayer.exitAndRestoreTerminal(code: code) }
            player.quit(code: code)
        }
        source.resume()
        return source
    }
}
