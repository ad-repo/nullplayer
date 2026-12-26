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

/// What a rating key's action does to the track's rating.
enum PlexampRatingAction: Equatable {
    /// Not a rating key's action.
    case notRating
    /// The track's new rating, nil to clear it.
    case set(Int?)
}

/// A rating key's action on the track's rating, 0–10 as the app keeps it (`TrackRatingService`), nil
/// unrated (skins.md § Actions: `rate` steps one more star each press, clearing after five; `rate:<n>`
/// sets n, or clears it when it is already n).
enum PlexampSkinRating {
    static func rated(_ action: String, current: Int?) -> PlexampRatingAction {
        if action == "rate" {
            let stars = TrackRatingService.stars(fromRating: current ?? 0)
            return .set(stars >= 5 ? nil : TrackRatingService.rating(fromStars: stars + 1))
        }
        guard action.hasPrefix("rate:"), let n = Int(action.dropFirst(5)) else { return .notRating }
        let wanted = max(0, min(10, n))
        return .set(current == wanted || wanted == 0 ? nil : wanted)
    }

    /// The `rating` input: 0–10, -1 unrated (language.md § Inputs).
    static func input(_ rating: Int?) -> Int { rating.map { max(0, min(10, $0)) } ?? -1 }
}
