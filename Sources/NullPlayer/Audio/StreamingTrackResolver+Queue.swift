import Foundation

/// Resolves a restored queue's placeholders in bulk. Each resolved track keeps its placeholder's ID,
/// so whatever a playlist holds by ID still names the same row.
extension StreamingTrackResolver {
    /// How many tracks one Plex request asks for; the IDs go in its URL, which a longer list outgrows.
    static let plexBatchSize = 100

    /// Resolves `placeholders`, passing what was found to `deliver` once for the Plex tracks and once
    /// for the other services', which have no bulk request and take far longer. A track that cannot
    /// be resolved is left out: playing it tries again.
    static func resolveQueue(_ placeholders: [Track], deliver: @MainActor ([Track]) -> Void) async {
        let plex = placeholders.filter { $0.plexRatingKey != nil }
        if !plex.isEmpty {
            // At launch the servers are listed before one is connected, and a client made in between
            // uses the server's local address, which away from home does not answer.
            await PlexManager.shared.serverRefreshTask?.value
            let resolved = await resolvePlexQueue(plex) { ratingKeys, serverId in
                guard let client = await plexClient(for: serverId) else { throw PlexServerError.serverOffline }
                return try await client.fetchTrackDetails(trackIDs: ratingKeys)
                    .compactMap { track(from: $0, client: client, serverId: serverId) }
            }
            if !resolved.isEmpty { await deliver(resolved) }
        }

        var resolved: [Track] = []
        for placeholder in placeholders where placeholder.plexRatingKey == nil {
            if let track = await resolve(placeholder) { resolved.append(track.identified(as: placeholder.id)) }
        }
        if !resolved.isEmpty { await deliver(resolved) }
    }

    /// The Plex `placeholders` resolved by `fetch` (rating keys, server ID), a server at a time; one
    /// that fails leaves the others' tracks alone.
    static func resolvePlexQueue(
        _ placeholders: [Track],
        fetch: ([String], String?) async throws -> [Track]
    ) async -> [Track] {
        var resolved: [Track] = []
        for (serverId, tracks) in Dictionary(grouping: placeholders, by: \.plexServerId) {
            let found = await fetchInBatches(ratingKeys: tracks.compactMap(\.plexRatingKey)) {
                try await fetch($0, serverId)
            }
            resolved += tracks.compactMap { placeholder in
                placeholder.plexRatingKey.flatMap { found[$0] }?.identified(as: placeholder.id)
            }
        }
        return resolved
    }

    /// The tracks behind `ratingKeys`, by rating key. A batch the server refuses, or answers with
    /// something unreadable, is asked for one track at a time, so one bad track costs only itself. The
    /// pass ends when the server cannot be reached, rejects the sign-in, or fails a whole batch's
    /// tracks singly too: each further request would only fail the same way.
    static func fetchInBatches(
        ratingKeys: [String],
        fetch: ([String]) async throws -> [Track]
    ) async -> [String: Track] {
        var seen = Set<String>()
        let keys = ratingKeys.filter { seen.insert($0).inserted }
        var found: [String: Track] = [:]
        func add(_ batch: [String]) async throws {
            for track in try await fetch(batch) {
                if let key = track.plexRatingKey { found[key] = track }
            }
        }

        do {
            for start in stride(from: 0, to: keys.count, by: plexBatchSize) {
                let batch = Array(keys[start..<min(start + plexBatchSize, keys.count)])
                do {
                    try await add(batch)
                } catch where !failsEveryRequest(error) {
                    NSLog("StreamingTrackResolver: Plex refused %d tracks at once, asking one at a time: %@",
                          batch.count, error.localizedDescription.redactingSensitiveURLQueryItems)
                    var refusals = 0
                    for key in batch {
                        do {
                            try await add([key])
                        } catch where !failsEveryRequest(error) {
                            if !isMissingTrack(error) { refusals += 1 }
                        }
                    }
                    if refusals == batch.count { throw error }
                }
            }
        } catch {
            NSLog("StreamingTrackResolver: Plex pass ended with %d of %d queued tracks resolved: %@",
                  found.count, keys.count, error.localizedDescription.redactingSensitiveURLQueryItems)
        }
        return found
    }

    /// The server is out of reach or has rejected the sign-in, whichever tracks are asked for.
    private static func failsEveryRequest(_ error: Error) -> Bool {
        switch error {
        case is URLError, PlexServerError.unauthorized, PlexServerError.serverOffline: return true
        default: return false
        }
    }

    private static func isMissingTrack(_ error: Error) -> Bool {
        if case PlexServerError.httpError(statusCode: 404) = error { return true }
        return false
    }
}
