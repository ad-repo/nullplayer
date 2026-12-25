import Foundation

/// The Jellyfin server as `JellyfinPlaybackReporter` sees it. There is no scrobble to send: see the reporter.
protocol JellyfinPlaybackServer {
    func reportPlaybackStart(itemId: String) async throws
    func reportPlaybackProgress(itemId: String, positionTicks: Int64, isPaused: Bool) async throws
    func reportPlaybackStopped(itemId: String, positionTicks: Int64) async throws
}

extension JellyfinServerClient: JellyfinPlaybackServer {}

/// Reports a song's start, progress and stop to its Jellyfin server.
///
/// It never scrobbles: the server counts the play itself, from the start report up to 12.4 and from
/// the stop report (past 90%) after it, where a scrobble on top counts a song's first play twice.
/// So every song whose start was sent needs its stop. Films report through `JellyfinVideoPlaybackReporter`.
class JellyfinPlaybackReporter {
    
    // MARK: - Singleton
    
    static let shared = JellyfinPlaybackReporter(client: JellyfinPlaybackReporter.client(for:))
    
    // MARK: - Properties
    
    /// Currently playing track info
    private var currentTrackId: String?
    private var currentServerId: String?
    
    /// Whether we've reported "now playing" for the current track
    private var hasReportedNowPlaying: Bool = false
    
    /// Throttle interval for progress reports (matches Jellyfin's timeline update interval)
    private let progressReportInterval: TimeInterval = 10.0
    private var lastProgressReportDate: Date?
    
    /// Last known playback position, updated each updatePlayback tick
    private var lastKnownPosition: TimeInterval = 0
    
    /// The last report sent to each server. A server's reports wait for the one before them, so it gets
    /// them in the order they were made, and a slow server holds back no other.
    private var lastReports: [String: Task<Void, Never>] = [:]
    
    /// The server a track belongs to, looked up for each report
    private let clientFor: (String) -> JellyfinPlaybackServer?
    
    // MARK: - Initialization
    
    init(client: @escaping (String) -> JellyfinPlaybackServer?) {
        self.clientFor = client
    }
    
    // MARK: - Playback Reporting
    
    /// Called when a new track starts playing
    func trackStarted(trackId: String, serverId: String, duration: TimeInterval) {
        // A crossfade or a cast moves to the next song without a stop, so close the previous one here.
        // One whose start was never sent has nothing to close: reportStopped skips it.
        reportStopped()
        
        // Reset state for new track
        currentTrackId = trackId
        currentServerId = serverId
        hasReportedNowPlaying = false
        lastProgressReportDate = nil
        lastKnownPosition = 0
        
        NSLog("JellyfinPlaybackReporter: Track started - ID: %@, duration: %.0fs", trackId, duration)
        
        // Report "now playing" immediately
        reportNowPlaying()
    }
    
    /// Called when playback position changes (debounced), only while playing. A song it doesn't know is
    /// started here: a cast reports its songs no other way.
    func updatePlayback(trackId: String, serverId: String, position: TimeInterval, duration: TimeInterval) {
        // Only process if this is the current track
        guard trackId == currentTrackId, serverId == currentServerId else {
            // New track detected, start fresh
            trackStarted(trackId: trackId, serverId: serverId, duration: duration)
            return
        }
        
        // Track position for pause/stop reporting
        lastKnownPosition = position
        
        // Throttle progress reports to every 10 seconds
        if lastProgressReportDate == nil ||
           Date().timeIntervalSince(lastProgressReportDate!) >= progressReportInterval {
            lastProgressReportDate = Date()
            reportProgress(position: position)
        }
    }
    
    /// Called when playback stops
    func trackStopped() {
        // Report stopped to server
        reportStopped()
        
        // Clear state
        currentTrackId = nil
        currentServerId = nil
        hasReportedNowPlaying = false
        lastProgressReportDate = nil
        lastKnownPosition = 0
        
        NSLog("JellyfinPlaybackReporter: Track stopped")
    }
    
    /// Called when a cast song plays to its end, ahead of its stop. The stop then reports the end, not the
    /// last position sampled: a Sonos can finish a short song with the clock still short of 90%.
    func trackReachedEnd(duration: TimeInterval) {
        lastKnownPosition = max(lastKnownPosition, duration)
    }
    
    /// Called when track is paused
    func trackPaused() {
        // Report pause to Jellyfin
        if let trackId = currentTrackId,
           let serverId = currentServerId,
           let client = clientFor(serverId) {
            // Report paused state (positionTicks with isPaused=true)
            let ticks = Int64(lastKnownPosition * 10_000_000)
            enqueue("pause", serverId: serverId) {
                try await client.reportPlaybackProgress(itemId: trackId, positionTicks: ticks, isPaused: true)
            }
        }
        NSLog("JellyfinPlaybackReporter: Track paused")
    }
    
    /// Called when track resumes from pause
    func trackResumed() {
        // Reset throttle so the next updatePlayback tick reports position immediately
        lastProgressReportDate = nil
    }
    
    /// Waits until every report sent so far has finished. Tests use it in place of sleeping.
    func drainReports() async {
        for task in lastReports.values {
            await task.value
        }
    }

    // MARK: - Private Methods

    /// Queue a report behind the earlier ones to the same server. Failures are logged, not thrown: nothing can act on them.
    private func enqueue(_ label: String, serverId: String, _ report: @escaping () async throws -> Void) {
        lastReports[serverId] = Task { [previous = lastReports[serverId]] in
            await previous?.value
            do {
                try await report()
            } catch {
                NSLog("JellyfinPlaybackReporter: Failed to report %@: %@", label, error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }
    }
    
    /// Report "now playing" to the server
    private func reportNowPlaying() {
        guard let trackId = currentTrackId,
              let serverId = currentServerId,
              let client = clientFor(serverId) else {
            return
        }
        
        guard !hasReportedNowPlaying else { return }
        
        hasReportedNowPlaying = true
        
        enqueue("'now playing'", serverId: serverId) {
            try await client.reportPlaybackStart(itemId: trackId)
            NSLog("JellyfinPlaybackReporter: Reported 'now playing' for track %@", trackId)
        }
    }
    
    /// Report playback progress to the server
    private func reportProgress(position: TimeInterval) {
        guard let trackId = currentTrackId,
              let serverId = currentServerId,
              let client = clientFor(serverId) else {
            return
        }
        
        let positionTicks = Int64(position * 10_000_000)
        
        enqueue("progress", serverId: serverId) {
            try await client.reportPlaybackProgress(itemId: trackId, positionTicks: positionTicks, isPaused: false)
        }
    }
    
    /// Report playback stopped to the server, if its start was sent
    private func reportStopped() {
        guard hasReportedNowPlaying,
              let trackId = currentTrackId,
              let serverId = currentServerId,
              let client = clientFor(serverId) else {
            return
        }
        
        let positionTicks = Int64(lastKnownPosition * 10_000_000)
        
        enqueue("stopped", serverId: serverId) {
            try await client.reportPlaybackStopped(itemId: trackId, positionTicks: positionTicks)
        }
    }
    
    /// Get the client for a specific server
    private static func client(for serverId: String) -> JellyfinPlaybackServer? {
        // Use the current server's client if it matches
        if JellyfinManager.shared.currentServer?.id == serverId {
            return JellyfinManager.shared.serverClient
        }
        
        // Otherwise, create a client for that specific server
        guard let credentials = KeychainHelper.shared.getJellyfinServer(id: serverId) else {
            return nil
        }
        
        return JellyfinServerClient(credentials: credentials)
    }
}
