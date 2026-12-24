import Foundation

/// The Plex server as `PlexPlaybackReporter` sees it: what it can be sent.
protocol PlexPlaybackServer {
    func reportPlaybackState(ratingKey: String, state: PlaybackReportState, time: Int, duration: Int, type: String) async throws
    func scrobble(ratingKey: String) async throws
}

extension PlexServerClient: PlexPlaybackServer {}

/// Reports playback state to Plex with periodic timeline updates.
///
/// A song gets timeline updates only: the server counts the play itself, about halfway through, and a
/// scrobble on top counts it a second time. A video cast from the queue is still scrobbled; whether the
/// server counts that twice too has not been measured (M163).
class PlexPlaybackReporter {
    
    // MARK: - Singleton
    
    static let shared = PlexPlaybackReporter(client: { PlexManager.shared.serverClient })
    
    // MARK: - Configuration
    
    /// How often to send timeline updates (in seconds)
    private let timelineUpdateInterval: TimeInterval = 10.0
    
    /// Percentage of a video that must be played to count as "played" (0.0 - 1.0)
    /// Plex typically uses 90% or reaching the end
    private let scrobbleThreshold: Double = 0.90
    
    /// Minimum playback time (in seconds) before scrobbling is allowed
    /// Prevents accidental scrobbles from quick skips
    private let minimumPlayTime: TimeInterval = 30.0
    
    // MARK: - State
    
    /// Currently playing track (if it's a Plex track)
    private var currentTrack: Track?
    
    /// Rating key of the current Plex item
    private var currentRatingKey: String?
    
    /// Duration of the current track in milliseconds
    private var currentDurationMs: Int = 0
    
    /// Whether the current track has been scrobbled
    private var hasScrobbled: Bool = false
    
    /// Total time played for the current track (for scrobble threshold)
    private var totalPlayTime: TimeInterval = 0
    
    /// Timestamp when playback started/resumed (for tracking play time)
    private var playbackStartTime: Date?
    
    /// Current playback state
    private var currentState: PlaybackReportState = .stopped
    
    /// Timer for periodic timeline updates
    private var timelineTimer: Timer?
    
    /// Last reported position (to avoid duplicate reports)
    private var lastReportedPosition: Int = 0
    
    /// The server to report to, read for each report
    private let client: () -> PlexPlaybackServer?

    // MARK: - Initialization
    
    init(client: @escaping () -> PlexPlaybackServer?) {
        self.client = client
        NSLog("PlexPlaybackReporter: Initialized")
    }
    
    // MARK: - Public API
    
    /// Called when a track starts playing
    /// - Parameters:
    ///   - track: The track that started playing
    ///   - position: Starting position in seconds (for resume)
    func trackDidStart(_ track: Track, at position: TimeInterval = 0) {
        // Only track Plex content
        guard let ratingKey = track.plexRatingKey else {
            stopTracking()
            return
        }
        
        NSLog("PlexPlaybackReporter: Track started - %@ (key: %@)", track.title, ratingKey)
        
        // Set up tracking for this track
        currentTrack = track
        currentRatingKey = ratingKey
        currentDurationMs = Int((track.duration ?? 0) * 1000)
        hasScrobbled = false
        totalPlayTime = position  // Start from resume position
        playbackStartTime = Date()
        currentState = .playing
        lastReportedPosition = Int(position * 1000)
        
        // Report initial playing state
        reportState(.playing, at: position)
        
        // Start periodic updates
        startTimelineTimer()
    }
    
    /// Called when playback is paused
    /// - Parameter position: Current position in seconds
    func trackDidPause(at position: TimeInterval) {
        guard currentRatingKey != nil else { return }
        
        NSLog("PlexPlaybackReporter: Track paused at %.1fs", position)
        
        // Update total play time
        if let startTime = playbackStartTime {
            totalPlayTime += Date().timeIntervalSince(startTime)
        }
        playbackStartTime = nil
        currentState = .paused
        
        // Report paused state
        reportState(.paused, at: position)
        
        // Stop periodic updates while paused
        stopTimelineTimer()
    }
    
    /// Called when playback resumes
    /// - Parameter position: Current position in seconds
    func trackDidResume(at position: TimeInterval) {
        guard currentRatingKey != nil else { return }
        
        NSLog("PlexPlaybackReporter: Track resumed at %.1fs", position)
        
        playbackStartTime = Date()
        currentState = .playing
        
        // Report playing state
        reportState(.playing, at: position)
        
        // Resume periodic updates
        startTimelineTimer()
    }
    
    /// Called when playback stops (manually or track ends)
    /// - Parameters:
    ///   - position: Final position in seconds
    ///   - finished: Whether the track finished naturally (vs user stopped)
    func trackDidStop(at position: TimeInterval, finished: Bool) {
        guard currentRatingKey != nil else { return }
        
        NSLog("PlexPlaybackReporter: Track stopped at %.1fs (finished: %d)", position, finished)
        
        scrobbleIfDue(at: position, finished: finished)
        
        // Report stopped state
        reportState(.stopped, at: position)
        
        // Clean up
        stopTracking()
    }
    
    /// Called periodically to update timeline (call from AudioEngine's time update)
    /// - Parameter position: Current position in seconds
    func updatePosition(_ position: TimeInterval) {
        guard currentRatingKey != nil, currentState == .playing else { return }
        
        scrobbleIfDue(at: position, finished: false)
        
        // Timeline updates are handled by the timer, not every position update
        lastReportedPosition = Int(position * 1000)
    }
    
    /// Force stop tracking (e.g., when switching to non-Plex content)
    func stopTracking() {
        stopTimelineTimer()
        currentTrack = nil
        currentRatingKey = nil
        currentDurationMs = 0
        hasScrobbled = false
        totalPlayTime = 0
        playbackStartTime = nil
        currentState = .stopped
        lastReportedPosition = 0
    }
    
    // MARK: - Private Methods
    
    private func shouldScrobbleAtPosition(_ position: TimeInterval) -> Bool {
        guard currentDurationMs > 0 else { return false }
        let durationSeconds = Double(currentDurationMs) / 1000.0
        let progress = position / durationSeconds
        return progress >= scrobbleThreshold
    }
    
    private func reportState(_ state: PlaybackReportState, at position: TimeInterval) {
        guard let ratingKey = currentRatingKey,
              let client = client() else { return }
        
        let positionMs = Int(position * 1000)
        let durationMs = currentDurationMs
        
        Task {
            do {
                try await client.reportPlaybackState(
                    ratingKey: ratingKey,
                    state: state,
                    time: positionMs,
                    duration: durationMs,
                    type: "music"
                )
                NSLog("PlexPlaybackReporter: Reported state '%@' at %dms", state.rawValue, positionMs)
            } catch {
                NSLog("PlexPlaybackReporter: Failed to report state: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }
    }
    
    /// Marks a video as played once it has finished or passed the threshold, and has played long enough.
    /// A song never is: the server counts it from the timeline updates.
    private func scrobbleIfDue(at position: TimeInterval, finished: Bool) {
        guard let track = currentTrack, track.mediaType == .video, !hasScrobbled,
              let ratingKey = currentRatingKey,
              finished || shouldScrobbleAtPosition(position) else { return }

        let playTime = totalPlayTime + (playbackStartTime.map { Date().timeIntervalSince($0) } ?? 0)
        guard playTime >= minimumPlayTime else { return }
        hasScrobbled = true
        
        guard let client = client() else { return }
        
        Task { @MainActor in
            do {
                try await client.scrobble(ratingKey: ratingKey)
                NSLog("PlexPlaybackReporter: Scrobbled track (key: %@)", ratingKey)
            } catch {
                NSLog("PlexPlaybackReporter: Failed to scrobble: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                // Try again on a later update, unless another item has started since
                if self.currentTrack == track { self.hasScrobbled = false }
            }
        }
    }
    
    private func startTimelineTimer() {
        stopTimelineTimer()
        
        let timer = Timer(timeInterval: timelineUpdateInterval, repeats: true) { [weak self] _ in
            self?.sendTimelineUpdate()
        }
        RunLoop.main.add(timer, forMode: .common)
        timelineTimer = timer
    }
    
    private func stopTimelineTimer() {
        timelineTimer?.invalidate()
        timelineTimer = nil
    }
    
    private func sendTimelineUpdate() {
        guard let ratingKey = currentRatingKey,
              currentState == .playing,
              let client = client() else { return }
        
        let positionMs = lastReportedPosition
        let durationMs = currentDurationMs
        
        Task {
            do {
                try await client.reportPlaybackState(
                    ratingKey: ratingKey,
                    state: .playing,
                    time: positionMs,
                    duration: durationMs,
                    type: "music"
                )
            } catch {
                // Silently fail timeline updates - they're not critical
                NSLog("PlexPlaybackReporter: Timeline update failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }
    }
}
