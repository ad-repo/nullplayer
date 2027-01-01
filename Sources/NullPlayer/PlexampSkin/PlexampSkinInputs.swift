import Foundation

/// The engine's inputs, which a skin reads and never writes (`language.md` § *Inputs*), each in its
/// own type. The host fills `values` each frame; a program reads an input by the slot its name was
/// given when it compiled, so the table's order is the slot order.
struct PlexampSkinInputs {
    static let table: [(String, PlexampValue)] = {
        var t: [(String, PlexampValue)] = []
        func f(_ names: String...) { for n in names { t.append((n, .float(0))) } }
        func i(_ names: String...) { for n in names { t.append((n, .int(0))) } }
        func b(_ names: String...) { for n in names { t.append((n, .bool(false))) } }
        func c(_ names: String...) { for n in names { t.append((n, .color(0xFF00_0000))) } }
        func a(_ name: String, _ count: Int) { t.append((name, .array(Array(repeating: 0, count: count)))) }
        f("time", "dt", "realTime", "realDt", "changed", "idle", "width", "height", "tiltX", "tiltY", "pull", "scroll")
        t.append(("awake", .float(1)))
        i("frame", "opens")
        b("tv", "dark", "playing", "buffering", "shuffled", "eq", "muted", "skipShown", "mesh", "casting", "remote",
          "lossless", "beat", "bass_beat", "mid_beat", "treb_beat", "overload", "artCurrent", "artistArtCurrent",
          "nextSameAlbum", "beside", "addedByImage", "addedByMe", "byDj", "partyQr", "charging", "hasBattery",
          "hasGrabber", "roomHostImage", "pressed", "hovered", "disabled", "compact", "regular", "landscape", "portrait",
          "love", "stars", "lyricsOn", "browsing")
        f("position", "duration", "progress", "scrubbing", "seekTap", "seed", "dj", "volume", "skipBackSecs",
          "skipForwardSecs", "sampleRate", "bitrate", "bass", "mid", "treb", "bass_att", "mid_att", "treb_att", "vol",
          "vol_att", "peakmax", "levelL", "levelR", "artAspect", "artistAspect", "lyrics", "line", "linep", "lineAge",
          "queueScroll", "queueMoves", "queueStep", "queueOffset", "queueDrag", "queueSwiped", "battery", "dialAt",
          "dialTurn", "dialTouch", "dialTick", "dialDir", "artistFaces", "artistFaceX", "artistFaceY", "artistFaceW",
          "artistFaceH")
        i("plays", "rating", "ratingStyle", "repeat", "seekStyle", "volumeControl", "playPauseControl",
          "previousControl", "nextControl", "seekControl", "shuffleControl", "repeatControl", "playNextControl",
          "addToQueueControl", "speakersControl", "castControl", "roomControl", "djControl", "menuControl",
          "eqControl", "muteControl", "lyricsControl", "signalPathControl", "showAlbumControl", "showArtistControl", "queueControl",
          "rooms", "quality", "source", "sourceImage", "sourceImageId", "bitDepth", "channels", "artId", "artistArtId",
          "queuePosition", "queueLength", "queueLoadedAhead", "queueLoadedBehind", "queueVersion", "queueAt",
          "listenTogether", "roomState", "roomListeners", "roomMode", "roomListenerFaces", "partyGuests", "poolSongs",
          "poolPeople")
        t.append(("qualityColor", .color(0)))
        c("art0", "art1", "art2", "art3", "artAccent", "artist0", "artist1", "artist2", "artist3", "artistAccent")
        a("spectrum", 64); a("peaks", 64); a("seekprint", 64); a("waveL", 576); a("waveR", 576); a("fft", 512)
        a("chroma", 12); a("bassChroma", 12)
        // The Related tab's recommendations (`of: "similarTracks"`…; `relatedTracks.length` hides an empty list):
        // the lists' lengths, filled by `PlexampSkinStage.setListInputs`. NullPlayer finds nothing outside the library to discover.
        for name in PlexampNode.recommendations { t.append((name, .record(["length": .int(0)]))) }
        t.append(("lists", .record(["available": .int(0)])))
        t.append(("picked", .record(["depth": .int(0), "kind": .int(0)])))
        t.append(("screens", .record([:])))
        t.append(("player", player(reducedMotion: false)))
        t.append(("playingFrom", .record(["title": .string(""), "kind": .string("")])))
        t.append(("track", .record(["title": .string(""), "artist": .string(""), "album": .string(""),
                                    "addedBy": .string(""), "dj": .string(""), "number": .float(0), "disc": .float(0)])))
        t.append(("album", .record(["discs": .int(0), "tracks": .int(0), "year": .int(0), "duration": .float(0), "rating": .int(-1)])))
        t.append(("artist", .record(["albums": .int(0), "rating": .int(-1)])))
        t.append(("drag", .record(["held": .bool(false), "ended": .bool(false), "id": .int(0), "node": .node(-1),
                                   "pos": .vector(.zero, 2), "start": .vector(.zero, 2), "uv": .vector(.zero, 2),
                                   "velocity": .vector(.zero, 2)])))
        return t
    }()

    /// The values with a dotted name only. NullPlayer has no Guest DJ.
    static func player(reducedMotion: Bool) -> PlexampValue { .record(["reducedMotion": .bool(reducedMotion), "guestDj": .string("")]) }
    static let dotted: Set<String> = ["reducedMotion", "guestDj"]
    /// Those with a dot already, which `player.` doesn't go before (Plexamp 5.1.0-beta.6 refuses `player.track.title`).
    static let undotted: Set<String> = ["player", "playingFrom", "lists", "picked", "screens", "track", "album", "artist", "drag"]

    static let slots: [String: Int] = {
        var s: [String: Int] = [:]
        for (index, entry) in table.enumerated() { s[entry.0] = index }
        return s
    }()

    var values: [PlexampValue] = PlexampSkinInputs.table.map(\.1)

    subscript(_ name: String) -> PlexampValue {
        get { Self.slots[name].map { values[$0] } ?? .void }
        set { if let slot = Self.slots[name] { values[slot] = newValue } }
    }
}
