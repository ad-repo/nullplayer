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
    /// Never select another library (`CLISourceResolver.ensureMusicLibrarySelected`). Not a flag: the phone
    /// remote's rows set it.
    var keepsLibrary = false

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

    /// Every value flag, with the code that stores its value. One table, so a value flag cannot be
    /// listed without being parsed; `CLIOptionsTests` checks each one.
    typealias ValueSetter = (inout CLIOptions, String) throws -> Void

    static let valueSetters: [String: ValueSetter] = [
        "--source": text(\.source), "--library": text(\.library), "--artist": text(\.artist),
        "--album": text(\.album), "--track": text(\.track), "--genre": text(\.genre),
        "--decade": integer("--decade", \.decade, hint: "an integer value (e.g. 1970)"),
        "--playlist": text(\.playlist), "--search": text(\.search), "--search-albums": text(\.searchAlbums),
        "--radio": text(\.radio), "--station": text(\.station), "--file": text(\.file),
        "--movie": text(\.movie), "--show": text(\.show), "--episode": text(\.episode),
        "--season": integer("--season", \.season, hint: "an integer value"),
        "--number": integer("--number", \.number, hint: "an integer value"),
        "--folder": text(\.folder), "--channel": text(\.channel), "--region": text(\.region),
        "--volume": integer("--volume", \.volume, hint: "an integer value (0-100)"),
        "--cast": text(\.cast), "--cast-type": text(\.castType), "--sonos-rooms": text(\.sonosRooms),
        "--eq": text(\.eq), "--output": text(\.output),
        "--tuning": text(\.tuning), "--tuning-source": text(\.tuningSource),
        "--tuning-offset-cents": number("--tuning-offset-cents", \.tuningOffsetCents),
    ]

    /// Every flag that takes a value. `parse` uses it to tell a value flag missing its value from
    /// an unknown flag.
    static var valueFlags: Set<String> { Set(valueSetters.keys) }

    private static func text(_ path: WritableKeyPath<CLIOptions, String?>) -> ValueSetter {
        { opts, value in opts[keyPath: path] = value }
    }

    private static func integer(_ flag: String, _ path: WritableKeyPath<CLIOptions, Int?>, hint: String) -> ValueSetter {
        { opts, value in
            guard let number = Int(value) else { throw CLIOptionsError.invalidValue("\(flag) requires \(hint)") }
            opts[keyPath: path] = number
        }
    }

    private static func number(_ flag: String, _ path: WritableKeyPath<CLIOptions, Double?>) -> ValueSetter {
        { opts, value in
            guard let number = Double(value) else { throw CLIOptionsError.invalidValue("\(flag) requires a number") }
            opts[keyPath: path] = number
        }
    }

    /// Parses the CLI's arguments, index 0 being the executable. Throws on the first bad one, so
    /// the caller decides how to report it and tests can check it.
    static func parse(_ args: [String]) throws -> CLIOptions {
        var opts = CLIOptions()
        var i = 1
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
                guard let setter = valueSetters[arg] else { throw CLIOptionsError.unknownFlag(arg) }
                guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else { throw CLIOptionsError.missingValue(arg) }
                try setter(&opts, args[i + 1])
                i += 1 // skip value
            }
            i += 1
        }
        return opts
    }
}

extension CLIOptions {
    /// Options naming a source and the content within it; every other field keeps its default.
    init(source: String, artist: String? = nil, album: String? = nil, playlist: String? = nil, genre: String? = nil) {
        self.init()
        self.source = source
        self.artist = artist
        self.album = album
        self.playlist = playlist
        self.genre = genre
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
