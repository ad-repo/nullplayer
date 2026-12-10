import AppKit
import NullPlayerCore

/// now_playing, transport, set_playback, queue, eq.
extension MCPTools {
    @MainActor static var engine: AudioEngine { WindowManager.shared.audioEngine }

    static var playback: [MCPTool] { [nowPlaying, transport, setPlayback, queue, eq] }

    /// One line: what plays, where it plays, and the settings a model is asked about.
    @MainActor
    static func statusLine() -> String {
        let e = engine
        var parts: [String] = []
        let icon = e.state == .playing ? "▶" : e.state == .paused ? "⏸" : "■"
        if let track = e.currentTrack {
            var now = "\(icon) \(MCPText.trackLine(track))"
            if let streamTitle = RadioManager.shared.currentMetadataTitle, RadioManager.shared.currentStation != nil {
                now += " (\(streamTitle))"
            }
            if e.duration > 0 { now += "  \(MCPText.clock(e.currentTime))/\(MCPText.clock(e.duration))" }
            parts.append(now)
            parts.append("#\(e.currentIndex + 1)/\(e.playlist.count)")
        } else {
            parts.append(e.playlist.isEmpty ? "■ nothing playing, queue empty" : "■ stopped, \(e.playlist.count) queued")
        }
        parts.append("vol \(Int((e.volume * 100).rounded()))")
        parts.append("shuffle \(e.shuffleEnabled ? "on" : "off")")
        parts.append("repeat \(e.repeatEnabled ? "on" : "off")")
        if abs(e.playbackSpeed - 1) > 0.001 { parts.append(String(format: "speed %.2g×", e.playbackSpeed)) }
        if let session = CastManager.shared.activeSession { parts.append("→ \(session.device.name)") }
        if let sleep = SleepTimerManager.shared.menuDescription {
            parts.append(sleep.replacingOccurrences(of: "Sleep Timer: ", with: "sleep "))
        }
        return parts.joined(separator: " · ")
    }

    /// Gives an asynchronous start or skip a moment to land, so the status line shows its result.
    @MainActor
    static func settle(_ changed: @MainActor () -> Bool) async {
        for _ in 0..<15 where !changed() {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    static let nowPlaying = MCPTool(
        name: "now_playing",
        description: "What is playing, where, volume and modes; its album, source, format and rating; the next tracks. Example: now_playing {}",
        readOnly: true
    ) { _ in
        // Status and queue are read before the await, so they describe the same track as its details.
        let status = statusLine()
        let upcoming = engine.upcomingIndices.prefix(3).map { "  next: \(MCPText.trackLine(engine.playlist[$0]))" }
        var details: String?
        if let track = engine.currentTrack { details = await detailLine(track) }
        return ([status] + [details].compactMap { $0 } + upcoming).joined(separator: "\n")
    }

    /// Album, source, format, quality and stars: "  Kid A · Plex · FLAC · 912 kbps · 44.1 kHz · 4★".
    @MainActor
    static func detailLine(_ track: Track) async -> String {
        var parts = [track.album, track.playHistorySource.displayName].compactMap { $0 }
        let format = track.url.isFileURL ? track.url.pathExtension : track.contentType?.components(separatedBy: "/").last
        if let format, !format.isEmpty { parts.append(format.uppercased()) }
        if let kbps = track.bitrate { parts.append("\(kbps) kbps") }
        if let hertz = track.sampleRate { parts.append(String(format: "%.1f kHz", Double(hertz) / 1000)) }
        if let rating = await TrackRatingService.shared.rating(for: track) {
            parts.append("\(TrackRatingService.stars(fromRating: rating))★")
        }
        return "  " + parts.joined(separator: " · ")
    }

    static let transport = MCPTool(
        name: "transport",
        description: "Play, pause, toggle, stop, next or previous. Example: transport {action:\"next\"}",
        params: [.init(name: "action", kind: .string, description: "What to do",
                       choices: ["play", "pause", "toggle", "stop", "next", "previous"], required: true)]
    ) { args in
        let synonyms = ["resume": "play", "unpause": "play", "skip": "next", "forward": "next",
                        "prev": "previous", "back": "previous", "play-pause": "toggle", "playpause": "toggle"]
        guard let action = try args.choice("action", ["play", "pause", "toggle", "stop", "next", "previous"],
                                           synonyms: synonyms) else {
            throw MCPToolError("Pass action: play, pause, toggle, stop, next or previous.")
        }
        let wm = WindowManager.shared
        // A film on screen (or cast) is the transport while it is the active playback. Play and pause
        // are set explicitly, not toggled, so a repeated call cannot undo itself.
        if wm.isVideoActivePlayback {
            // A cast stop is asynchronous, so the reply waits for it; a local change lands at once.
            let before = (wm.isVideoPlaying, wm.isVideoActivePlayback, wm.currentVideoTitle)
            switch action {
            case "play": if !wm.isVideoPlaying { wm.toggleVideoPlayPause() }
            case "pause": if wm.isVideoPlaying { wm.toggleVideoPlayPause() }
            case "toggle": wm.toggleVideoPlayPause()
            case "stop": wm.stopVideo()
            case "next": wm.perform(.next)
            default: wm.perform(.previous)
            }
            await settle { (wm.isVideoPlaying, wm.isVideoActivePlayback, wm.currentVideoTitle) != before }
            return wm.isVideoActivePlayback
                ? "Video \(wm.isVideoPlaying ? "playing" : "paused"): \(wm.currentVideoTitle ?? "")"
                : statusLine()
        }
        let e = engine
        guard !e.playlist.isEmpty || action == "stop" || action == "pause" else {
            throw MCPToolError("The queue is empty. Start something with play {query:\"...\"}.")
        }
        let before = (e.state, e.currentIndex)
        switch action {
        case "play": e.play()
        case "pause": e.pause()
        case "toggle": e.state == .playing ? e.pause() : e.play()
        case "stop": e.stop()
        case "next": e.next()
        default: e.previous()
        }
        await settle { (e.state, e.currentIndex) != before }
        return statusLine()
    }

    static let setPlayback = MCPTool(
        name: "set_playback",
        description: "Set volume 0-100, shuffle, repeat, speed, position (\"1:30\", \"+30\"), the track's rating in stars, or a sleep timer. Example: set_playback {volume:40}",
        params: [
            .init(name: "volume", kind: .number, description: "0-100, or \"+10\"/\"-10\" to nudge"),
            .init(name: "shuffle", kind: .boolean, description: "Shuffle play order"),
            .init(name: "repeat", kind: .boolean, description: "Repeat the track (with shuffle on: the queue)"),
            .init(name: "speed", kind: .number, description: "Playback speed, 1 is normal"),
            .init(name: "position", kind: .string, description: "Seek: seconds, m:ss, or +/- seconds from now"),
            .init(name: "rating", kind: .number, description: "Stars 0-5 for the playing track; 0 clears"),
            .init(name: "sleep", kind: .string, description: "Sleep timer: minutes (\"30\", \"1h\"), \"track\", \"queue\" or \"off\""),
        ]
    ) { args in
        let e = engine
        var changed = false
        var done: [String] = []
        if let stars = try args.int("rating") {
            guard let track = e.currentTrack else { throw MCPToolError("Nothing is playing to rate.") }
            guard (0...5).contains(stars) else { throw MCPToolError("rating is 0-5 stars, got \(stars).") }
            guard TrackRatingService.isRateable(track) else {
                throw MCPToolError("\(track.title) has nowhere to keep a rating: a stream, or a file outside the library.")
            }
            try await TrackRatingService.shared.setRating(stars == 0 ? nil : TrackRatingService.rating(fromStars: stars), for: track)
            done.append(stars == 0 ? "Rating cleared" : "Rated \(stars)★")
            changed = true
        }
        if let text = args.string("sleep") {
            let timer = SleepTimerManager.shared
            switch MCPMatch.normalize(text) {
            case "off", "cancel", "none", "0", "stop": timer.cancel()
            case "track", "end of track", "this track", "song", "end of song": timer.startEndOfTrack()
            case "queue", "end of queue", "end", "playlist", "end of playlist": timer.startEndOfQueue()
            default: timer.startTimed(minutes: try sleepMinutes(text))
            }
            changed = true
        }
        if let text = args.string("volume") {
            let current = Double(e.volume * 100)
            let value = text.hasPrefix("+") || text.hasPrefix("-")
                ? current + (try args.double("volume") ?? 0)
                : try args.double("volume") ?? current
            e.volume = Float(min(100, max(0, value)) / 100)
            changed = true
        }
        if let shuffle = try args.bool("shuffle") { e.shuffleEnabled = shuffle; changed = true }
        if let repeatOn = try args.bool("repeat") { e.repeatEnabled = repeatOn; changed = true }
        if let speed = try args.double("speed") { e.setPlaybackSpeed(Float(speed)); changed = true }
        if let position = args.string("position") {
            guard e.currentTrack != nil else { throw MCPToolError("Nothing is playing to seek in.") }
            let (seconds, relative) = try parsePosition(position)
            relative ? e.seekBy(seconds: seconds) : e.seek(to: seconds)
            changed = true
        }
        guard changed else { throw MCPToolError("Pass at least one of volume, shuffle, repeat, speed, position, rating, sleep.") }
        return (done + [statusLine()]).joined(separator: " · ")
    }

    /// The longest sleep timer a model can set: a week. Bounds the arithmetic here and the `* 60` in
    /// `SleepTimerManager.startTimed`.
    static let maxSleepMinutes = 7.0 * 24 * 60

    /// "30", "30m", "45 min" → minutes; "1h", "1.5 hours" → 60, 90; "1:30" → 90.
    static func sleepMinutes(_ text: String) throws -> Int {
        let compact = text.lowercased().replacingOccurrences(of: " ", with: "")
        let fields = compact.split(separator: ":").map { Double($0) }
        var minutes: Double?
        if fields.count == 2, let hours = fields[0], let mins = fields[1] {
            minutes = hours * 60 + mins
        } else if let number = Double(compact.prefix { $0.isNumber || $0 == "." }) {
            minutes = compact.contains("h") ? number * 60 : number
        }
        // Doubles here, so a huge number is rejected by the bound instead of trapping on conversion.
        guard let minutes, minutes.isFinite, minutes > 0, minutes <= maxSleepMinutes,
              let whole = Int(exactly: minutes.rounded()) else {
            throw MCPToolError("sleep is minutes up to a week (\"30\", \"1h\"), \"track\", \"queue\" or \"off\"; got \"\(text)\".")
        }
        return whole
    }

    /// "90" and "1:30" are absolute; "+30" and "-10" are relative to now.
    static func parsePosition(_ text: String) throws -> (seconds: TimeInterval, relative: Bool) {
        let relative = text.hasPrefix("+") || text.hasPrefix("-")
        let sign: Double = text.hasPrefix("-") ? -1 : 1
        let body = relative ? String(text.dropFirst()) : text
        let fields = body.split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !fields.isEmpty, fields.count <= 3, fields.allSatisfy({ $0?.isFinite == true }) else {
            throw MCPToolError("position must be seconds, m:ss, or +/- seconds, got \"\(text)\"")
        }
        let seconds = fields.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
        return (sign * seconds, relative)
    }

    static let queue = MCPTool(
        name: "queue",
        description: "List, jump, remove, move, clear, shuffle, reverse, or save it as a named playlist. Rows are 1-based. Example: queue {action:\"save\", name:\"Road trip\"}",
        params: [
            .init(name: "action", kind: .string, description: "Default list",
                  choices: ["list", "jump", "remove", "move", "clear", "shuffle", "reverse", "save"]),
            .init(name: "name", kind: .string, description: "Playlist name for save; it goes on the tracks' server, or ~/Music as .m3u"),
            .init(name: "ref", kind: .string, description: "save these rows of the last list instead of the queue: \"1-5\", \"all\""),
            .init(name: "index", kind: .number, description: "Row for jump, remove, move"),
            .init(name: "to", kind: .number, description: "Destination row for move"),
            .init(name: "offset", kind: .number, description: "First row to list"),
            .init(name: "limit", kind: .number, description: "Rows to list, default 10"),
        ],
        destructive: true
    ) { args in
        let e = engine
        let action = try args.choice("action", ["list", "jump", "remove", "move", "clear", "shuffle", "reverse", "save"],
                                     synonyms: ["play": "jump", "go": "jump", "delete": "remove", "empty": "clear",
                                                "export": "save", "playlist": "save", "create": "save"]) ?? "list"
        func row(_ key: String) throws -> Int {
            guard let n = try args.int(key) else { throw MCPToolError("Pass \(key), a row number from queue {}.") }
            // Range-check before subtracting: `n - 1` traps for Int.min.
            guard n >= 1, n <= e.playlist.count else {
                throw MCPToolError("\(key) \(n) is outside the queue (1-\(e.playlist.count)).")
            }
            return n - 1
        }
        switch action {
        case "jump":
            let index = try row("index")
            e.playTrack(at: index)
            await settle { e.currentIndex == index && e.state == .playing }
        case "remove": e.removeTrack(at: try row("index"))
        case "move": e.moveTrack(from: try row("index"), to: try row("to"))
        case "clear": e.clearPlaylist()
        case "shuffle": e.shufflePlaylist()
        case "reverse": e.reversePlaylist()
        case "save":
            let name = try args.required("name", hint: "the playlist's name")
            var tracks = e.playlist
            if let refs = args.string("ref") {
                tracks = []
                for row in try MCPRefs.targets(refs) { tracks += try await MCPTools.tracks(of: row.target, label: row.label) }
            }
            let saved = try await PlaylistSaver.save(tracks, name: name)
            return "Saved \(saved.count) tracks as \(saved.place)\n" + statusLine()
        default:
            let rows = e.playlist.enumerated().map { index, track in
                (label: (index == e.currentIndex ? "▶ " : "") + MCPText.trackLine(track)
                    + (track.duration.map { "  \(MCPText.clock($0))" } ?? ""),
                 target: MCPRefTarget.tracks([track]))
            }
            return try MCPRefs.list(rows, args: args, empty: "The queue is empty.") + "\n" + statusLine()
        }
        return statusLine()
    }

    static let eq = MCPTool(
        name: "eq",
        description: "Equalizer: pick a preset, turn it on or off, set preamp. No arguments lists presets. Example: eq {preset:\"Rock\"}",
        params: [
            .init(name: "preset", kind: .string, description: "Preset name (fuzzy) or ref"),
            .init(name: "enabled", kind: .boolean, description: "EQ on or off"),
            .init(name: "preamp", kind: .number, description: "Preamp dB, -12 to 12"),
        ]
    ) { args in
        let e = engine
        let presets = EQPreset.allPresets
        var done: [String] = []
        if let name = args.string("preset") {
            // A number is a row only inside 1...count; "-9223372036854775808" must not reach `- 1`.
            let row = Int(name.trimmingCharacters(in: CharacterSet(charactersIn: "#")))
            let index = row.flatMap { (1...presets.count).contains($0) ? $0 - 1 : nil }
                ?? MCPMatch.best(name, in: presets.map(\.name))
            guard let index else {
                let near = MCPMatch.suggestions(name, in: presets.map(\.name))
                throw MCPToolError("No EQ preset \"\(name)\"." + (near.isEmpty ? " Call eq {} for the list." : " Did you mean: \(near.joined(separator: ", "))?"))
            }
            presets[index].apply(to: e)
            e.setEQEnabled(true)
            done.append("preset \(presets[index].name)")
        }
        if let enabled = try args.bool("enabled") { e.setEQEnabled(enabled) }
        if let preamp = try args.double("preamp") { e.setPreamp(Float(preamp)) }
        let state = String(format: "EQ %@ · preamp %+.1f dB", e.isEQEnabled() ? "on" : "off", e.getPreamp())
        guard args.raw.isEmpty else {
            return ([state] + done).joined(separator: " · ")
        }
        return state + "\nPresets: " + presets.enumerated().map { "#\($0.offset + 1) \($0.element.name)" }.joined(separator: ", ")
    }
}
