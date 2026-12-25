import CoreGraphics
import Foundation

/// What a skin shows, as the host hands it over: the playing track's words and pictures, and the
/// queue round it. The engine never reaches into the player; the window fills this each frame.
struct PlexampSkinContent {
    struct Entry {
        var title = ""
        var artist = ""
        var album = ""
        var duration: Double = 0
        var rating = -1
        var albumID: Double = 0
        var artistID: Double = 0
        var cover: CGImage?
    }

    /// `{title}`, `{artist}`, `{album}`, `{time}`, `{end}`… by name, already in words.
    var fields: [String: String] = [:]
    var cover: CGImage?
    var artistPicture: CGImage?
    var queue: [Entry] = []
    /// The playing entry's index in `queue`; nil with nothing playing.
    var current: Int?
    /// A row being swiped out of the queue: its queue index, how far it's pulled in points (0 and below)
    /// and its width (skins.md § *A play queue*: `item.swipe`, `item.swipeX`, `item.swipeArmed`).
    var swipe: (index: Int, x: Double, width: Double)?
    /// A row held and being dragged to a new place: its queue index and how far it's moved in points.
    var held: (index: Int, y: Double)?
    /// The share of its width past which letting a swiped row go takes it out.
    static let swipeArms = 0.4

    /// A queue entry as the language reads it (`queue[i]` and a repeat's `item`).
    func record(_ index: Int, drawnAt drawn: Int = 0, count: Int = 0) -> PlexampValue {
        guard queue.indices.contains(index) else {
            return .record(["albumId": .float(0), "artistId": .float(0), "rating": .float(-1), "title": .string(""),
                            "artist": .string(""), "album": .string(""), "addedBy": .string("")])
        }
        let e = queue[index]
        let rel = index - (current ?? 0)
        let swiped = swipe.flatMap { $0.index == index ? (x: $0.x, share: $0.x / max($0.width, 1)) : nil } ?? (x: 0, share: 0)
        let playing = current.map { queue.indices.contains($0) ? queue[$0] : nil } ?? nil
        return .record([
            "title": .string(e.title), "artist": .string(e.artist), "album": .string(e.album), "addedBy": .string(""),
            "dj": .string(""), "duration": .string(PlexampTemplate.format(.float(e.duration), "time")),
            "albumId": .float(e.albumID), "artistId": .float(e.artistID), "rating": .int(e.rating),
            "index": .int(drawn), "rel": .int(rel), "count": .int(count), "at": .float(Double(rel)),
            "current": .bool(rel == 0), "played": .bool(rel < 0),
            "sameAlbum": .bool(playing.map { $0.album == e.album && !e.album.isEmpty } ?? false),
            "sameArtist": .bool(playing.map { $0.artist == e.artist && !e.artist.isEmpty } ?? false),
            "similarity": .float(-1), "addedByMe": .bool(false), "byDj": .bool(false), "added": .bool(false),
            "poolIndex": .int(-1), "ready": .bool(true), "appear": .float(1), "hovered": .bool(false),
            "swipe": .float(swiped.share), "swipeX": .float(swiped.x), "swipeArmed": .bool(swiped.share <= -Self.swipeArms),
            "held": .bool(held?.index == index),
            "queueIndex": .int(index),
        ])
    }
}
