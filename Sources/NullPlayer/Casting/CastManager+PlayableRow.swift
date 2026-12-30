import Foundation

extension CastManager {
    /// A local .opus file that is written as a FLAC for Sonos (`CueCast`), so its own codec does not matter.
    // ponytail: decided by extension only; an .m4a or .ogg holding Opus is sent as it is (M193). Probe the codec to catch it.
    static func sonosNeedsFLAC(_ track: Track) -> Bool {
        track.url.isFileURL && track.url.pathExtension.lowercased() == "opus"
    }

    /// Why `device` cannot play `track`, or nil when it can.
    static func refusal(of track: Track, by device: CastDevice) async -> CastError? {
        // It fetches the song from the server itself, so nothing else about the track matters.
        if device.type == .plexPlayer { return PlexCastQueue(track) == nil ? .notOnPlex : nil }
        let url = track.url
        // Off the main thread: the file can be on a network volume.
        if url.isFileURL, await !Task.detached(operation: { FileManager.default.fileExists(atPath: url.path) }).value {
            return .playbackFailed("'\(track.title)' was not found (\(url.lastPathComponent))")
        }
        if track.mediaType == .video {
            return device.supportsVideo ? nil : .playbackFailed("'\(track.title)' is a video, which \(device.name) cannot play")
        }
        guard device.type == .sonos else { return nil }
        if sonosNeedsFLAC(track), await !Task.detached(operation: { EQCastCache.canEncode(url) }).value {
            return .playbackFailed("'\(track.title)' is not a supported format on Sonos, and could not be converted")
        }
        let sampleRate = await resolveSonosSampleRate(for: track)
        return isSonosCompatible(track, sampleRateOverride: sampleRate, allowUnknownSampleRate: url.isFileURL)
            ? nil : .playbackFailed("'\(track.title)' is not a supported format on Sonos")
    }

    /// `track`, or the first of the rows `nextRow` gives that `device` can play. Nil when a newer request
    /// took over (`isCurrent`); throws `nothingPlayable`, with the first refusal, when the rows run out.
    @MainActor
    func playableRow(from track: Track, on device: CastDevice, isCurrent: @MainActor () -> Bool,
                     nextRow: @MainActor (Track, CastError) -> Track?) async throws -> Track? {
        var row = track
        var firstRefusal: CastError?
        while let refusal = await Self.refusal(of: row, by: device) {
            guard isCurrent() else { return nil }
            NSLog("CastManager: passing over '%@': %@", row.title, refusal.localizedDescription)
            firstRefusal = firstRefusal ?? refusal
            guard let next = nextRow(row, refusal) else {
                throw CastError.nothingPlayable((firstRefusal ?? refusal).localizedDescription)
            }
            row = next
        }
        return isCurrent() ? row : nil
    }
}
