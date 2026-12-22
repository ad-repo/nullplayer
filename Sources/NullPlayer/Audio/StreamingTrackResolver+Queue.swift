import Foundation

/// Resolves a restored queue's placeholders in bulk. Each resolved track keeps its placeholder's ID,
/// so whatever a playlist holds by ID still names the same row.
extension StreamingTrackResolver {
    /// Resolves `placeholders`, passing what was found to `deliver` once per Plex server and once for
    /// the other services, which have no bulk request and take far longer. They run side by side, so
    /// a server that does not answer holds back only its own rows. A track that cannot be resolved is
    /// left out: playing it tries again.
    static func resolveQueue(
        _ placeholders: [Track],
        plexTracks: @escaping @Sendable ([String], String?) async -> [String: Track] = { await fetchPlexTracks($0, serverId: $1) },
        otherTrack: @escaping @Sendable (Track) async -> Track? = { await resolve($0) },
        deliver: @escaping @MainActor @Sendable ([Track]) -> Void
    ) async {
        let plex = placeholders.filter { $0.plexRatingKey != nil }
        let others = placeholders.filter { $0.plexRatingKey == nil }

        await withTaskGroup(of: Void.self) { group in
            for (serverId, rows) in Dictionary(grouping: plex, by: \.plexServerId) {
                group.addTask {
                    let found = await plexTracks(rows.compactMap(\.plexRatingKey), serverId)
                    let resolved = rows.compactMap { row in
                        row.plexRatingKey.flatMap { found[$0] }?.identified(as: row.id)
                    }
                    NSLog("StreamingTrackResolver: resolved %d of %d queued tracks of a Plex server", resolved.count, rows.count)
                    await deliver(resolved)
                }
            }
            if !others.isEmpty {
                group.addTask {
                    var resolved: [Track] = []
                    for row in others {
                        if let track = await otherTrack(row) { resolved.append(track.identified(as: row.id)) }
                    }
                    NSLog("StreamingTrackResolver: resolved %d of %d queued tracks of other services", resolved.count, others.count)
                    await deliver(resolved)
                }
            }
        }
    }

    /// The tracks behind `ratingKeys` on one Plex server (nil: the current one), by rating key.
    private static func fetchPlexTracks(_ ratingKeys: [String], serverId: String?) async -> [String: Track] {
        let manager = PlexManager.shared
        // At launch the account's servers are listed, and then the selected one connected, in the
        // background. Only rows that name no server need that one.
        await (serverId == nil ? manager.serverRefreshTask : manager.serverListTask)?.value
        guard let server = serverId == nil ? manager.currentServer : manager.servers.first(where: { $0.id == serverId }) else {
            NSLog("StreamingTrackResolver: the account has no Plex server for %d queued tracks", ratingKeys.count)
            return [:]
        }
        do {
            let client = try await manager.client(for: server)
            let found = await PlexServerClient.fetchTracksInBatches(ids: ratingKeys) {
                // The client outlives an unlink, which ends the pass as a rejected sign-in does.
                guard manager.isLinked else { throw PlexServerError.unauthorized }
                return try await client.fetchTrackDetails(trackIDs: $0)
            }
            return found.compactMapValues { PlexManager.track(from: $0, client: client) }
        } catch {
            NSLog("StreamingTrackResolver: no connection to Plex server '%@': %@",
                  server.name, error.localizedDescription.redactingSensitiveURLQueryItems)
            return [:]
        }
    }
}
