import Foundation

/// A rating key's action on the track's rating, 0–10 as the app keeps it (`TrackRatingService`), nil
/// unrated (skins.md § Actions: `rate` steps one more star each press, clearing after five; `rate:<n>`
/// sets n, or clears it when it is already n).
enum PlexampSkinRating {
    /// The rating after `action`, or `.none` when the action isn't a rating's.
    static func rated(_ action: String, current: Int?) -> Int?? {
        if action == "rate" {
            let stars = TrackRatingService.stars(fromRating: current ?? 0)
            return stars >= 5 ? .some(nil) : .some(TrackRatingService.rating(fromStars: stars + 1))
        }
        guard action.hasPrefix("rate:"), let n = Int(action.dropFirst(5)) else { return .none }
        let wanted = max(0, min(10, n))
        return .some(current == wanted || wanted == 0 ? nil : wanted)
    }

    /// The `rating` input: 0–10, -1 unrated (language.md § Inputs).
    static func input(_ rating: Int?) -> Int { rating.map { max(0, min(10, $0)) } ?? -1 }
}
