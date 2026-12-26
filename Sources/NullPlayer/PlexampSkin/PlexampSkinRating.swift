import Foundation

/// A track's rating as the skin host holds it: not read yet, read as unrated, or read as 0–10 (`TrackRatingService`).
enum PlexampRatingState: Hashable {
    case unknown
    case unrated
    case stars(Int)

    init(rating: Int?) { self = rating.map { .stars($0) } ?? .unrated }

    /// The rating, 0–10; nil when unrated or not read yet.
    var rating: Int? {
        if case .stars(let n) = self { return n }
        return nil
    }
}

/// A rating key's action on the track's rating, 0–10 as the app keeps it (`TrackRatingService`), nil
/// unrated (skins.md § Actions).
enum PlexampSkinRating {
    /// `rate`: one more star each press, clearing after five.
    static func stepped(_ current: Int?) -> Int? {
        let stars = TrackRatingService.stars(fromRating: current ?? 0)
        return stars >= 5 ? nil : TrackRatingService.rating(fromStars: stars + 1)
    }

    /// `rate:<n>`: sets n, or clears it when it is already n.
    static func set(_ n: Int, current: Int?) -> Int? {
        let wanted = max(0, min(10, n))
        return current == wanted || wanted == 0 ? nil : wanted
    }

    /// The `rating` input: 0–10, -1 unrated (language.md § Inputs).
    static func input(_ rating: Int?) -> Int { rating.map { max(0, min(10, $0)) } ?? -1 }
}
