import Foundation
import NullPlayerCore

/// Track details for a long list of IDs, such as a restored queue's.
extension PlexServerClient {
    /// How many tracks one request asks for; the IDs go in its URL, which a longer list outgrows.
    static let trackBatchSize = 100

    /// The tracks behind `ids`, by ID, each batch asked for with `fetch`. One the server no longer has,
    /// or cannot answer for, is left out.
    ///
    /// A batch that fails is asked for one track at a time, so a bad track, or a batch too heavy to
    /// answer in time, costs only itself. The pass ends when a single track finds the server out of
    /// reach or the sign-in rejected, when two in a row time out (the end of one failed batch and the
    /// start of the next included), or when none of the batch's tracks gets an answer: each further
    /// request would only fail the same way.
    static func fetchTracksInBatches(
        ids: [String],
        fetch: ([String]) async throws -> [PlexTrack]
    ) async -> [String: PlexTrack] {
        var seen = Set<String>()
        let ids = ids.filter { seen.insert($0).inserted }
        var found: [String: PlexTrack] = [:]
        var lastTimedOut = false  // the last single track asked for, with no answer from the server since
        func add(_ batch: [String]) async throws {
            for track in try await fetch(batch) { found[track.id] = track }
            lastTimedOut = false
        }

        do {
            for start in stride(from: 0, to: ids.count, by: trackBatchSize) {
                let batch = Array(ids[start..<min(start + trackBatchSize, ids.count)])
                do {
                    try await add(batch)
                } catch {
                    NSLog("PlexServerClient: %d tracks at once failed, asking one at a time: %@",
                          batch.count, error.localizedDescription.redactingSensitiveURLQueryItems)
                    if (error as? URLError)?.code != .timedOut { lastTimedOut = false }
                    var answered = false
                    for id in batch {
                        do {
                            try await add([id])
                            answered = true
                        } catch URLError.timedOut where !lastTimedOut {
                            lastTimedOut = true  // one alone may be the track
                        } catch where !failsEveryRequest(error) {
                            lastTimedOut = false
                        }
                    }
                    if !answered { throw error }
                }
            }
        } catch {
            NSLog("PlexServerClient: stopped with %d of %d tracks fetched: %@",
                  found.count, ids.count, error.localizedDescription.redactingSensitiveURLQueryItems)
        }
        return found
    }

    /// Whether a single track's `error` is about the server, not the track.
    private static func failsEveryRequest(_ error: Error) -> Bool {
        if case PlexServerError.unauthorized = error { return true }
        return error is URLError
    }
}
