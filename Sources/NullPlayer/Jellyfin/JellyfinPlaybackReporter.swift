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
/// So every song that starts needs its stop. Films report through `JellyfinVideoPlaybackReporter`.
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
    
    /// The last start or stop sent. The next one waits for it: a stop that arrives after the next
    /// song's start would clear that song's "now playing".
    private var lastStartOrStop: Task<Void, Never>?
    
    /// The server a track belongs to, looked up for each report
    private let client: (String) -> JellyfinPlaybackServer?
    
    // MARK: - Initialization
    
    init(client: @escaping (String) -> JellyfinPlaybackServer?) {
        self.client = client
    }
    
    // MARK: - Playback Reporting
    
    /// Called when a new track starts playing
    func trackStarted(trackId: String, serverId: String, duration: TimeInterval) {
        // A crossfade or a cast moves to the next song without a stop, so close the previous one here.
        // One that never got going has nothing to close.
        if lastKnownPosition > 0 {
            reportStopped()
        }
        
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
    
    /// Called when playback position changes (debounced)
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
    
    /// Called when track is paused
    func trackPaused() {
        // Report pause to Jellyfin
        if let trackId = currentTrackId,
           let serverId = currentServerId,
           let client = client(serverId) {
            Task {
                do {
                    // Report paused state (positionTicks with isPaused=true)
                    let ticks = Int64(self.lastKnownPosition * 10_000_000)
                    try await client.reportPlaybackProgress(itemId: trackId, positionTicks: ticks, isPaused: true)
                } catch {
                    NSLog("JellyfinPlaybackReporter: Failed to report pause: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                }
            }
        }
        NSLog("JellyfinPlaybackReporter: Track paused")
    }
    
    /// Called when track resumes from pause
    func trackResumed() {
        // Reset throttle so the next updatePlayback tick reports position immediately
        lastProgressReportDate = nil
    }
    
    // MARK: - Private Methods
    
    /// Report "now playing" to the server
    private func reportNowPlaying() {
        guard let trackId = currentTrackId,
              let serverId = currentServerId,
              let client = client(serverId) else {
            return
        }
        
        guard !hasReportedNowPlaying else { return }
        
        hasReportedNowPlaying = true
        
        lastStartOrStop = Task { [previous = lastStartOrStop] in
            await previous?.value
            do {
                try await client.reportPlaybackStart(itemId: trackId)
                NSLog("JellyfinPlaybackReporter: Reported 'now playing' for track %@", trackId)
            } catch {
                NSLog("JellyfinPlaybackReporter: Failed to report 'now playing': %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }
    }
    
    /// Report playback progress to the server
    private func reportProgress(position: TimeInterval) {
        guard let trackId = currentTrackId,
              let serverId = currentServerId,
              let client = client(serverId) else {
            return
        }
        
        let positionTicks = Int64(position * 10_000_000)
        
        Task {
            do {
                try await client.reportPlaybackProgress(itemId: trackId, positionTicks: positionTicks, isPaused: false)
            } catch {
                // Silently ignore progress report failures
            }
        }
    }
    
    /// Report playback stopped to the server
    private func reportStopped() {
        guard let trackId = currentTrackId,
              let serverId = currentServerId,
              let client = client(serverId) else {
            return
        }
        
        let positionTicks = Int64(lastKnownPosition * 10_000_000)
        
        lastStartOrStop = Task { [previous = lastStartOrStop] in
            await previous?.value
            do {
                try await client.reportPlaybackStopped(itemId: trackId, positionTicks: positionTicks)
            } catch {
                NSLog("JellyfinPlaybackReporter: Failed to report stopped: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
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
