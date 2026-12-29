import AppKit
import MediaPlayer

/// Manages macOS Now Playing integration for Discord Music Presence and system media controls
/// Reports track metadata to MPNowPlayingInfoCenter and handles remote commands
class NowPlayingManager {
    
    // MARK: - Singleton
    
    static let shared = NowPlayingManager()
    static let artworkDidLoadNotification = Notification.Name("NowPlayingArtworkDidLoad")

    // MARK: - Properties
    
    /// Current artwork being displayed (cached to avoid reloading). Readable so a surface that
    /// appears *after* the load finished — a `.wal` skin's `<AlbumArt>`, which is created when the
    /// skin loads, not when the track starts — can show the art without waiting for the next track
    /// change to re-post `artworkDidLoadNotification`.
    private(set) var currentArtwork: NSImage? { didSet { artworkVersion += 1 } }
    /// Tells one cover from the next: a radio song's replaces the last under the same `currentTrackId`.
    private(set) var artworkVersion = 0
    private(set) var currentTrackId: UUID?

    /// Track id whose artwork fetch already returned nil. Without this, a track whose
    /// artwork can't be loaded (e.g. Plex art unreachable) would re-hit the network on
    /// every Now Playing update because `currentArtwork` stays nil — an unbounded fetch
    /// loop that churns connections. We only retry once the track actually changes.
    private var artworkFailedTrackId: UUID?

    /// Task for loading artwork asynchronously
    private var artworkLoadTask: Task<Void, Never>?

    /// Whether an artwork fetch is in flight. A `.wal` skin's `<AlbumArt>` polls
    /// `AlbumArtLayer.isLoading()` from its own timer to show a spinner while the cover arrives, so
    /// this has to be the real state of the one fetch this app runs, not a constant.
    var isLoadingArtwork: Bool { artworkLoadTask != nil }
    
    // MARK: - Initialization
    
    private init() {}
    
    // MARK: - Setup
    
    /// Call this from AppDelegate.applicationDidFinishLaunching
    func setup() {
        setupNotificationObservers()
        setupRemoteCommandCenter()
        NSLog("NowPlayingManager: Setup complete")
    }
    
    // MARK: - Notification Observers
    
    private func setupNotificationObservers() {
        // Track changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTrackDidChange(_:)),
            name: .audioTrackDidChange,
            object: nil
        )
        
        // Playback state changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePlaybackStateChanged(_:)),
            name: .audioPlaybackStateChanged,
            object: nil
        )

        // A radio song change keeps the station's track, so it has to reload the art itself.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStreamTitleChanged(_:)),
            name: RadioManager.streamMetadataDidChangeNotification,
            object: nil
        )
    }
    
    // MARK: - Notification Handlers
    
    @objc private func handleTrackDidChange(_ notification: Notification) {
        updateNowPlayingInfo(for: WindowManager.shared.audioEngine.playingTrack)
    }
    
    /// The new song's title and artist, and its cover, or the station's logo when the lookup finds none or the title
    /// is gone.
    @objc private func handleStreamTitleChanged(_ notification: Notification) {
        guard let track = WindowManager.shared.audioEngine.currentTrack,
              track.isRadioOrigin, track.id == currentTrackId else { return }
        // A cleared title posts no streamTitle; the old song's cover must still go.
        refreshRadioArtwork(for: track, streamTitle: notification.userInfo?["streamTitle"] as? String)
        // After it, so this finds the new cover's load under way and starts none of its own.
        updateNowPlayingInfo(for: WindowManager.shared.audioEngine.playingTrack)
    }

    @objc private func handlePlaybackStateChanged(_ notification: Notification) {
        guard let state = notification.userInfo?["state"] as? PlaybackState else { return }
        updatePlaybackState(state)
        
        // Also update elapsed time when state changes
        updateElapsedTime()
    }
    
    // MARK: - Now Playing Info Updates
    
    private func updateNowPlayingInfo(for track: Track?) {
        guard let track = track else {
            clearNowPlayingInfo()
            return
        }
        
        // Build now playing info dictionary
        var nowPlayingInfo: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPNowPlayingInfoPropertyPlaybackRate: NSNumber(value: 1.0),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: NSNumber(value: 1.0),
            MPNowPlayingInfoPropertyMediaType: NSNumber(value: MPNowPlayingInfoMediaType.audio.rawValue)
        ]
        
        // Artist (optional)
        if let artist = track.artist, !artist.isEmpty {
            nowPlayingInfo[MPMediaItemPropertyArtist] = artist
        }
        
        // Album (optional)
        if let album = track.album, !album.isEmpty {
            nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = album
        }
        
        // Duration
        if let duration = track.duration, duration > 0 {
            nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = NSNumber(value: duration)
        }
        
        // Elapsed time
        let currentTime = WindowManager.shared.audioEngine.currentTime
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = NSNumber(value: currentTime)
        
        // Preserve existing artwork if we already have it for this track
        if track.id == currentTrackId, let artwork = currentArtwork {
            let artworkItem = MPMediaItemArtwork(boundsSize: artwork.size) { _ in
                return artwork
            }
            nowPlayingInfo[MPMediaItemPropertyArtwork] = artworkItem
        }
        
        // Apply info immediately (artwork loaded async if not cached)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        
        // Update playback state
        let state = WindowManager.shared.audioEngine.state
        updatePlaybackState(state)
        
        // Load artwork asynchronously (will skip if already cached for this track)
        loadArtwork(for: track)
        
        NSLog("NowPlayingManager: Updated now playing - %@ by %@", track.title, track.artist ?? "Unknown")
    }
    
    private func updatePlaybackState(_ state: PlaybackState) {
        // CRITICAL: On macOS, must explicitly set playbackState
        // This is required for Control Center integration
        switch state {
        case .playing:
            MPNowPlayingInfoCenter.default().playbackState = .playing
        case .paused:
            MPNowPlayingInfoCenter.default().playbackState = .paused
        case .stopped:
            MPNowPlayingInfoCenter.default().playbackState = .stopped
        }
        
        // Update playback rate in info dictionary
        if var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo {
            nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = NSNumber(value: state == .playing ? 1.0 : 0.0)
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        }
    }
    
    private func updateElapsedTime() {
        guard var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        
        let currentTime = WindowManager.shared.audioEngine.currentTime
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = NSNumber(value: currentTime)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }
    
    private func clearNowPlayingInfo() {
        // Cancel any pending artwork load
        artworkLoadTask?.cancel()
        artworkLoadTask = nil
        currentArtwork = nil
        currentTrackId = nil
        artworkFailedTrackId = nil
        
        // Clear now playing
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped

        NotificationCenter.default.post(
            name: NowPlayingManager.artworkDidLoadNotification,
            object: nil,
            userInfo: ["image": NSNull(), "trackId": NSNull()]
        )

        NSLog("NowPlayingManager: Cleared now playing info")
    }
    
    // MARK: - Remote Command Center
    
    private func setupRemoteCommandCenter() {
        let commandCenter = MPRemoteCommandCenter.shared()
        
        // Play command
        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            self?.handlePlayCommand()
            return .success
        }
        
        // Pause command
        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            self?.handlePauseCommand()
            return .success
        }
        
        // Toggle play/pause
        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.handleTogglePlayPauseCommand()
            return .success
        }
        
        // Next track
        commandCenter.nextTrackCommand.isEnabled = true
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            self?.handleNextTrackCommand()
            return .success
        }
        
        // Previous track
        commandCenter.previousTrackCommand.isEnabled = true
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in
            self?.handlePreviousTrackCommand()
            return .success
        }
        
        // Seek (scrubbing)
        commandCenter.changePlaybackPositionCommand.isEnabled = true
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.handleSeekCommand(to: positionEvent.positionTime)
            return .success
        }
        
        NSLog("NowPlayingManager: Remote command center configured")
    }
    
    // MARK: - Command Handlers
    
    private func handlePlayCommand() {
        DispatchQueue.main.async {
            WindowManager.shared.audioEngine.play()
        }
    }
    
    private func handlePauseCommand() {
        DispatchQueue.main.async {
            WindowManager.shared.audioEngine.pause()
        }
    }
    
    private func handleTogglePlayPauseCommand() {
        DispatchQueue.main.async {
            let engine = WindowManager.shared.audioEngine
            if engine.state == .playing {
                engine.pause()
            } else {
                engine.play()
            }
        }
    }
    
    private func handleNextTrackCommand() {
        DispatchQueue.main.async {
            WindowManager.shared.audioEngine.next()
        }
    }
    
    private func handlePreviousTrackCommand() {
        DispatchQueue.main.async {
            WindowManager.shared.audioEngine.previous()
        }
    }
    
    private func handleSeekCommand(to position: TimeInterval) {
        DispatchQueue.main.async {
            WindowManager.shared.audioEngine.seek(to: position)
        }
    }
    
    // MARK: - Artwork Loading
    
    private func loadArtwork(for track: Track) {
        // A real track change must invalidate both the previous request and its failure
        // suppression. Do this before any early return so an older request cannot finish
        // and apply its artwork to the newly displayed track.
        if track.id != currentTrackId {
            cancelArtworkLoad()
            currentArtwork = nil
            currentTrackId = track.id
        }

        // Skip if artwork is already loaded or a request is already in flight.
        if currentArtwork != nil || artworkLoadTask != nil {
            return
        }

        // Skip if we already tried and failed for this track — otherwise every Now Playing
        // update re-fetches artwork over the network (currentArtwork stays nil on failure).
        if track.id == artworkFailedTrackId {
            return
        }

        startArtworkTask(for: track) { await self.artwork(for: track) }
    }

    /// A radio station's song changed: fetch the new song's cover, keeping the art shown until
    /// it arrives. The station's logo is the fallback.
    private func refreshRadioArtwork(for track: Track, streamTitle: String?) {
        cancelArtworkLoad()
        startArtworkTask(for: track) { await self.radioArtwork(for: track, streamTitle: streamTitle) }
    }

    /// Cancels the load in flight and forgets its failure, so the next load starts clean.
    private func cancelArtworkLoad() {
        artworkLoadTask?.cancel()
        artworkLoadTask = nil
        artworkFailedTrackId = nil
    }

    private func startArtworkTask(for track: Track, fetch: @escaping () async -> NSImage?) {
        let expectedTrackId = track.id

        artworkLoadTask = Task { [weak self] in
            guard let self = self else { return }

            let image = await fetch()

            // Check if cancelled
            guard !Task.isCancelled else { return }

            // Capture image value for MainActor closure (Swift 6 compatibility)
            let loadedImage = image

            // Update Now Playing with artwork on main thread
            await MainActor.run {
                // Guard against a track change, or a radio song change's reload, that occurred
                // while artwork was loading
                guard self.currentTrackId == expectedTrackId, !Task.isCancelled else { return }
                self.currentArtwork = loadedImage
                // Remember failures so we don't re-fetch this track's artwork on every
                // Now Playing update; a real track change resets this before loading.
                self.artworkFailedTrackId = (loadedImage == nil) ? expectedTrackId : nil
                self.artworkLoadTask = nil
                self.applyArtworkToNowPlaying(loadedImage)
            }
        }
    }

    private func artwork(for track: Track) async -> NSImage? {
        if track.isRadioOrigin {
            return await radioArtwork(for: track, streamTitle: RadioManager.shared.currentMetadataTitle)
        }
        if track.url.isFileURL {
            return await LocalArtwork.imageOrWeb(for: track)
        }
        if track.plexRatingKey != nil {
            // Plex track - load from server
            if let thumb = track.artworkThumb {
                NSLog("NowPlayingManager: Loading Plex artwork, thumb=%@", thumb.redactingSensitiveURLQueryItems)
                let image = await loadPlexArtwork(thumb: thumb)
                if image == nil {
                    NSLog("NowPlayingManager: Plex artwork load returned nil")
                }
                return image
            }
            NSLog("NowPlayingManager: Plex track has no artworkThumb")
            return nil
        }
        if let serverURL = track.serverArtworkURL(size: 400) {
            // Subsonic, Jellyfin or Emby track - load cover art
            return await loadServerArtwork(url: serverURL)
        }
        return await stationLogo(for: track)
    }

    /// The radio song's own cover; without one, the station's logo.
    private func radioArtwork(for track: Track, streamTitle: String?) async -> NSImage? {
        // Only an "Artist - Title" title names a song; a station ident or show does not.
        if let streamTitle, streamTitle.contains(" - "),
           let songArtwork = await LibraryArtwork.song(streamTitle: streamTitle) {
            return songArtwork
        }
        return await stationLogo(for: track)
    }

    /// A radio station's logo (`RadioStation.toTrack`), or any stream that names its cover by
    /// URL. The Art window shows it as the station's art.
    private func stationLogo(for track: Track) async -> NSImage? {
        guard AppDelegate.networkAllowed(), let thumb = track.artworkThumb, let url = URL(string: thumb),
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return NSImage(data: data)
    }
    
    private func applyArtworkToNowPlaying(_ image: NSImage?) {
        guard var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        
        if let image = image {
            // Create MPMediaItemArtwork from NSImage
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in
                return image
            }
            nowPlayingInfo[MPMediaItemPropertyArtwork] = artwork
            NSLog("NowPlayingManager: Applied artwork (%.0fx%.0f)", image.size.width, image.size.height)
        } else {
            nowPlayingInfo.removeValue(forKey: MPMediaItemPropertyArtwork)
        }
        
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo

        NotificationCenter.default.post(
            name: NowPlayingManager.artworkDidLoadNotification,
            object: nil,
            userInfo: ["image": image as Any, "trackId": currentTrackId as Any]
        )
    }

    // MARK: - Artwork Loading Helpers
    
    /// Load artwork from Plex server
    private func loadPlexArtwork(thumb: String) async -> NSImage? {
        guard let artworkURL = PlexManager.shared.artworkURL(thumb: thumb, size: 400) else {
            NSLog("NowPlayingManager: PlexManager.artworkURL returned nil for thumb=%@", thumb.redactingSensitiveURLQueryItems)
            return nil
        }
        
        NSLog("NowPlayingManager: Fetching Plex artwork from %@", artworkURL.redacted)
        
        do {
            var request = URLRequest(url: artworkURL)
            if let headers = PlexManager.shared.streamingHeaders {
                for (key, value) in headers {
                    request.setValue(value, forHTTPHeaderField: key)
                }
            }
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                NSLog("NowPlayingManager: Plex artwork response is not HTTP")
                return nil
            }
            
            NSLog("NowPlayingManager: Plex artwork HTTP status=%d, size=%d bytes", httpResponse.statusCode, data.count)
            
            guard httpResponse.statusCode == 200 else {
                return nil
            }
            
            let image = NSImage(data: data)
            if image == nil {
                NSLog("NowPlayingManager: Failed to create NSImage from Plex artwork data")
            }
            return image
        } catch {
            NSLog("NowPlayingManager: Failed to load Plex artwork: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return nil
        }
    }
    
    /// Load cover art from a Subsonic, Jellyfin or Emby server
    private func loadServerArtwork(url: URL) async -> NSImage? {
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else { return nil }
            return NSImage(data: data)
        } catch {
            NSLog("NowPlayingManager: Failed to load server artwork: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            return nil
        }
    }

    // MARK: - Periodic Time Update

    /// Call this periodically (e.g., every second) to keep elapsed time in sync
    /// Optional: Hook into existing time update timer in AudioEngine if more precision needed
    func periodicTimeUpdate() {
        updateElapsedTime()
    }
}
