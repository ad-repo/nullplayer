import AppKit

/// `AudioEngine` to a skin's inputs and content each frame, and a skin's actions back to NullPlayer's
/// own (decision record § *No new player behaviour for a skin*). An action NullPlayer has no
/// counterpart for is hidden through its `…Control` input, as the spec lets a host do.
@MainActor
final class PlexampSkinHost {
    /// The listener's choice of the queue beside the player, read as `beside`.
    static let besideKey = "plexampQueueBeside"

    private var engine: AudioEngine { WindowManager.shared.audioEngine }
    private var covers: [UUID: CGImage] = [:]
    private var pendingCovers: Set<UUID> = []
    private var lastTrackID: UUID?
    private var trackChangedAt = Date()
    private let start = Date()
    private var lastFrame = Date()
    private var skinClock = 0.0
    private var clockSpeed = 1.0
    private var frameCount = 0
    private var bandAverages = SIMD3<Double>(repeating: 0.05)
    private var bandAttack = SIMD3<Double>(repeating: 1)
    private var previousBands = SIMD3<Double>(repeating: 0)
    var spectrum: [Float] = []
    /// Asked to draw again when a cover arrives.
    var onContentChange: (() -> Void)?

    /// The seek bar's drag, shown in place of the player's position until it is let go.
    var scrubPosition: Double?

    /// Fills the machine's inputs and returns the content for one frame.
    func update(_ machine: PlexampMachine) -> PlexampSkinContent {
        let now = Date()
        let realDt = min(0.25, now.timeIntervalSince(lastFrame))
        lastFrame = now
        frameCount += 1
        let playing = engine.state == .playing
        // The skin's clock winds down over 0.4 s when the music pauses, and back up when it plays.
        clockSpeed = playing ? min(1, clockSpeed + realDt / 0.4) : max(0, clockSpeed - realDt / 0.4)
        skinClock += realDt * clockSpeed
        let track = engine.currentTrack
        if track?.id != lastTrackID { lastTrackID = track?.id; trackChangedAt = now }

        let inputs = machine
        func set(_ name: String, _ v: PlexampValue) { inputs.inputs[name] = v }
        set("time", .float(skinClock)); set("dt", .float(realDt * clockSpeed))
        set("realTime", .float(now.timeIntervalSince(start))); set("realDt", .float(realDt))
        set("frame", .int(frameCount))
        set("changed", .float(now.timeIntervalSince(trackChangedAt)))
        set("playing", .bool(playing))
        let duration = track == nil ? 0 : max(0, engine.duration.isFinite ? engine.duration : 0)
        let position = scrubPosition.map { $0 * duration } ?? max(0, engine.currentTime.isFinite ? engine.currentTime : 0)
        set("position", .float(position)); set("duration", .float(duration))
        set("progress", .float(duration > 0 ? min(1, position / duration) : 0))
        set("scrubbing", .float(scrubPosition == nil ? 0 : 1))
        set("volume", .float(Double(engine.volume)))
        set("muted", .bool(engine.volume == 0))
        set("shuffled", .bool(engine.shuffleEnabled))
        set("repeat", .int(engine.repeatEnabled ? 2 : 0))
        set("queuePosition", .int(engine.currentIndex >= 0 ? engine.currentIndex + 1 : 0))
        set("queueLength", .int(engine.playlist.count))
        set("queueLoadedAhead", .int(max(0, engine.playlist.count - engine.currentIndex - 1)))
        set("queueLoadedBehind", .int(max(0, engine.currentIndex)))
        set("seed", .float(track.map { PlexampBuiltins.stableHash($0.url.absoluteString) } ?? 0))
        set("sampleRate", .float(Double(track?.sampleRate ?? 0)))
        set("bitrate", .float(Double(track?.bitrate ?? 0)))
        set("channels", .int(track?.channels ?? 0))
        set("artCurrent", .bool(track.map { covers[$0.id] != nil } ?? false))
        set("awake", .float(1))
        set("beside", .bool(UserDefaults.standard.bool(forKey: Self.besideKey)))
        set("hasBattery", .bool(false))
        set("track", .record(["title": .string(track?.title ?? ""), "artist": .string(track?.artist ?? ""),
                              "album": .string(track?.album ?? ""), "addedBy": .string(""), "dj": .string(""),
                              "number": .float(0), "disc": .float(0)]))
        // What NullPlayer has no counterpart for is hidden (2), as a host may (skins.md § *Transport controls*).
        for hidden in ["speakersControl", "roomControl", "djControl", "signalPathControl", "showAlbumControl",
                       "showArtistControl", "castControl"] { set(hidden, .int(2)) }
        updateBands(inputs, realDt: realDt)

        var content = PlexampSkinContent()
        content.queue = engine.playlist.map { t in
            .init(title: t.title, artist: t.artist ?? "", album: t.album ?? "", duration: t.duration ?? 0, rating: -1,
                  albumID: PlexampBuiltins.stableHash(t.album ?? ""), artistID: PlexampBuiltins.stableHash(t.artist ?? ""),
                  cover: covers[t.id])
        }
        content.current = engine.currentIndex >= 0 ? engine.currentIndex : nil
        if let track {
            content.cover = covers[track.id]
            loadCover(track)
            // The queue's covers round the playing track, fetched for the entries a repeat is likely to draw.
            let i = max(0, engine.currentIndex)
            for t in engine.playlist[max(0, i - 4)..<min(engine.playlist.count, i + 6)] { loadCover(t) }
        }
        let remaining = max(0, duration - position)
        content.fields = [
            "title": track?.title ?? "", "artist": track?.artist ?? "", "album": track?.album ?? "",
            "albumYear": track?.album ?? "", "time": PlexampTemplate.format(.float(position), "time"),
            "end": "-" + PlexampTemplate.format(.float(remaining), "time"),
            "duration": PlexampTemplate.format(.float(duration), "time"),
            "remaining": "-" + PlexampTemplate.format(.float(remaining), "time"),
            "codec": track?.url.pathExtension.uppercased() ?? "", "format": Self.format(track),
            "bitrate": track?.bitrate.map { "\($0) kbps" } ?? "", "sampleRate": track?.sampleRate.map { Self.kilohertz($0) + " kHz" } ?? "",
            "sampleRateValue": track?.sampleRate.map(Self.kilohertz) ?? "", "sampleRateUnit": track?.sampleRate == nil ? "" : "kHz",
            "bitrateValue": track?.bitrate.map(String.init) ?? "", "bitrateUnit": track?.bitrate == nil ? "" : "kbps",
            "channels": track?.channels.map { $0 == 1 ? "Mono" : $0 == 2 ? "Stereo" : "\($0) ch" } ?? "",
            "queuePosition": engine.currentIndex >= 0 ? "\(engine.currentIndex + 1)" : "",
            "queueLength": engine.playlist.isEmpty ? "" : "\(engine.playlist.count)",
            "app": "NullPlayer", "player": "This Mac",
        ]
        machine.queueEntry = { [content] in content.record($0) }
        return content
    }

    private static func kilohertz(_ hz: Int) -> String { PlexampValue.format(Double(hz) / 1000) }

    private static func format(_ track: Track?) -> String {
        guard let track else { return "" }
        let codec = track.url.pathExtension.uppercased()
        if let rate = track.sampleRate { return "\(codec) \(kilohertz(rate))" }
        return track.bitrate.map { "\(codec) \($0) kbps" } ?? codec
    }

    private func loadCover(_ track: Track) {
        guard covers[track.id] == nil, !pendingCovers.contains(track.id) else { return }
        pendingCovers.insert(track.id)
        Task { [weak self] in
            let image = await TrackArtworkLoader.loadArtwork(for: track)
            guard let self else { return }
            self.pendingCovers.remove(track.id)
            if let image {
                if self.covers.count > 64 { self.covers.removeAll() }
                self.covers[track.id] = image
                self.onContentChange?()
            }
        }
    }

    /// The spectrum as the skin reads it: 64 display bands, and bass, mid and treble as MilkDrop
    /// reads them, 1 the band's long-run average (language.md § *Inputs*).
    private func updateBands(_ machine: PlexampMachine, realDt: Double) {
        let levels = spectrum.map(Double.init)
        guard !levels.isEmpty else { return }
        let bands = (0..<64).map { i -> Double in levels[min(levels.count - 1, i * levels.count / 64)] }
        machine.inputs["spectrum"] = .array(bands)
        machine.inputs["peaks"] = .array(bands)
        machine.inputs["peakmax"] = .float(bands.max() ?? 0)
        func mean(_ r: Range<Int>) -> Double { r.isEmpty ? 0 : r.reduce(0) { $0 + bands[$1] } / Double(r.count) }
        let now = SIMD3(mean(0..<6), mean(6..<28), mean(28..<64))
        let k = min(1, realDt / 4)
        bandAverages += (now - bandAverages) * k
        let relative = SIMD3(now.x / max(bandAverages.x, 0.01), now.y / max(bandAverages.y, 0.01), now.z / max(bandAverages.z, 0.01))
        let clamped = SIMD3(min(relative.x, 4), min(relative.y, 4), min(relative.z, 4))
        bandAttack += (clamped - bandAttack) * min(1, realDt * 6)
        let names = [("bass", 0), ("mid", 1), ("treb", 2)]
        for (name, i) in names {
            machine.inputs[name] = .float(clamped[i])
            machine.inputs[name + "_att"] = .float(bandAttack[i])
            machine.inputs[name + "_beat"] = .bool(clamped[i] > 1.3 && clamped[i] > previousBands[i] * 1.2)
        }
        machine.inputs["vol"] = .float((clamped.x + clamped.y + clamped.z) / 3)
        machine.inputs["vol_att"] = .float((bandAttack.x + bandAttack.y + bandAttack.z) / 3)
        machine.inputs["beat"] = .bool(clamped.x > 1.4 && clamped.x > previousBands.x * 1.25)
        previousBands = clamped
    }

    // MARK: - Actions

    /// A key's `action`, as its NullPlayer counterpart; false for one it has none for.
    @discardableResult
    func perform(_ action: String, entry: PlexampValue?, machine: PlexampMachine, menuAt: () -> Void,
                 queue: () -> Void) -> Bool {
        if action.hasPrefix("flip:") {
            let name = String(action.dropFirst(5))
            machine[name] = .float(machine[name].truth ? 0 : 1)
            return true
        }
        if action.hasPrefix("set:") || action.hasPrefix("cycle:") {
            let body = action.drop { $0 != ":" }.dropFirst()
            let parts = body.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2, let n = Double(parts[1]) else { return false }
            if action.hasPrefix("set:") {
                machine[parts[0]] = .float(n)
            } else {
                machine[parts[0]] = .float((machine[parts[0]].number + 1).truncatingRemainder(dividingBy: max(n, 1)))
            }
            return true
        }
        if action.hasPrefix("rate") { return false }
        switch action {
        case "toggle": engine.state == .playing ? engine.pause() : engine.play()
        case "prev": engine.previous()
        case "next", "nextAlbum": engine.next()
        case "shuffle": engine.shuffleEnabled.toggle()
        case "repeat": engine.repeatEnabled.toggle()
        case "skipBack": engine.seek(to: max(0, engine.currentTime - 15))
        case "skipForward": engine.seek(to: engine.currentTime + 30)
        case "mute": engine.volume = engine.volume > 0 ? 0 : 0.5
        case "menu": menuAt()
        case "queue": queue()
        case "eq": WindowManager.shared.toggleEqualizer()
        case "close": WindowManager.shared.mainWindowController?.window?.miniaturize(nil)
        case "play":
            let index = Int(PlexampBuiltins.member(entry ?? .void, "queueIndex").number)
            guard engine.playlist.indices.contains(index) else { return false }
            engine.playTrack(at: index)
        default:
            return false
        }
        return true
    }

    /// A handler's request (`skin.next()`…).
    func perform(_ action: PlexampAction) {
        switch action {
        case .play: engine.play()
        case .pause: engine.pause()
        case .toggle: engine.state == .playing ? engine.pause() : engine.play()
        case .next, .nextAlbum: engine.next()
        case .previous: engine.previous()
        case .shuffle: engine.shuffleEnabled.toggle()
        case .repeatMode: engine.repeatEnabled.toggle()
        case .seek(let seconds): engine.seek(to: max(0, seconds))
        case .setVolume(let level): engine.volume = Float(level)
        case .haptic: break
        }
    }

    func seek(toShare share: Double) {
        let duration = engine.duration
        guard engine.currentTrack != nil, duration.isFinite, duration > 0 else { return }
        engine.seek(to: share * duration)
    }

    func setVolume(_ share: Double) { engine.volume = Float(min(1, max(0, share))) }
    var volume: Double { Double(engine.volume) }
}
