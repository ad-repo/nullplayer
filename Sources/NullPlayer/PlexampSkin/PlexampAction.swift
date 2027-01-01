import Foundation

/// What a skin asks for: a key's `action` (skins.md § *Actions*) or a call in its program (`skin.next()`,
/// language.md § *Events and actions*). The host does the player's (`PlexampSkinHost.perform`), the machine its own
/// variables' (`PlexampMachine.change`).
enum PlexampAction: Equatable {
    case play, pause, toggle, next, previous, nextAlbum, shuffle, repeatMode, skipBack, skipForward
    case seek(Double)
    case setVolume(Double)
    case mute, equalizer
    case haptic(String)
    /// A queue entry played, by its place in the queue.
    case playEntry(Int)
    /// One more star, or a rating of 0–10 set or cleared.
    case stepRating(PlexampRated), setRating(Int, PlexampRated)
    /// The time's end shown as the time left or the whole length.
    case endFormat
    case menu, outputs, queue, signalPath, close
    /// The lyrics put up or away, for every skin.
    case lyrics
    /// The playing track's album or artist page.
    case showAlbum, showArtist
    /// The page of one of the playing track's artists.
    case showCredit(String)
    /// The page of what the queue plays from.
    case showPlayingFrom
    /// A screen of the library put up; a step back, or the picked entry left; a play key for the picked entry.
    case show(String), back, unpick, picked(String)
    /// `flip:name`, `set:name=value`, `cycle:name=count`: one of the program's own variables.
    case flip(String), set(String, Double), cycle(String, Double)

    /// A key's `action` as written, on the queue entry its row stands for; nil for one NullPlayer has nothing for.
    init?(key text: String, queueIndex: Int? = nil) {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            let pair = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
            switch parts[0] {
            case "show": self = .show(parts[1])
            case _ where parts[1] == "picked" && ["play", "playNext", "addToQueue", "menu", "open"].contains(parts[0]): self = .picked(parts[0])
            case "flip": self = .flip(parts[1])
            case "rate", "rateAlbum", "rateArtist":
                guard let n = Int(parts[1]), let rated = Self.rated(parts[0]) else { return nil }
                self = .setRating(n, rated)
            case "set", "cycle":
                guard pair.count == 2, let n = Double(pair[1]) else { return nil }
                self = parts[0] == "set" ? .set(pair[0], n) : .cycle(pair[0], n)
            default: return nil
            }
            return
        }
        switch text {
        case "toggle": self = .toggle
        case "prev": self = .previous
        case "next": self = .next
        case "nextAlbum": self = .nextAlbum
        case "shuffle": self = .shuffle
        case "repeat": self = .repeatMode
        case "skipBack": self = .skipBack
        case "skipForward": self = .skipForward
        case "mute": self = .mute
        case "eq": self = .equalizer
        case "play": self = .playEntry(queueIndex ?? 0)
        case "endFormat": self = .endFormat
        case "menu": self = .menu
        case "cast", "speakers": self = .outputs
        case "queue": self = .queue
        case "signalPath": self = .signalPath
        case "close": self = .close
        case "lyrics": self = .lyrics
        case "back": self = .back
        case "unpick": self = .unpick
        case "showAlbum": self = .showAlbum
        case "showArtist": self = .showArtist
        case "showPlayingFrom": self = .showPlayingFrom
        default:
            guard let rated = Self.rated(text) else { return nil }
            self = .stepRating(rated)
        }
    }

    private static func rated(_ key: String) -> PlexampRated? { ["rate": .track, "rateAlbum": .album, "rateArtist": .artist][key] }
}

extension PlexampMachine {
    /// Does an action on one of the skin's own variables, which is kept from then on; false for any other.
    func change(_ action: PlexampAction) -> Bool {
        switch action {
        case .flip(let name): return keep(name, self[name].truth ? 0 : 1)
        case .set(let name, let value): return keep(name, value)
        case .cycle(let name, let count): return keep(name, (self[name].number + 1).truncatingRemainder(dividingBy: max(count, 1)))
        default: return false
        }
    }
}
