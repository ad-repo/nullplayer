import Foundation
import AppKit
import AVFoundation
import NullPlayerCore

/// The periodic device-discovery refresh cycle in `CastManager` and `ChromecastManager` logs every
/// few seconds for the life of the app. Off by default; set `NULLPLAYER_CAST_DISCOVERY_LOG` to
/// re-enable it.
let castDiscoveryLog = EnvGatedLog("NULLPLAYER_CAST_DISCOVERY_LOG")

/// Unified manager for all casting functionality
/// Coordinates Chromecast, Sonos, and DLNA device discovery and playback
class CastManager {

    static weak var cliAudioEngine: AudioEngine?

    var resolvedAudioEngine: AudioEngine {
        if AudioEngine.isHeadless, let cliEngine = CastManager.cliAudioEngine {
            return cliEngine
        }
        return WindowManager.shared.audioEngine
    }

    // MARK: - Singleton

    static let shared = CastManager()
    
    // MARK: - Notifications
    
    static let devicesDidChangeNotification = Notification.Name("CastDevicesDidChange")
    static let sessionDidChangeNotification = Notification.Name("CastSessionDidChange")
    static let playbackStateDidChangeNotification = Notification.Name("CastPlaybackStateDidChange")
    static let trackChangeLoadingNotification = Notification.Name("CastTrackChangeLoading")
    static let errorNotification = Notification.Name("CastError")
    /// An audio cast has nothing more to play: its queue ran out, or it was stopped at the device. Never posted
    /// for a pause or between songs. The session can still be there (Sonos and Plex players keep it).
    static let audioCastDidEndNotification = Notification.Name("CastAudioDidEnd")

    /// Posts a cast notification on the main thread, dispatching asynchronously if called from a background thread.
    /// ChromecastManager and UPnPManager are not @MainActor, so their notification posts would otherwise
    /// arrive on background threads and crash any observer that touches AppKit.
    static func postNotificationOnMain(name: Notification.Name, userInfo: [AnyHashable: Any]? = nil) {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
            }
        }
    }

    // MARK: - Sub-managers
    
    private let chromecastManager = ChromecastManager.shared
    private let upnpManager = UPnPManager.shared
    let plexPlayerManager = PlexPlayerManager.shared
    
    // MARK: - Properties
    
    /// Rooms selected for Sonos casting (UDNs) - used before casting starts
    var selectedSonosRooms: Set<String> = []

    /// Preferred Chromecast/DLNA device for video casting (device ID, persisted)
    private(set) var preferredVideoCastDeviceID: String? = UserDefaults.standard.string(forKey: "preferredVideoCastDeviceID")

    /// The preferred video cast device if it is currently discoverable and supports video.
    /// Falls back to the first available video-capable device if preferred is offline.
    var preferredVideoCastDevice: CastDevice? {
        let devices = discoveredDevices.filter { $0.supportsVideo }
        if let id = preferredVideoCastDeviceID, let match = devices.first(where: { $0.id == id }) {
            return match
        }
        return devices.first
    }

    /// Set the preferred video device. Ignores discovered devices that don't support video.
    /// Posts sessionDidChangeNotification so menus refresh.
    func setPreferredVideoCastDevice(_ deviceID: String?) {
        if let deviceID,
           let matchedDevice = discoveredDevices.first(where: { $0.id == deviceID }),
           !matchedDevice.supportsVideo {
            return
        }
        preferredVideoCastDeviceID = deviceID
        UserDefaults.standard.set(deviceID, forKey: "preferredVideoCastDeviceID")
        CastManager.postNotificationOnMain(name: Self.sessionDidChangeNotification)
    }

    #if DEBUG
    private var _debugDiscoveredDevices: [CastDevice]?
    private var _debugActiveSession: CastSession?
    #endif
    
    /// All discovered cast devices, grouped by type
    var discoveredDevices: [CastDevice] {
        #if DEBUG
        if let _debugDiscoveredDevices {
            return _debugDiscoveredDevices
        }
        #endif
        var all: [CastDevice] = []
        all.append(contentsOf: chromecastManager.devices)
        all.append(contentsOf: upnpManager.devices)
        all.append(contentsOf: plexPlayerManager.discovery.devices)
        return all
    }
    
    /// Chromecast devices only
    var chromecastDevices: [CastDevice] {
        chromecastManager.devices
    }
    
    /// Sonos devices only
    var sonosDevices: [CastDevice] {
        upnpManager.devices.filter { $0.type == .sonos }
    }
    
    /// DLNA TV devices only
    var dlnaTVDevices: [CastDevice] {
        upnpManager.devices.filter { $0.type == .dlnaTV }
    }
    
    // MARK: - Sonos Grouping
    
    /// All individual Sonos zones (for grouping UI)
    var allSonosZones: [UPnPManager.SonosZoneSummary] {
        upnpManager.allSonosZones
    }
    
    /// Current Sonos group topology (for grouping UI)
    var sonosGroups: [UPnPManager.SonosGroupSummary] {
        upnpManager.sonosGroups
    }
    
    /// Get zone name by UDN
    func sonosZoneName(for udn: String) -> String? {
        upnpManager.zoneName(for: udn)
    }
    
    /// Unique Sonos rooms for simplified grouping UI
    var sonosRooms: [UPnPManager.SonosRoomSummary] {
        upnpManager.sonosRooms
    }
    
    /// Join a Sonos speaker to a group
    /// - Parameters:
    ///   - zoneUDN: The UDN of the zone to join
    ///   - coordinatorUDN: The UDN of the group coordinator
    func joinSonosToGroup(zoneUDN: String, coordinatorUDN: String) async throws {
        try await upnpManager.joinSonosZone(zoneUDN, toCoordinator: coordinatorUDN)
    }
    
    /// Make a Sonos speaker standalone (leave its group)
    /// - Parameter zoneUDN: The UDN of the zone to make standalone
    func unjoinSonos(zoneUDN: String) async throws {
        try await upnpManager.unjoinSonosZone(zoneUDN)
    }
    
    /// Refresh Sonos group topology
    func refreshSonosGroups() async {
        await upnpManager.refreshSonosGroupTopology()
    }
    
    /// Get UDNs of all rooms currently in the active Sonos cast group.
    /// Returns empty array if not casting to Sonos.
    func getRoomsInActiveCastGroup() -> [String] {
        guard let targetUDN = activeSession?.device.id,
              activeSession?.device.type == .sonos else { return [] }
        let rooms = sonosRooms
        return rooms.filter { room in
            // Direct match: this room is the cast target (coordinator)
            room.id == targetUDN ||
            // This room's coordinator is the cast target
            room.groupCoordinatorUDN == targetUDN ||
            // This room IS a coordinator and the cast target is in its group
            (room.isGroupCoordinator && rooms.first(where: { $0.id == targetUDN })?.groupCoordinatorUDN == room.id)
        }.map { $0.id }
    }
    
    /// Transfer an active Sonos cast from the current coordinator to a different room.
    /// Called when the user unchecks the coordinator while other rooms remain in the group.
    /// There will be a brief (~1-2s) playback interruption during the transfer.
    ///
    /// - Parameters:
    ///   - oldCoordinatorUDN: UDN of the current coordinator being removed
    ///   - newCoordinatorUDN: UDN of the room to become the new coordinator
    ///   - otherRoomUDNs: UDNs of additional rooms to join to the new coordinator (may be empty)
    func transferSonosCast(fromCoordinator oldCoordinatorUDN: String, toRoom newCoordinatorUDN: String, otherRooms otherRoomUDNs: [String]) async throws {
        NSLog("CastManager: Transferring cast from %@ to %@ (other rooms: %@)",
              oldCoordinatorUDN, newCoordinatorUDN, otherRoomUDNs.joined(separator: ", "))
        
        // 1. Save session state before tearing anything down
        guard let session = upnpManager.activeSession,
              let savedURL = session.currentURL,
              let savedMetadata = session.metadata else {
            NSLog("CastManager: Transfer failed - no active session or missing URL/metadata")
            await stopCasting()
            throw CastError.sessionNotActive
        }
        
        // Get accurate position by polling Sonos directly (more reliable than local timer)
        var savedPosition: TimeInterval = 0
        if let pollResult = await upnpManager.pollSonosPlaybackState() {
            savedPosition = pollResult.position
        }
        NSLog("CastManager: Saved state - URL: %@, position: %.1f", savedURL.redacted, savedPosition)
        
        // 2. Stop polling and topology refresh to prevent interference during swap
        stopSonosPolling()
        stopTopologyRefresh()
        consecutiveFireAndForgetFailures = 0
        
        // 3. Make old coordinator standalone (leaves group, stops its playback)
        // This also stops playback on all grouped members since they were following the coordinator
        do {
            try await unjoinSonos(zoneUDN: oldCoordinatorUDN)
            NSLog("CastManager: Old coordinator %@ is now standalone", oldCoordinatorUDN)
        } catch {
            NSLog("CastManager: Failed to make old coordinator standalone: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            // Continue anyway - the cast to new coordinator may still work
        }
        
        // 4. Clear old session without sending Stop (old coordinator is already standalone)
        upnpManager.disconnectSession()
        
        // 5. Create CastDevice for new coordinator from zone info
        guard let newDevice = upnpManager.sonosCastDevice(forZoneUDN: newCoordinatorUDN) else {
            NSLog("CastManager: Transfer failed - could not find device for zone %@", newCoordinatorUDN)
            // Fall back to full stop - old coordinator already standalone, just clean up
            await stopCasting()
            throw CastError.playbackFailed("Could not find Sonos device for room")
        }
        NSLog("CastManager: New coordinator device: %@ (%@:%d)", newDevice.name, newDevice.address, newDevice.port)
        
        // 6. Cast to new coordinator
        // Since we cleared activeSession in step 4, cast(to:) won't call stopCasting()
        do {
            try await cast(to: newDevice, url: savedURL, metadata: savedMetadata, startPosition: savedPosition)
            NSLog("CastManager: Transfer successful - now casting to %@", newDevice.name)
        } catch {
            NSLog("CastManager: Transfer cast failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            // Clean up whatever partial state exists
            await stopCasting()
            throw error
        }
        
        // 7. Join other remaining rooms to the new coordinator
        if !otherRoomUDNs.isEmpty {
            try? await Task.sleep(nanoseconds: 500_000_000) // 0.5s for cast to establish
            for udn in otherRoomUDNs {
                do {
                    NSLog("CastManager: Joining room %@ to new coordinator %@", udn, newDevice.id)
                    try await joinSonosToGroup(zoneUDN: udn, coordinatorUDN: newDevice.id)
                    try? await Task.sleep(nanoseconds: 200_000_000) // 0.2s between joins
                } catch {
                    NSLog("CastManager: Failed to join room %@ to new group: %@", udn, error.localizedDescription.redactingSensitiveURLQueryItems)
                    // Non-fatal: continue with other rooms
                }
            }
        }
        
        // 8. Refresh topology to update group state
        await refreshSonosGroups()
        NSLog("CastManager: Transfer complete")
    }
    
    /// Resolved output device name for play-history recording: the active cast
    /// target when casting, otherwise the local CoreAudio output.
    static var currentPlaybackDeviceName: String {
        if let name = CastManager.shared.activeSession?.device.name {
            return name
        }
        return AudioOutputManager.shared.currentDeviceDisplayName
    }

    /// Current active cast session (if any)
    var activeSession: CastSession? {
        #if DEBUG
        if let session = _debugActiveSession {
            return session
        }
        #endif
        // A visualization cast holds a manager's session but the local engine stays the source.
        if VisualizationCast.ownsCastManagers { return nil }
        if let session = chromecastManager.activeSession, session.state != .idle {
            return session
        }
        if let session = upnpManager.activeSession, session.state != .idle {
            return session
        }
        if let session = plexPlayerManager.activeSession, session.state != .idle {
            return session
        }
        return nil
    }
    
    /// Whether casting is currently active
    var isCasting: Bool {
        activeSession?.state == .casting
    }

    /// True when the current cast target is a Sonos device.
    var isCastingToSonos: Bool {
        activeSession?.device.type == .sonos
    }

    /// Current cast target (audio, video, or none)
    var currentCast: CurrentCast {
        guard let session = activeSession else { return .none }
        return session.metadata?.mediaType == .video ? .video : .audio
    }

    var isVideoCasting: Bool {
        if case .video = currentCast { return true }
        return false
    }

    /// Title of the video being cast (for main window display when casting from menu)
    private(set) var videoCastTitle: String?
    
    /// Duration of the video being cast (for seek calculations)
    private(set) var videoCastDuration: TimeInterval = 0

    /// Current video cast playback time (interpolated)
    var videoCastCurrentTime: TimeInterval {
        guard case .video = currentCast, let session = activeSession else { return 0 }
        if let startDate = session.playbackStartDate {
            let elapsed = Date().timeIntervalSince(startDate)
            let current = session.position + elapsed
            // Only clamp if we have a known duration (prevents returning 0 for unknown durations)
            if videoCastDuration > 0 {
                return min(current, videoCastDuration)
            }
            return current
        }
        return session.position
    }
    
    /// Whether video cast is playing (not paused)
    private(set) var isVideoCastPlaying: Bool = false

    /// Set to true when the Chromecast reports its first PLAYING or BUFFERING status.
    /// Guards the IDLE → stopCasting path so the initial post-connect IDLE (which arrives
    /// before the LOAD command is processed) doesn't trigger a premature teardown.
    private var chromecastHasSeenActivePlayback: Bool = false

    /// Set to true when Sonos reports PLAYING for the current track.
    /// Startup can legitimately report TRANSITIONING and even STOPPED at t=0 while it is
    /// opening the proxy URL, so do not treat STOPPED as an external end until playback
    /// has been observed or the startup grace has elapsed.
    private var sonosHasSeenActivePlayback: Bool = false
    private var sonosTrackStartDate: Date?
    private let sonosStartupStopGraceInterval: TimeInterval = 25.0

    /// Tolerance (seconds) below the track duration within which a Sonos STOPPED counts as a
    /// natural end-of-track finish rather than an external stop (GH #415).
    private let sonosNaturalFinishTolerance: TimeInterval = 6.0
    /// Plex-backed FLAC can make Sonos reach physical EOF several seconds before the duration it
    /// continues to report after a near-end seek. Remember that seek briefly so the resulting
    /// STOPPED is treated as EOF rather than an external pause.
    @MainActor private var sonosRecentSeek: (session: CastSession, target: TimeInterval, requestedAt: Date)?
    private let sonosNearEndSeekWindow: TimeInterval = 30.0
    private let sonosPostSeekStopGraceInterval: TimeInterval = 12.0
    /// Durable app-initiated Stop intent. Unlike a timeout, this survives repeated STOPPED polls and
    /// a stale PLAYING poll that raced the multi-second Stop SOAP request.
    @MainActor private var sonosLocalStopState = SonosLocalStopState()

    /// Coalesces Sonos/UPnP volume commands so a fast slider drag lands monotonically (GH #414).
    @MainActor
    private lazy var sonosVolumeCoalescer = SonosVolumeCoalescer(
        send: { [weak self] percent in await self?.sendUPnPVolume(percent) ?? false },
        currentKey: { [weak self] in self?.upnpManager.activeSession?.device.id }
    )

    @MainActor private var sonosGroupSnapshot = SonosGroupSnapshotPolicy()

    /// The coalescer's single-flight send. A Sonos group send first re-captures the room ratio
    /// when `SonosGroupSnapshotPolicy` says it may be stale.
    @MainActor
    private func sendUPnPVolume(_ percent: Int) async -> Bool {
        guard let device = upnpManager.activeSession?.device else { return false }
        if device.type == .sonos, sonosGroupSnapshot.claimSnapshot(key: device.id, now: Date()),
           (try? await upnpManager.snapshotSonosGroupVolume()) == nil {
            sonosGroupSnapshot.invalidate()
        }
        guard (try? await upnpManager.setVolume(percent, retries: 0)) != nil else { return false }
        sonosGroupSnapshot.groupVolumeSent(key: device.id, percent: percent, at: Date())
        return true
    }

    /// Writes one room's own volume. The group ratio has changed, so the next group send snapshots.
    @MainActor
    func setSonosRoomVolume(_ volume: Int, roomUDN: String) async throws {
        defer { sonosGroupSnapshot.invalidate() }   // a failed write may still have landed
        try await upnpManager.setSonosRoomVolume(volume, roomUDN: roomUDN)
    }

    /// Classify a Sonos STOPPED transport report as a natural end-of-track finish (advance) vs an
    /// external/intended stop (pause). Pure and side-effect-free so it can be unit-tested (GH #415).
    ///
    /// - `locallyStopped`: an app-initiated Stop is in its grace window — never a natural finish.
    /// - The `expectedDuration * 0.5` floor stops a very short track (duration ≤ ~2×tolerance) from
    ///   classifying an early STOPPED as a finish; on normal-length tracks the floor never binds.
    static func sonosStopIsNaturalFinish(position: TimeInterval,
                                         expectedDuration: TimeInterval,
                                         tolerance: TimeInterval,
                                         locallyStopped: Bool) -> Bool {
        guard !locallyStopped, expectedDuration > 0 else { return false }
        return position >= expectedDuration - tolerance
            && position >= expectedDuration * 0.5
    }

    /// Some Sonos renderers reach physical EOF early after seeking near the end of a Plex FLAC.
    /// Keep this exception tightly correlated to the recent seek instead of widening the ordinary
    /// natural-finish tolerance, which would turn genuine external stops into playlist advances.
    static func sonosStopFollowsNearEndSeek(position: TimeInterval,
                                            expectedDuration: TimeInterval,
                                            seekTarget: TimeInterval,
                                            elapsedSinceSeek: TimeInterval,
                                            nearEndWindow: TimeInterval,
                                            stopGraceInterval: TimeInterval) -> Bool {
        guard expectedDuration > 0,
              nearEndWindow > 0,
              elapsedSinceSeek >= 0,
              elapsedSinceSeek <= stopGraceInterval else { return false }
        let nearEndThreshold = max(expectedDuration - nearEndWindow, expectedDuration * 0.5)
        return seekTarget >= nearEndThreshold && position >= seekTarget - 1.0
    }

    /// Consecutive Sonos poll failures — used to detect dead sessions (e.g., after speaker reboot)
    @MainActor private var consecutiveSonosPollFailures = 0
    private let maxConsecutiveSonosPollFailures = 3   // 3 × 5s poll interval ≈ 15s before teardown

    /// Timer for updating main window with video cast progress
    private var videoCastUpdateTimer: Timer?
    
    /// Start the video cast update timer (updates main window with progress)
    /// Note: Timer only updates UI after first status received from Chromecast
    private func startVideoCastUpdateTimer() {
        videoCastUpdateTimer?.invalidate()
        videoCastUpdateTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, case .video = self.currentCast else { return }
            // Don't update UI until we've received first status from Chromecast
            // This prevents showing stale/incorrect time before sync
            guard self.activeSession?.state != .loaded else { return }
            let current = self.videoCastCurrentTime
            let duration = self.videoCastDuration
            if !AudioEngine.isHeadless {
                WindowManager.shared.videoDidUpdateTime(current: current, duration: duration)
            }
        }
        // Don't fire immediately - wait for first Chromecast status update
    }
    
    /// Stop the video cast update timer
    private func stopVideoCastUpdateTimer() {
        videoCastUpdateTimer?.invalidate()
        videoCastUpdateTimer = nil
    }
    
    /// Discovery state
    private(set) var isDiscovering: Bool = false

    /// Discovery refresh timer (60s periodic device refresh while discovery is active)
    private var discoveryRefreshTimer: Timer?

    /// Idle timeout timer — stops discovery 5 minutes after last cast menu open (if not casting)
    private var discoveryIdleTimer: Timer?
    
    /// Generation counter for track casting - incremented on each castNewTrack call
    /// Used to detect and discard stale operations when user rapidly changes tracks
    /// Access must be synchronized - use MainActor for safety
    @MainActor private(set) var castTrackGeneration: Int = 0

    /// Replacement casts (`castNewTrack`) still in progress. While one runs, the device's STOPPED for the
    /// song it is leaving is not a stop: the engine's clock is not yet on the new song's start.
    @MainActor private var castReplacementsPending = 0
    
    /// Whether a track cast operation is in progress (for UI loading state)
    /// This is used by AudioEngine to block rapid clicks during local file casting
    @MainActor var isCastingTrackChange: Bool = false
    
    /// The track currently being cast (for UI display during loading)
    @MainActor var pendingCastTrack: Track?
    
    /// Check if a local file cast is in progress (synchronous, must be called from main thread)
    /// Used by AudioEngine to block rapid clicks during local file casting
    func isLocalFileCastInProgress() -> Bool {
        // This must be called from main thread
        assert(Thread.isMainThread, "isLocalFileCastInProgress must be called from main thread")
        return MainActor.assumeIsolated { isCastingTrackChange }
    }
    
    /// Timestamp of last refresh (for UI feedback)
    private(set) var lastRefreshTime: Date?
    
    /// Whether a refresh is currently in progress
    private(set) var isRefreshing: Bool = false

    /// Inflight task chain for serializing cast operations
    @MainActor private var inflight: Task<Void, Error>? = nil

    @MainActor
    func enqueueInflight(_ operation: @escaping @MainActor () async throws -> Void) -> Task<Void, Error> {
        let previous = inflight
        let task = Task { @MainActor () throws -> Void in
            try? await previous?.value
            try await operation()
        }
        inflight = task
        return task
    }

    // MARK: - Initialization
    
    /// Timer for polling Sonos playback state during active casting
    private var sonosPollingTimer: Timer?
    
    /// Timer for periodic Sonos group topology refresh during casting
    private var topologyRefreshTimer: Timer?
    
    /// Consecutive fire-and-forget command failures (for error surfacing)
    private var consecutiveFireAndForgetFailures = 0
    private let maxConsecutiveFailures = 3
    
    private init() {
        // Subscribe to Chromecast status updates for position syncing
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleChromecastMediaStatusUpdate),
            name: ChromecastManager.mediaStatusDidUpdateNotification,
            object: nil
        )
        
        // Subscribe to sleep/wake notifications (Fix 8)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleWillSleep),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }
    
    deinit {
        discoveryRefreshTimer?.invalidate()
        discoveryIdleTimer?.invalidate()
        sonosPollingTimer?.invalidate()
        topologyRefreshTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    
    // MARK: - Chromecast Status Updates

    @MainActor
    private func restoreChromecastLoadedStateAfterLoad(_ session: CastSession) {
        guard !chromecastHasSeenActivePlayback else { return }
        session.state = .loaded
    }
    
    /// Handle media status updates from Chromecast for position syncing
    @objc private func handleChromecastMediaStatusUpdate(_ notification: Notification) {
        guard let status = notification.userInfo?["status"] as? CastMediaStatus else { return }
        
        // Dispatch to main thread for thread safety - NotificationCenter may deliver off main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            // Only process if we're actively casting
            guard self.currentCast != .none else { return }

            let isPlaying = status.playerState == .playing
            let isBuffering = status.playerState == .buffering
            NSLog("CastManager: Chromecast status — state=%@ t=%.1f currentCast=%@",
                  String(describing: status.playerState), status.currentTime,
                  String(describing: self.currentCast))

            // Update video cast tracking if video casting
            if case .video = self.currentCast {
                // Sync position from Chromecast
                self.activeSession?.position = status.currentTime

                if isBuffering {
                    let isFirstActive = !self.chromecastHasSeenActivePlayback
                    NSLog("CastManager: Chromecast video BUFFERING — hasSeenActive=%@ isFirstActive=%@",
                          self.chromecastHasSeenActivePlayback ? "true" : "false",
                          isFirstActive ? "true" : "false")
                    self.chromecastHasSeenActivePlayback = true
                    self.activeSession?.state = .casting
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false
                    self.isVideoCastPlaying = false
                    if isFirstActive {
                        if !AudioEngine.isHeadless {
                            WindowManager.shared.videoDidUpdateTime(current: self.videoCastCurrentTime, duration: self.videoCastDuration)
                        }
                    }
                } else if isPlaying {
                    let isFirstActive = !self.chromecastHasSeenActivePlayback
                    NSLog("CastManager: Chromecast video PLAYING — hasSeenActive=%@ isFirstActive=%@",
                          self.chromecastHasSeenActivePlayback ? "true" : "false",
                          isFirstActive ? "true" : "false")
                    self.chromecastHasSeenActivePlayback = true
                    self.activeSession?.state = .casting
                    self.activeSession?.playbackStartDate = Date()
                    self.activeSession?.isPlaying = true
                    self.isVideoCastPlaying = true
                    if isFirstActive {
                        if !AudioEngine.isHeadless {
                            WindowManager.shared.videoDidUpdateTime(current: self.videoCastCurrentTime, duration: self.videoCastDuration)
                        }
                    }
                } else {
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false
                    self.isVideoCastPlaying = false

                    // Only treat IDLE as "cast ended" after we've seen at least one PLAYING or
                    // BUFFERING status. The Chromecast sends an initial IDLE immediately after
                    // connecting, before the LOAD command is processed — that must be ignored.
                    // IDLE with idleReason ERROR is the receiver rejecting the media, at any point.
                    // `.error` marks it handled: status polls keep arriving until the teardown lands.
                    if status.playerState == .idle && status.idleReason == "ERROR" {
                        guard self.activeSession?.state != .error else { return }
                        NSLog("CastManager: Chromecast video IDLE/ERROR — receiver rejected the media, stopping cast")
                        self.activeSession?.state = .error
                        self.postError(.playbackFailed("the cast device could not play this video"))
                        Task { await self.stopCasting() }
                    } else if status.playerState == .idle && self.chromecastHasSeenActivePlayback {
                        NSLog("CastManager: Chromecast video IDLE after active playback — stopping cast (hasSeenActive=true)")
                        self.chromecastHasSeenActivePlayback = false
                        Task { await self.stopCasting() }
                    } else if status.playerState == .idle {
                        NSLog("CastManager: Chromecast video IDLE ignored — hasSeenActive=false (pre-load IDLE)")
                    } else {
                        NSLog("CastManager: Chromecast video state=%@ — not PLAYING/BUFFERING/IDLE, hasSeenActive=%@",
                              String(describing: status.playerState),
                              self.chromecastHasSeenActivePlayback ? "true" : "false")
                    }
                }

                // Update duration if provided
                if let duration = status.duration, duration > 0 {
                    self.videoCastDuration = duration
                }
            } else if self.currentCast == .audio {
                // Audio casting - forward position sync to AudioEngine
                // Use currentCast (not isCasting) so we handle the .loaded phase too:
                // isCasting requires .casting state, but audio starts in .loaded
                // Update session position (mirrors what video branch does) so currentTime
                // getter can interpolate correctly from session.position + playbackStartDate
                self.activeSession?.position = status.currentTime
                if isPlaying && !isBuffering {
                    if self.activeSession?.isPlaying != true {
                        NSLog("CastManager: Chromecast audio → PLAYING t=%.1f hasSeenActive=%@",
                              status.currentTime, self.chromecastHasSeenActivePlayback ? "true" : "false")
                    }
                    self.chromecastHasSeenActivePlayback = true
                    if self.activeSession?.state == .loaded {
                        NSLog("CastManager: first Chromecast audio PLAYING status - transitioning .loaded → .casting")
                    }
                    self.activeSession?.state = .casting
                    self.activeSession?.playbackStartDate = Date()
                    self.activeSession?.isPlaying = true
                } else if isBuffering {
                    if self.activeSession?.isPlaying != false {
                        NSLog("CastManager: Chromecast audio → BUFFERING t=%.1f hasSeenActive=%@",
                              status.currentTime, self.chromecastHasSeenActivePlayback ? "true" : "false")
                    }
                    self.chromecastHasSeenActivePlayback = true
                    if self.activeSession?.state == .loaded {
                        NSLog("CastManager: first Chromecast audio BUFFERING status - transitioning .loaded → .casting")
                    }
                    self.activeSession?.state = .casting
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false
                } else if status.playerState == .idle {
                    NSLog("CastManager: Chromecast audio IDLE — hasSeenActive=%@",
                          self.chromecastHasSeenActivePlayback ? "true" : "false")
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false
                    if self.chromecastHasSeenActivePlayback {
                        NSLog("CastManager: Chromecast audio IDLE after active playback — stopping cast")
                        self.chromecastHasSeenActivePlayback = false
                        Task { await self.stopCasting() }
                    } else {
                        NSLog("CastManager: Chromecast audio IDLE ignored — hasSeenActive=false (pre-load IDLE)")
                    }
                } else {
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false
                }

                self.resolvedAudioEngine.updateCastPosition(
                    currentTime: status.currentTime,
                    isPlaying: isPlaying,
                    isBuffering: isBuffering
                )
            }
        }
    }
    
    // MARK: - Discovery
    
    /// Start discovering cast devices on the network (lazy — called on demand when cast menu opens)
    func startDiscovery() {
        guard !isDiscovering else {
            // Already discovering — reset idle timeout so discovery stays alive
            resetDiscoveryIdleTimer()
            return
        }

        NSLog("CastManager: Starting device discovery...")
        isDiscovering = true

        chromecastManager.startDiscovery()
        upnpManager.startDiscovery()
        plexPlayerManager.discovery.start()

        // Start periodic refresh if not already running
        if discoveryRefreshTimer == nil {
            discoveryRefreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                // Avoid discovery restart bursts during active playback, which can
                // compete with high-throughput SMB/NAS reads or streaming on weaker WiFi links.
                let engine = self.resolvedAudioEngine
                if let skipReason = Self.discoveryRefreshSkipReason(
                    playbackState: engine.state,
                    isCastingActive: engine.isCastingActive,
                    isRadioActive: RadioManager.shared.isActive,
                    currentTrack: engine.currentTrack
                ) {
                    castDiscoveryLog("CastManager: Skipping discovery refresh - %@", skipReason)
                    return
                }
                self.refreshDevices()
            }
        }

        // Schedule idle timeout — stop discovery after 5 minutes if not casting
        resetDiscoveryIdleTimer()
    }

    /// Stop discovering devices
    func stopDiscovery() {
        guard isDiscovering, !isCasting else { return }
        castDiscoveryLog("CastManager: Stopping device discovery (idle)")
        isDiscovering = false

        chromecastManager.stopDiscovery()
        upnpManager.stopDiscovery()
        plexPlayerManager.discovery.stop()

        discoveryRefreshTimer?.invalidate()
        discoveryRefreshTimer = nil
        discoveryIdleTimer?.invalidate()
        discoveryIdleTimer = nil
    }

    private func resetDiscoveryIdleTimer() {
        discoveryIdleTimer?.invalidate()
        discoveryIdleTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in
            self?.stopDiscovery()
        }
    }

    static func discoveryRefreshSkipReason(playbackState: PlaybackState,
                                           isCastingActive: Bool,
                                           isRadioActive: Bool,
                                           currentTrack: Track?) -> String? {
        guard playbackState == .playing,
              !isCastingActive,
              !isRadioActive else {
            return nil
        }

        guard let currentTrack else {
            return "audio is playing"
        }

        switch currentTrack.playHistorySource {
        case .local, .youtube:
            return "local audio is playing"
        case .radio:
            return "radio stream is playing"
        case .plex, .subsonic, .jellyfin, .emby:
            return "\(currentTrack.playHistorySource.displayName) streaming audio is playing"
        }
    }
    
    /// Refresh device list (restart discovery)
    /// Keeps existing devices visible - doesn't clear until new devices are found
    func refreshDevices() {
        castDiscoveryLog("CastManager: Refreshing devices...")
        
        isRefreshing = true
        lastRefreshTime = Date()
        
        // Stop discovery (closes sockets/browsers)
        // DON'T clear existing devices - keep them visible throughout refresh
        chromecastManager.stopDiscovery()
        upnpManager.stopDiscovery()
        plexPlayerManager.discovery.stop()
        isDiscovering = false
        
        // Reset only the internal discovery state (pending descriptions, etc.)
        // but keep the visible device lists intact
        upnpManager.resetDiscoveryState()
        
        // Wait 2s for clean socket shutdown before restarting
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self else { return }
            castDiscoveryLog("CastManager: Restarting discovery after refresh delay")
            
            self.isDiscovering = true
            self.chromecastManager.startDiscovery()
            self.upnpManager.startDiscovery()
            self.plexPlayerManager.discovery.start()
        }
        
        // Post-refresh discovery boosts
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
            guard let self = self, self.isDiscovering else { return }
            castDiscoveryLog("CastManager: Sending discovery boost at +10s")
            self.upnpManager.sendDiscoveryBoost()
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 15.0) { [weak self] in
            guard let self = self else { return }
            // Always clear refreshing flag, regardless of discovery state
            self.isRefreshing = false
            
            if self.isDiscovering {
                castDiscoveryLog("CastManager: Sending discovery boost at +15s")
                self.upnpManager.sendDiscoveryBoost()
            }
            castDiscoveryLog("CastManager: Refresh complete")
        }
    }
    
    /// Get the number of seconds since last refresh
    var secondsSinceLastRefresh: Int? {
        guard let lastRefresh = lastRefreshTime else { return nil }
        return Int(Date().timeIntervalSince(lastRefresh))
    }
    
    // MARK: - Casting
    
    /// Cast media to a device
    /// - Parameters:
    ///   - device: The target cast device
    ///   - url: The media URL to cast
    ///   - metadata: Metadata about the media
    ///   - startPosition: Optional position to start from (for resuming playback)
    func cast(to device: CastDevice, url: URL, metadata: CastMetadata, startPosition: TimeInterval = 0) async throws {
        NSLog("CastManager: Casting to %@ (%@), start position: %.1f", device.name, device.type.displayName, startPosition)

        let task = await enqueueInflight { [self] in
            try await self._castCore(to: device, url: url, metadata: metadata, startPosition: startPosition)
        }

        try await task.value
    }

    /// Core cast implementation. Call only from inside an already serialized inflight operation.
    private func _castCore(to device: CastDevice, url: URL, metadata: CastMetadata, startPosition: TimeInterval = 0) async throws {
        // Seam: a normal cast takes the managers back from a visualization cast (`VisualizationCast`);
        // a no-op when none is running.
        await VisualizationCast.shared.stop()
        let supersededVideoCast: Bool

        // If media type changed (audio to video or vice versa), do clean teardown
        if let session = activeSession, session.metadata?.mediaType != metadata.mediaType {
            NSLog("CastManager: Media type mismatch - current: %@, incoming: %@; performing teardown",
                  session.metadata?.mediaType.rawValue ?? "nil", metadata.mediaType.rawValue)
            supersededVideoCast = session.metadata?.mediaType == .video
            await _stopCastingAndAwaitTeardownCore()
        } else {
            supersededVideoCast = false
        }

        // Disconnect from any remaining existing session
        if activeSession != nil {
            await _stopCastingCore()
        }

        // Pause local playback before casting
        await MainActor.run {
            pauseLocalPlayback()
        }
        
        // Connect and cast based on device type
        switch device.type {
        case .chromecast:
            NSLog("CastManager: Connecting to Chromecast...")
            do {
                try await chromecastManager.connect(to: device)
                NSLog("CastManager: Connected to Chromecast, now casting...")
                // Reset before cast so the IDLE Chromecast sends when loadMedia is issued
                // is treated as pre-playback and not mistaken for end-of-stream.
                NSLog("CastManager: cast() Chromecast — resetting chromecastHasSeenActivePlayback to false")
                await MainActor.run {
                    chromecastHasSeenActivePlayback = false
                }
                try await chromecastManager.cast(url: url, metadata: metadata)
                NSLog("CastManager: Cast started successfully")
            } catch {
                NSLog("CastManager: Chromecast error: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                throw error
            }
            
        case .sonos, .dlnaTV:
            NSLog("CastManager: Connecting to %@...", device.type.displayName)
            do {
                try await upnpManager.connect(to: device)
                NSLog("CastManager: Connected to %@, now casting...", device.type.displayName)
                if device.type == .sonos {
                    await MainActor.run {
                        sonosHasSeenActivePlayback = false
                        sonosTrackStartDate = Date()
                        sonosRecentSeek = nil
                        sonosLocalStopState.clear()
                        consecutiveSonosPollFailures = 0
                    }
                }
                try await upnpManager.cast(url: url, metadata: metadata)
                NSLog("CastManager: Cast started successfully")
            } catch {
                NSLog("CastManager: %@ error: %@", device.type.displayName, error.localizedDescription.redactingSensitiveURLQueryItems)
                // Clean up partial session state - connect() may have succeeded before cast() failed
                await upnpManager.disconnect()

                // Sonos-only auto-recovery: a cast that fails with a recoverable 5xx SOAP error
                // (typically the cached group coordinator went stale after a speaker reboot) is
                // retried once against a freshly re-fetched topology — the automatic equivalent
                // of a manual device-list refresh. See the sonos-casting skill.
                guard device.type == .sonos, Self.isRecoverableSonosCastError(error) else {
                    throw error
                }

                NSLog("CastManager: Sonos cast failed with recoverable error — refreshing group topology and retrying once")
                guard await upnpManager.refreshSonosGroupTopologyAwait() else {
                    NSLog("CastManager: Sonos topology refresh failed — rethrowing original error")
                    throw error
                }

                guard let refreshed = resolvedSonosCoordinator(for: device) else {
                    NSLog("CastManager: No Sonos coordinator found after topology refresh — rethrowing original error")
                    throw error
                }

                do {
                    try await upnpManager.connect(to: refreshed)
                    await MainActor.run {
                        sonosHasSeenActivePlayback = false
                        sonosTrackStartDate = Date()
                        sonosRecentSeek = nil
                        sonosLocalStopState.clear()
                        consecutiveSonosPollFailures = 0
                    }
                    try await upnpManager.cast(url: url, metadata: metadata)
                    NSLog("CastManager: Sonos cast succeeded after topology refresh + retry")
                } catch {
                    NSLog("CastManager: Sonos retry after topology refresh failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    await upnpManager.disconnect()
                    throw error
                }
            }

        case .plexPlayer:
            await plexPlayerManager.connect(to: device)
            do {
                try await plexPlayerManager.cast(metadata: metadata, from: startPosition)
            } catch {
                await plexPlayerManager.disconnect()
                throw error
            }
        }
        
        // If we have a start position, seek to it after playback starts
        // Skip seeking for radio streams (no duration) since they don't support seeking
        // A Plex player was given its start position with the song
        if startPosition > 1.0 && metadata.duration != nil && device.type != .plexPlayer {
            // Small delay to let playback start before seeking
            try? await Task.sleep(nanoseconds: 500_000_000)  // 0.5 seconds
            try? await seek(to: startPosition)
            NSLog("CastManager: Seeked cast device to %.1f seconds", startPosition)
        }
        
        // Track video casting state
        // Note: Don't start the timer immediately - wait for Chromecast to report PLAYING state
        // This prevents clock sync issues when buffering (especially for 4K on slow networks)
        let isVideo = metadata.mediaType == .video
        await MainActor.run {
            let sessionDuration = metadata.duration ?? 0
            self.activeSession?.duration = sessionDuration
            NSLog("CastManager: Cast session timing initialized - mediaType=%@ duration=%.1f startPosition=%.1f",
                  metadata.mediaType.rawValue, sessionDuration, startPosition)

            if isVideo {
                self.videoCastTitle = metadata.title
                self.videoCastDuration = metadata.duration ?? 0
                self.activeSession?.position = startPosition

                if device.type == .chromecast {
                    // Chromecast: Wait for PLAYING status update before updating UI
                    // This prevents clock sync issues when buffering (especially for 4K on slow networks)
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false
                    self.isVideoCastPlaying = false
                    if let session = self.activeSession {
                        self.restoreChromecastLoadedStateAfterLoad(session)
                    }
                    NSLog("CastManager: Video cast start — waiting for first Chromecast status")
                } else {
                    // DLNA/UPnP: No status updates, start timer immediately
                    self.activeSession?.playbackStartDate = Date()
                    self.activeSession?.isPlaying = true
                    self.isVideoCastPlaying = true
                    self.activeSession?.state = .casting
                }
                self.startVideoCastUpdateTimer()
                
                // Update main window with video title (for casts from library browser menu)
                let artworkTrack = Track(
                    url: metadata.artworkURL ?? URL(string: "about:blank")!,
                    title: metadata.title,
                    artist: metadata.artist,
                    album: metadata.album,
                    duration: metadata.duration,
                    artworkThumb: metadata.artworkURL?.absoluteString,
                    mediaType: .video,
                    contentType: metadata.contentType
                )
                if !AudioEngine.isHeadless {
                    WindowManager.shared.mainWindowController?.updateVideoTrackInfo(title: metadata.title, artworkTrack: artworkTrack)
                }
                
                NSLog("CastManager: Video cast state initialized - title='%@', duration=%.1f, startPosition=%.1f, state=%@", metadata.title, self.videoCastDuration, startPosition, String(describing: self.activeSession?.state))
            } else {
                // Audio casting - use different tracking based on device type
                
                // Notify RadioManager if this was a radio cast (local playback never starts for cast)
                if RadioManager.shared.isActive {
                    RadioManager.shared.castDidConnect()
                }
                
                // For radio streams (no duration), always start time from 0 since they're live
                let trackingPosition = metadata.duration != nil ? startPosition : 0
                
                if device.type == .chromecast {
                    // Chromecast provides status updates - wait for PLAYING status to start timer
                    // This prevents clock sync issues when buffering on slow networks
                    if let session = self.activeSession {
                        self.restoreChromecastLoadedStateAfterLoad(session)
                    }
                    NSLog("CastManager: Audio cast start — waiting for first Chromecast status")
                    resolvedAudioEngine.initializeCastPlayback(from: trackingPosition)
                } else {
                    // Sonos/DLNA don't provide status updates - start timer immediately
                    // Set session position and playbackStartDate so currentTime interpolates correctly
                    NSLog("CastManager: Sonos/DLNA audio cast start — position=%.1f state=.casting", trackingPosition)
                    self.activeSession?.position = trackingPosition
                    self.activeSession?.playbackStartDate = Date()
                    self.activeSession?.isPlaying = true
                    self.activeSession?.state = .casting
                    resolvedAudioEngine.startCastPlayback(from: trackingPosition)
                }
                
                // For Sonos, start status polling and topology refresh (Fix 1 & 9)
                if device.type == .sonos {
                    self.startSonosPolling()
                    self.startTopologyRefresh()
                } else if device.type == .plexPlayer {
                    self.startFollowingPlexPlayer()
                }

                // Close the video player only when this audio cast superseded a video cast.
                if !AudioEngine.isHeadless {
                    NSLog("CastManager: cast() audio — closing video player if video cast was superseded")
                    WindowManager.shared.closeVideoPlayerForCastTransition(wasVideoCast: supersededVideoCast)
                }
            }
            NotificationCenter.default.post(name: Self.sessionDidChangeNotification, object: nil)
            NotificationCenter.default.post(name: Self.playbackStateDidChangeNotification, object: nil)
        }
    }

    /// Whether a failed Sonos cast is worth a topology-refresh + single retry. A 5xx SOAP error
    /// usually means the cached group coordinator went stale (e.g. after a speaker reboot); a
    /// network error can mean the rebooted coordinator timed out.
    static func isRecoverableSonosCastError(_ error: Error) -> Bool {
        if case CastError.soapError(let statusCode, _) = error, statusCode >= 500 { return true }
        if case CastError.networkError = error { return true }
        if error is URLError { return true }
        return false
    }

    /// Re-resolve the coordinator serving the same room as `device` from the freshly-rebuilt
    /// device list. First map the old UDN through fresh group membership, then try a room-name
    /// match (coordinator names can carry group suffixes, mirroring `castToSonosRoom`'s
    /// `hasPrefix` matching), then fall back to building a device straight from the zone UDN.
    private func resolvedSonosCoordinator(for device: CastDevice) -> CastDevice? {
        if let coordinator = upnpManager.sonosCoordinatorCastDevice(forZoneUDN: device.id) {
            return coordinator
        }
        let devices = sonosDevices
        if let byName = devices.first(where: { $0.name.hasPrefix(device.name) || device.name.hasPrefix($0.name) }) {
            return byName
        }
        return upnpManager.sonosCastDevice(forZoneUDN: device.id)
    }

    /// Stop local audio playback (called when casting starts)
    /// Must fully stop (not just pause) streaming playback to release the connection
    /// This is especially important for Subsonic/Navidrome which limits concurrent streams per user
    private func pauseLocalPlayback() {
        let engine = resolvedAudioEngine
        if engine.state == .playing && !engine.isCastingActive {
            // Stop local playback completely to release any streaming connections
            // This prevents conflicts with Subsonic/Navidrome which limits concurrent streams
            engine.stopLocalForCasting()
        }
    }
    
    /// Cast the currently playing track to a device. A row the device cannot play is passed over as a queue
    /// move passes it, so the first one it can play is cast and becomes the current track.
    func castCurrentTrack(to device: CastDevice) async throws {
        let engine = resolvedAudioEngine
        guard let track = engine.currentTrack else {
            throw CastError.noTrackPlaying
        }

        // Capture current position before casting
        var currentPosition = await MainActor.run { engine.currentTime }

        let playable = try await engine.playableCurrentRow(track, on: device)
        if playable.id != track.id { currentPosition = 0 }

        try await castTrack(playable, to: device, startPosition: currentPosition)
    }
    
    /// Cast a specific track to a device
    func castTrack(_ track: Track, to device: CastDevice, startPosition: TimeInterval = 0) async throws {
        // A video row goes down the video path, as castNewTrack sends it.
        if track.mediaType == .video {
            return try await castVideoTrack(track, to: device, startPosition: startPosition)
        }
        NSLog("CastManager: castTrack called for '%@' - track.url: %@", track.title, track.url.redacted)
        NSLog("CastManager: track.subsonicId=%@, track.jellyfinId=%@, track.embyId=%@, track.plexRatingKey=%@",
              track.subsonicId ?? "nil", track.jellyfinId ?? "nil", track.embyId ?? "nil", track.plexRatingKey ?? "nil")

        // A Plex player fetches the song from the server itself, so it needs no URL from here
        if device.type == .plexPlayer {
            let metadata = try await plexPlayerMetadata(for: track)
            // The list can still have a player that was quit. `cast` stops what is playing now.
            let generation = await MainActor.run { castTrackGeneration }
            try await plexPlayerManager.checkAnswer(from: device)
            let task = await enqueueInflight { [self] in
                // In here, as a stop can also come between the answer and this cast's turn.
                guard generation == castTrackGeneration else {
                    NSLog("CastManager: castTrack '%@' abandoned - superseded before %@ was cast to", track.title, device.name)
                    return
                }
                try await _castCore(to: device, url: track.url, metadata: metadata, startPosition: startPosition)
                EQCast.stop()  // it renders files for the device cast to before
            }
            try await task.value
            return
        }

        // Get castable URL and effective content type
        let castURL: URL
        var effectiveContentType: String? = track.contentType

        // Check if this is a Subsonic/Jellyfin/Emby track casting to Sonos - needs proxy due to query string issues
        let needsSubsonicProxy = track.subsonicId != nil && device.type == .sonos
        let needsJellyfinProxy = track.jellyfinId != nil && device.type == .sonos
        let needsEmbyProxy = track.embyId != nil && device.type == .sonos

        // A stop during the render cancels it; without this check the original would be cast anyway.
        let generation = await MainActor.run { castTrackGeneration }
        let eqFile = await EQCast.castableFile(for: track, device: device.type,
                                               generation: { generation == self.castTrackGeneration })
        guard await MainActor.run(body: { generation == castTrackGeneration }) else {
            NSLog("CastManager: castTrack '%@' abandoned - superseded during EQ Cast render", track.title)
            return
        }
        if eqFile != nil { effectiveContentType = "audio/flac" }
        var cueCut: CueCast.Cut?
        // A cut that was not cast (refused, superseded, or a failed cast) is removed as this request ends.
        var cueCutCast = false
        defer {
            if let cut = cueCut, !cueCutCast { Task { await CueCast.shared.discard(cut) } }
        }

        if eqFile == nil, track.url.scheme == "http" || track.url.scheme == "https" {
            if needsSubsonicProxy || needsJellyfinProxy || needsEmbyProxy {
                // Subsonic/Jellyfin/Emby to Sonos: Use proxy with HEAD-based content type detection
                let result = try await prepareProxyURL(for: track, device: device)
                castURL = result.url
                effectiveContentType = result.contentType
                NSLog("CastManager: Using proxy for Subsonic/Jellyfin/Emby->Sonos: %@", castURL.redacted)
            } else {
                // For Plex/remote URLs, ensure token is included
                if let tokenizedURL = PlexManager.shared.getCastableStreamURL(for: track.url) {
                    castURL = rewriteLocalhostForCasting(tokenizedURL)
                } else {
                    castURL = rewriteLocalhostForCasting(track.url)
                }
            }
        } else {
            // Local file - register with HTTP server
            // Ensure server is running
            if !LocalMediaServer.shared.isRunning {
                do {
                    try await LocalMediaServer.shared.start()
                } catch {
                    throw CastError.localServerError("Could not start local media server: \(error.localizedDescription)")
                }
            }
            
            if eqFile == nil { cueCut = try await CueCast.shared.cut(track, for: device.type) }
            if cueCut != nil { effectiveContentType = "audio/flac" }
            // A stop during the cut cancels this request: its cut is not registered or cast.
            guard await MainActor.run(body: { generation == castTrackGeneration }) else {
                NSLog("CastManager: castTrack '%@' abandoned - superseded during cue cut", track.title)
                return
            }
            guard let serverURL = LocalMediaServer.shared.registerFile(eqFile ?? cueCut?.file ?? track.url) else {
                throw CastError.localServerError("Could not register file with local media server")
            }
            castURL = serverURL
        }
        
        // Use effective content type (from track or upstream HEAD detection),
        // otherwise fall back to URL extension detection (works for Plex and local files)
        let contentType = effectiveContentType ?? Self.detectAudioContentType(for: track.url)

        // For radio streams cast to Sonos, use x-rincon-mp3radio:// scheme (Fix 10)
        let finalCastURL = sonosRadioURL(for: castURL, device: device)

        let metadata = CastMetadata(
            title: track.title,
            artist: track.artist,
            album: track.album,
            artworkURL: castArtworkURL(for: track),
            duration: cueCut?.duration ?? track.duration,
            contentType: contentType
        )
        
        NSLog("CastManager: castTrack URL: %@, contentType: %@", finalCastURL.redacted, contentType)
        
        try await cast(to: device, url: finalCastURL, metadata: metadata, startPosition: startPosition)
        if let cut = cueCut { await CueCast.shared.accept(cut); cueCutCast = true }
        await EQCast.didCast(eqFile, from: resolvedAudioEngine, device: device.type)
    }
    
    /// Cast a new track to the already connected device (for next/previous). A track the device cannot play
    /// is passed over: `nextRow` gets it with the reason and gives the one to try instead.
    /// Returns the track that was cast, or nil when a newer request took over.
    @discardableResult
    func castNewTrack(_ requested: Track, nextRow: @MainActor (Track, CastError) -> Track?) async throws -> Track? {
        NSLog("CastManager: castNewTrack '%@' (mediaType=%@, currentCast=%@)",
              requested.title, requested.mediaType.rawValue, String(describing: currentCast))
        let requestedGeneration = await MainActor.run {
            castTrackGeneration += 1
            castReplacementsPending += 1
            return castTrackGeneration
        }
        // Every exit, success or failure, ends the handoff.
        defer { Task { @MainActor in self.castReplacementsPending -= 1 } }
        guard let sessionDevice = activeSession?.device else { throw CastError.sessionNotActive }
        guard let track = try await playableRow(from: requested, on: sessionDevice,
                                                isCurrent: { requestedGeneration == self.castTrackGeneration },
                                                nextRow: nextRow) else {
            NSLog("CastManager: castNewTrack '%@' abandoned before setup - superseded", requested.title)
            return nil
        }
        var castTrack: Track?

        // Video tracks in an audio playlist dispatch to the video cast path.
        // Keep the teardown performed by _castVideoTrackCore serialized with audio track changes.
        if track.mediaType == .video {
            // playableRow has refused a video row on a device without video, so sessionDevice supports it.
            let task = await enqueueInflight { [self] in
                guard requestedGeneration == self.castTrackGeneration else {
                    NSLog("CastManager: castNewTrack video '%@' abandoned before cast - superseded by generation %d",
                          track.title, self.castTrackGeneration)
                    return
                }
                try await self._castVideoTrackCore(track, to: sessionDevice)
                // Superseded while the cast was suspended: not returned, so it is not published as current.
                if requestedGeneration == self.castTrackGeneration { castTrack = track }
            }
            try await task.value
            return castTrack
        }

        let task = await enqueueInflight { [self] in

            guard let session = self.activeSession else {
                throw CastError.sessionNotActive
            }
            guard requestedGeneration == self.castTrackGeneration else {
                NSLog("CastManager: castNewTrack '%@' abandoned before setup - superseded by generation %d",
                      track.title, self.castTrackGeneration)
                return
            }
            let supersededVideoCast = session.metadata?.mediaType == .video

            if session.device.type == .plexPlayer {
                if try await self.castNewTrackToPlexPlayer(track, generation: requestedGeneration) { castTrack = track }
                return
            }

            // Check if this is a local file (needs loading state due to async registration)
            let isLocalFile = track.url.scheme != "http" && track.url.scheme != "https"
        
        // Check if Subsonic/Jellyfin/Emby track to Sonos - also needs loading state since we use proxy
        let needsSubsonicProxy = track.subsonicId != nil && session.device.type == .sonos
        let needsJellyfinProxy = track.jellyfinId != nil && session.device.type == .sonos
        let needsEmbyProxy = track.embyId != nil && session.device.type == .sonos

        // Check if this is a radio station to Sonos - needs loading state for click guarding
        let isRadioToSonos = RadioManager.shared.isActive && session.device.type == .sonos

        let needsLoadingState = isLocalFile || needsSubsonicProxy || needsJellyfinProxy || needsEmbyProxy || isRadioToSonos
        
        // Use the generation captured before this operation entered the serialized queue,
        // so newer requests can invalidate older queued work before it casts.
        let myGeneration = await MainActor.run {
            // Set loading state for local files and Subsonic->Sonos proxy (they have async registration)
            if needsLoadingState {
                isCastingTrackChange = true
                pendingCastTrack = track
                NotificationCenter.default.post(name: Self.trackChangeLoadingNotification, object: nil, userInfo: ["isLoading": true, "track": track])
            }
            
            return requestedGeneration
        }

        await MainActor.run {
            session.state = .loaded
            session.position = 0
            session.duration = track.duration ?? 0
            session.playbackStartDate = nil
            session.isPlaying = false
        }
        
        NSLog("CastManager: castNewTrack '%@' starting (generation %d)", track.title, myGeneration)
        
        // Helper to clear loading state and notify UI
        // Always posts notification to ensure loading overlay is cleared even for non-local failures
        @MainActor func clearLoadingState() {
            if myGeneration == castTrackGeneration {
                let wasLoading = isCastingTrackChange
                isCastingTrackChange = false
                pendingCastTrack = nil
                // Post notification so MainWindowView removes loading overlay
                // Always post if we were loading, to handle edge cases where non-local fails after local
                if wasLoading {
                    NotificationCenter.default.post(name: Self.trackChangeLoadingNotification, object: nil, userInfo: ["isLoading": false])
                }
            }
        }
        
        // Get castable URL and effective content type
        let castURL: URL
        var effectiveContentType: String? = track.contentType
        let eqFile = await EQCast.castableFile(for: track, device: session.device.type,
                                               generation: { myGeneration == self.castTrackGeneration })
        if eqFile != nil { effectiveContentType = "audio/flac" }
        var cueCut: CueCast.Cut?
        var cueCutCast = false
        defer {
            if let cut = cueCut, !cueCutCast { Task { await CueCast.shared.discard(cut) } }
        }
        if eqFile == nil, track.url.scheme == "http" || track.url.scheme == "https" {
            if needsSubsonicProxy || needsJellyfinProxy || needsEmbyProxy {
                // Subsonic/Jellyfin/Emby to Sonos: Use proxy with HEAD-based content type detection
                do {
                    let result = try await prepareProxyURL(for: track, device: session.device)
                    castURL = result.url
                    effectiveContentType = result.contentType
                    NSLog("CastManager: castNewTrack using proxy for Subsonic/Jellyfin/Emby->Sonos: %@", castURL.redacted)
                } catch {
                    clearLoadingState()
                    throw error
                }
            } else if let tokenizedURL = PlexManager.shared.getCastableStreamURL(for: track.url) {
                castURL = rewriteLocalhostForCasting(tokenizedURL)
            } else {
                castURL = rewriteLocalhostForCasting(track.url)
            }
        } else {
            // Local file - register with HTTP server
            // Ensure server is running before registering
            if !LocalMediaServer.shared.isRunning {
                do {
                    try await LocalMediaServer.shared.start()
                } catch {
                    clearLoadingState()
                    throw CastError.localServerError("Could not start local media server: \(error.localizedDescription)")
                }
            }
            
            // A superseded request is abandoned below, so it does not encode its cue stretch first.
            if eqFile == nil, await MainActor.run(body: { myGeneration == self.castTrackGeneration }) {
                do {
                    cueCut = try await CueCast.shared.cut(track, for: session.device.type)
                } catch {
                    clearLoadingState()
                    throw error
                }
                if cueCut != nil { effectiveContentType = "audio/flac" }
            }

            guard let serverURL = LocalMediaServer.shared.registerFile(eqFile ?? cueCut?.file ?? track.url) else {
                clearLoadingState()
                throw CastError.localServerError("Could not register file with local media server")
            }
            castURL = serverURL
        }
        
        // Check if we've been superseded by a newer track change
        let currentGen1 = await MainActor.run { castTrackGeneration }
        guard myGeneration == currentGen1 else {
            NSLog("CastManager: castNewTrack '%@' abandoned - superseded by generation %d", track.title, currentGen1)
            // Only clear loading state if we OWN it (pendingCastTrack still matches our track)
            // If another track with loading state superseded us, it set its own pendingCastTrack and we shouldn't clear
            await MainActor.run {
                if needsLoadingState && pendingCastTrack?.id == track.id {
                    isCastingTrackChange = false
                    pendingCastTrack = nil
                    NotificationCenter.default.post(name: Self.trackChangeLoadingNotification, object: nil, userInfo: ["isLoading": false])
                }
            }
            return
        }
        
        // Use effective content type (from track or upstream HEAD detection),
        // otherwise fall back to URL extension detection (works for Plex and local files)
        let contentType = effectiveContentType ?? Self.detectAudioContentType(for: track.url)

        // For radio streams cast to Sonos, use x-rincon-mp3radio:// scheme (Fix 10)
        let finalCastURL = sonosRadioURL(for: castURL, device: session.device)
        
        let metadata = CastMetadata(
            title: track.title,
            artist: track.artist,
            album: track.album,
            artworkURL: castArtworkURL(for: track),
            duration: cueCut?.duration ?? track.duration,
            contentType: contentType
        )
        
        NSLog("CastManager: Casting new track '%@' to %@, contentType: %@", track.title, session.device.name, contentType)

        // Cast to the existing connected device
        // Wrap in do/catch to ensure loading state is cleared on failure
        do {
            switch session.device.type {
            case .chromecast:
                // Reset flag before issuing loadMedia so the IDLE that Chromecast sends
                // when a new track replaces the current one is treated as pre-playback.
                await MainActor.run {
                    NSLog("CastManager: castNewTrack Chromecast — resetting chromecastHasSeenActivePlayback to false")
                    self.chromecastHasSeenActivePlayback = false
                }
                try await chromecastManager.cast(url: finalCastURL, metadata: metadata)
                // Restore .loaded — ChromecastManager sets .casting internally when loadMedia ACKs,
                // but UI state should stay .loaded until Chromecast sends PLAYING or BUFFERING.
                await MainActor.run {
                    self.restoreChromecastLoadedStateAfterLoad(session)
                }
                
            case .sonos, .dlnaTV:
                if session.device.type == .sonos {
                    await MainActor.run {
                        self.sonosHasSeenActivePlayback = false
                        self.sonosTrackStartDate = Date()
                        self.sonosRecentSeek = nil
                        self.sonosLocalStopState.clear()   // fresh cast: no pending intended stop
                    }
                }
                try await upnpManager.cast(url: finalCastURL, metadata: metadata)

            case .plexPlayer:
                break  // `castNewTrackToPlexPlayer`
            }
        } catch {
            NSLog("CastManager: castNewTrack '%@' failed: %@", track.title, error.localizedDescription.redactingSensitiveURLQueryItems)
            clearLoadingState()
            throw error
        }
        if let cut = cueCut { await CueCast.shared.accept(cut); cueCutCast = true }
        
        // Check again after the network call - another track change may have started
        let currentGen2 = await MainActor.run { castTrackGeneration }
        guard myGeneration == currentGen2 else {
            NSLog("CastManager: castNewTrack '%@' post-cast abandoned - superseded by generation %d", track.title, currentGen2)
            // Only clear loading state if we OWN it (pendingCastTrack still matches our track)
            // If another track with loading state superseded us, it set its own pendingCastTrack and we shouldn't clear
            await MainActor.run {
                if needsLoadingState && pendingCastTrack?.id == track.id {
                    isCastingTrackChange = false
                    pendingCastTrack = nil
                    NotificationCenter.default.post(name: Self.trackChangeLoadingNotification, object: nil, userInfo: ["isLoading": false])
                }
            }
            return
        }
        
        // Reset cast playback time tracking from position 0 for new track
        let didCast = await MainActor.run {
            // Final check on main thread before updating UI
            guard myGeneration == self.castTrackGeneration else {
                NSLog("CastManager: castNewTrack '%@' UI update abandoned - superseded", track.title)
                // Only clear loading state if we OWN it (pendingCastTrack still matches our track)
                // If another track with loading state superseded us, it set its own pendingCastTrack and we shouldn't clear
                if needsLoadingState && self.pendingCastTrack?.id == track.id {
                    self.isCastingTrackChange = false
                    self.pendingCastTrack = nil
                    NotificationCenter.default.post(name: Self.trackChangeLoadingNotification, object: nil, userInfo: ["isLoading": false])
                }
                return false
            }
            
            // Clear loading state - cast completed successfully
            isCastingTrackChange = false
            pendingCastTrack = nil
            NotificationCenter.default.post(name: Self.trackChangeLoadingNotification, object: nil, userInfo: ["isLoading": false])
            
            // Notify RadioManager if this was a radio cast (local playback never starts for cast)
            if RadioManager.shared.isActive {
                RadioManager.shared.castDidConnect()
            }
            
            // The row the device took is the current track before its start is reported.
            resolvedAudioEngine.publishCastRow(track)
            if session.device.type == .chromecast {
                // Chromecast provides status updates - wait for PLAYING status to start timer
                resolvedAudioEngine.initializeCastPlayback(from: 0)
            } else {
                // Sonos/DLNA don't provide status updates - start timer immediately
                resolvedAudioEngine.startCastPlayback(from: 0)
            }
            EQCast.didCast(eqFile, from: resolvedAudioEngine, device: session.device.type)
            NotificationCenter.default.post(name: Self.playbackStateDidChangeNotification, object: nil)

            // Close the video player if it was showing a video cast that this audio cast supersedes.
            NSLog("CastManager: castNewTrack audio succeeded — closing video player if casting video")
            if !AudioEngine.isHeadless {
                WindowManager.shared.closeVideoPlayerForCastTransition(wasVideoCast: supersededVideoCast)
            }
            return true
        }
        if didCast { castTrack = track }
        }

        try await task.value
        return castTrack
    }

    // MARK: - Video Casting
    
    /// Get video-capable cast devices (excludes Sonos which is audio-only)
    var videoCapableDevices: [CastDevice] {
        discoveredDevices.filter { $0.supportsVideo }
    }
    
    /// Cast a Plex movie to a video-capable device
    /// - Parameters:
    ///   - movie: The PlexMovie to cast
    ///   - device: Target cast device (must support video)
    ///   - startPosition: Optional position to resume from (seconds)
    func castPlexMovie(_ movie: PlexMovie, to device: CastDevice, startPosition: TimeInterval = 0) async throws {
        guard device.supportsVideo else {
            throw CastError.unsupportedDevice
        }
        
        guard let streamURL = PlexManager.shared.streamURL(for: movie) else {
            throw CastError.invalidURL
        }
        
        // Get castable URL with token embedded
        let castURL: URL
        if let tokenizedURL = PlexManager.shared.getCastableStreamURL(for: streamURL) {
            castURL = tokenizedURL
        } else {
            castURL = streamURL
        }
        
        // Get artwork URL
        let artworkURL = PlexManager.shared.artworkURL(thumb: movie.thumb)
        
        // Determine content type (Plex usually serves video/mp4)
        let contentType = "video/mp4"
        
        // Build resolution string if available
        var resolution: String?
        if let media = movie.primaryMedia, let width = media.width, let height = media.height {
            resolution = "\(width)x\(height)"
        }
        
        let metadata = CastMetadata(
            title: movie.title,
            artist: nil,
            album: nil,
            artworkURL: artworkURL,
            duration: movie.duration.map { Double($0) / 1000.0 },
            contentType: contentType,
            mediaType: .video,
            resolution: resolution,
            year: movie.year,
            summary: movie.summary
        )
        
        NSLog("CastManager: Casting Plex movie '%@' to %@ (type: %@)", movie.title, device.name, device.type.rawValue)
        NSLog("CastManager: Cast URL: %@", redactedURL(castURL))
        
        do {
            try await cast(to: device, url: castURL, metadata: metadata, startPosition: startPosition)
            NSLog("CastManager: Cast completed successfully")
        } catch {
            NSLog("CastManager: Cast failed with error: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            throw error
        }
    }
    
    /// Cast a Plex episode to a video-capable device
    /// - Parameters:
    ///   - episode: The PlexEpisode to cast
    ///   - device: Target cast device (must support video)
    ///   - startPosition: Optional position to resume from (seconds)
    func castPlexEpisode(_ episode: PlexEpisode, to device: CastDevice, startPosition: TimeInterval = 0) async throws {
        guard device.supportsVideo else {
            throw CastError.unsupportedDevice
        }
        
        guard let streamURL = PlexManager.shared.streamURL(for: episode) else {
            throw CastError.invalidURL
        }
        
        // Get castable URL with token embedded
        let castURL: URL
        if let tokenizedURL = PlexManager.shared.getCastableStreamURL(for: streamURL) {
            castURL = tokenizedURL
        } else {
            castURL = streamURL
        }
        
        // Get artwork URL
        let artworkURL = PlexManager.shared.artworkURL(thumb: episode.thumb)
        
        // Build title: "Show Name - S01E01 - Episode Title"
        let title: String
        if let showName = episode.grandparentTitle {
            title = "\(showName) - \(episode.episodeIdentifier) - \(episode.title)"
        } else {
            title = episode.title
        }
        
        let contentType = "video/mp4"
        
        let metadata = CastMetadata(
            title: title,
            artist: episode.grandparentTitle,  // Show name as "artist"
            album: episode.parentTitle,         // Season name as "album"
            artworkURL: artworkURL,
            duration: episode.duration.map { Double($0) / 1000.0 },
            contentType: contentType,
            mediaType: .video,
            resolution: nil,
            year: nil,
            summary: episode.summary
        )
        
        NSLog("CastManager: Casting Plex episode '%@' to %@", title, device.name)
        NSLog("CastManager: Cast URL: %@", redactedURL(castURL))
        try await cast(to: device, url: castURL, metadata: metadata, startPosition: startPosition)
    }
    
    /// Cast a Jellyfin movie to a video-capable device
    /// - Parameters:
    ///   - movie: The JellyfinMovie to cast
    ///   - device: Target cast device (must support video)
    ///   - startPosition: Optional position to resume from (seconds)
    func castJellyfinMovie(_ movie: JellyfinMovie, to device: CastDevice, startPosition: TimeInterval = 0) async throws {
        guard device.supportsVideo else {
            throw CastError.unsupportedDevice
        }
        
        guard let streamURL = JellyfinManager.shared.videoStreamURL(for: movie) else {
            throw CastError.invalidURL
        }
        
        // Get artwork URL
        let artworkURL = JellyfinManager.shared.imageURL(itemId: movie.id, imageTag: movie.imageTag, size: 600)
        
        let contentType = "video/mp4"
        
        let metadata = CastMetadata(
            title: movie.title,
            artist: nil,
            album: nil,
            artworkURL: artworkURL,
            duration: movie.duration.map { Double($0) },
            contentType: contentType,
            mediaType: .video,
            resolution: nil,
            year: movie.year,
            summary: movie.overview
        )
        
        NSLog("CastManager: Casting Jellyfin movie '%@' to %@", movie.title, device.name)
        NSLog("CastManager: Cast URL: %@", redactedURL(streamURL))
        try await cast(to: device, url: streamURL, metadata: metadata, startPosition: startPosition)
    }
    
    /// Cast a Jellyfin episode to a video-capable device
    /// - Parameters:
    ///   - episode: The JellyfinEpisode to cast
    ///   - device: Target cast device (must support video)
    ///   - startPosition: Optional position to resume from (seconds)
    func castJellyfinEpisode(_ episode: JellyfinEpisode, to device: CastDevice, startPosition: TimeInterval = 0) async throws {
        guard device.supportsVideo else {
            throw CastError.unsupportedDevice
        }
        
        guard let streamURL = JellyfinManager.shared.videoStreamURL(for: episode) else {
            throw CastError.invalidURL
        }
        
        // Get artwork URL
        let artworkURL = JellyfinManager.shared.imageURL(itemId: episode.id, imageTag: episode.imageTag, size: 600)
        
        // Build title: "Show Name - S01E01 - Episode Title"
        let title: String
        if let showName = episode.seriesName {
            title = "\(showName) - \(episode.episodeIdentifier) - \(episode.title)"
        } else {
            title = episode.title
        }
        
        let contentType = "video/mp4"
        
        let metadata = CastMetadata(
            title: title,
            artist: episode.seriesName,
            album: episode.seasonName,
            artworkURL: artworkURL,
            duration: episode.duration.map { Double($0) },
            contentType: contentType,
            mediaType: .video,
            resolution: nil,
            year: nil,
            summary: episode.overview
        )
        
        NSLog("CastManager: Casting Jellyfin episode '%@' to %@", title, device.name)
        NSLog("CastManager: Cast URL: %@", redactedURL(streamURL))
        try await cast(to: device, url: streamURL, metadata: metadata, startPosition: startPosition)
    }
    
    /// Cast an Emby movie to a video-capable device
    /// - Parameters:
    ///   - movie: The EmbyMovie to cast
    ///   - device: Target cast device (must support video)
    ///   - startPosition: Optional position to resume from (seconds)
    func castEmbyMovie(_ movie: EmbyMovie, to device: CastDevice, startPosition: TimeInterval = 0) async throws {
        guard device.supportsVideo else {
            throw CastError.unsupportedDevice
        }

        guard let streamURL = EmbyManager.shared.videoStreamURL(for: movie) else {
            throw CastError.invalidURL
        }

        // Get artwork URL
        let artworkURL = EmbyManager.shared.imageURL(itemId: movie.id, imageTag: movie.imageTag, size: 600)

        let contentType = "video/mp4"

        let metadata = CastMetadata(
            title: movie.title,
            artist: nil,
            album: nil,
            artworkURL: artworkURL,
            duration: movie.duration.map { Double($0) },
            contentType: contentType,
            mediaType: .video,
            resolution: nil,
            year: movie.year,
            summary: movie.overview
        )

        NSLog("CastManager: Casting Emby movie '%@' to %@", movie.title, device.name)
        NSLog("CastManager: Cast URL: %@", redactedURL(streamURL))
        try await cast(to: device, url: streamURL, metadata: metadata, startPosition: startPosition)
    }

    /// Cast an Emby episode to a video-capable device
    /// - Parameters:
    ///   - episode: The EmbyEpisode to cast
    ///   - device: Target cast device (must support video)
    ///   - startPosition: Optional position to resume from (seconds)
    func castEmbyEpisode(_ episode: EmbyEpisode, to device: CastDevice, startPosition: TimeInterval = 0) async throws {
        guard device.supportsVideo else {
            throw CastError.unsupportedDevice
        }

        guard let streamURL = EmbyManager.shared.videoStreamURL(for: episode) else {
            throw CastError.invalidURL
        }

        // Get artwork URL
        let artworkURL = EmbyManager.shared.imageURL(itemId: episode.id, imageTag: episode.imageTag, size: 600)

        // Build title: "Show Name - S01E01 - Episode Title"
        let title: String
        if let showName = episode.seriesName {
            title = "\(showName) - \(episode.episodeIdentifier) - \(episode.title)"
        } else {
            title = episode.title
        }

        let contentType = "video/mp4"

        let metadata = CastMetadata(
            title: title,
            artist: episode.seriesName,
            album: episode.seasonName,
            artworkURL: artworkURL,
            duration: episode.duration.map { Double($0) },
            contentType: contentType,
            mediaType: .video,
            resolution: nil,
            year: nil,
            summary: episode.overview
        )

        NSLog("CastManager: Casting Emby episode '%@' to %@", title, device.name)
        NSLog("CastManager: Cast URL: %@", redactedURL(streamURL))
        try await cast(to: device, url: streamURL, metadata: metadata, startPosition: startPosition)
    }

    /// Cast a local video file to a video-capable device
    /// - Parameters:
    ///   - url: Local file URL
    ///   - title: Display title
    ///   - device: Target cast device (must support video)
    ///   - startPosition: Optional position to resume from (seconds)
    func castLocalVideo(_ url: URL, title: String, to device: CastDevice, startPosition: TimeInterval = 0, duration: TimeInterval? = nil) async throws {
        guard url.isFileURL else {
            throw CastError.invalidURL
        }

        let (contentType, mediaType) = detectContentType(for: url)
        guard mediaType == .video else {
            throw CastError.invalidURL
        }

        NSLog("CastManager: Casting local video '%@' to %@", title, device.name)
        try await castVideoTrack(
            Track(url: url, title: title, mediaType: .video, contentType: contentType),
            to: device,
            startPosition: startPosition,
            duration: duration
        )
    }

    /// Cast a video playlist track, preserving server identity so authenticated/proxied URLs are used.
    func castVideoTrack(_ track: Track, to device: CastDevice, startPosition: TimeInterval = 0, duration: TimeInterval? = nil) async throws {
        guard track.mediaType == .video else {
            throw CastError.invalidURL
        }

        let task = await enqueueInflight { [self] in
            try await self._castVideoTrackCore(track, to: device, startPosition: startPosition, duration: duration)
        }

        try await task.value
    }

    /// Core video cast implementation. Call only from inside an already serialized inflight operation.
    private func _castVideoTrackCore(_ track: Track, to device: CastDevice, startPosition: TimeInterval = 0, duration: TimeInterval? = nil) async throws {
        guard device.supportsVideo else {
            throw CastError.unsupportedDevice
        }

        // Local file registration must happen after teardown, because stopCasting()
        // unregisters files from the embedded HTTP server. Use stopCastingAndAwaitTeardown()
        // so the session is fully gone before cast() runs — prevents double-teardown.
        if activeSession != nil {
            await _stopCastingAndAwaitTeardownCore()
        }

        // A server's film goes out as video/mp4, as every server movie and episode cast sends it:
        // a Plex part URL ends in the extension of the file on the server's disk (.mkv).
        let url = track.url
        let isServerItem = track.plexRatingKey != nil || track.jellyfinId != nil || track.embyId != nil
        let detected = detectContentType(for: url)
        let effectiveContentType = track.contentType
            ?? (detected.mediaType == .video && !isServerItem ? detected.contentType : "video/mp4")

        let castURL: URL
        var textTrackURL: URL?
        if url.isFileURL {
            if !LocalMediaServer.shared.isRunning {
                try await LocalMediaServer.shared.start()
            }

            guard let serverURL = LocalMediaServer.shared.registerFile(url) else {
                throw CastError.localServerError("Could not register file with local media server")
            }
            castURL = serverURL
            // Only a Chromecast LOAD takes a text track; DLNA has no standard subtitle path
            if device.type == .chromecast, let subtitles = CastSubtitles.castableSidecar(for: url) {
                textTrackURL = LocalMediaServer.shared.registerFile(subtitles)
            }
        } else if url.scheme == "http" || url.scheme == "https" {
            if track.plexRatingKey == nil,
               Self.isAudioContentType(effectiveContentType),
               (track.subsonicId != nil || track.jellyfinId != nil || track.embyId != nil) {
                let result = try await prepareProxyURL(for: track, device: device, contentTypeOverride: effectiveContentType)
                castURL = result.url
            } else if track.plexRatingKey == nil,
                      (track.subsonicId != nil || track.jellyfinId != nil || track.embyId != nil) {
                // The Sonos proxy path is for audio metadata/content-type handling;
                // remote video streams can be cast directly.
                castURL = rewriteLocalhostForCasting(url)
            } else if let tokenizedURL = PlexManager.shared.getCastableStreamURL(for: url) {
                castURL = rewriteLocalhostForCasting(tokenizedURL)
            } else {
                castURL = rewriteLocalhostForCasting(url)
            }
        } else {
            throw CastError.invalidURL
        }

        // A server episode's track carries its show and season, as an episode cast sends them
        let metadata = CastMetadata(
            title: track.displayTitle,
            artist: track.artist,
            album: track.album,
            artworkURL: castArtworkURL(for: track, size: 600),
            duration: duration ?? track.duration,
            contentType: effectiveContentType,
            mediaType: .video,
            textTrackURL: textTrackURL
        )

        NSLog("CastManager: Casting video URL '%@' to %@", track.displayTitle, device.name)
        try await _castCore(to: device, url: castURL, metadata: metadata, startPosition: startPosition)
    }
    
    /// Stop casting and disconnect
    func stopCasting() async {
        await MainActor.run {
            castTrackGeneration += 1
            EQCast.stop()
        }
        let task = await enqueueInflight { [self] in
            await self._stopCastingCore()
            await CueCast.shared.removeAll()
        }
        try? await task.value
    }

    /// Stop casting and disconnect. Call directly only from an already-serialized inflight operation.
    func _stopCastingCore() async {
        // The managers' session is the visualization cast's; it stops itself (`VisualizationCast`).
        guard !VisualizationCast.ownsCastManagers else { return }
        NSLog("CastManager: stopCasting — currentCast=%@ chromecastSession=%@ upnpSession=%@",
              String(describing: currentCast),
              chromecastManager.activeSession.map { $0.device.name } ?? "nil",
              upnpManager.activeSession.map { $0.device.name } ?? "nil")

        // Reset flag so the next cast's initial IDLE is treated as pre-playback
        NSLog("CastManager: stopCasting — resetting chromecastHasSeenActivePlayback to false")
        await MainActor.run {
            chromecastHasSeenActivePlayback = false
            sonosHasSeenActivePlayback = false
            sonosTrackStartDate = nil
            sonosRecentSeek = nil
            sonosLocalStopState.clear()
            sonosVolumeCoalescer.reset()   // true teardown — clear coalescer dedupe/pending
            sonosGroupSnapshot = SonosGroupSnapshotPolicy()
        }

        // Stop Sonos polling and topology refresh
        stopSonosPolling()
        stopTopologyRefresh()
        await MainActor.run {
            consecutiveSonosPollFailures = 0
        }
        consecutiveFireAndForgetFailures = 0

        // Ungroup all Sonos member rooms before stopping the coordinator.
        // This prevents stale group topology that causes SOAP errors on subsequent casts.
        if upnpManager.activeSession?.device.type == .sonos {
            let groupRoomUDNs = getRoomsInActiveCastGroup()
            let coordinatorUDN = upnpManager.activeSession?.device.id
            for udn in groupRoomUDNs where udn != coordinatorUDN {
                NSLog("CastManager: Ungrouping room %@ before stop", udn)
                try? await unjoinSonos(zoneUDN: udn)
            }
            if groupRoomUDNs.count > 1 {
                // Brief delay for Sonos to process ungrouping
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        
        // Capture media type NOW before disconnect sets activeSession = nil.
        // The cleanup block below needs this — currentCast returns .none after disconnect.
        let wasVideoCast = currentCast == .video

        if chromecastManager.activeSession != nil {
            chromecastManager.stop()
            // Brief pause so the STOP command is delivered before the socket is closed.
            // Without this, connection.cancel() races with the outbound STOP bytes and
            // the Chromecast never processes the command (leaves video paused on screen).
            try? await Task.sleep(nanoseconds: 200_000_000)
            chromecastManager.disconnect()
        }

        if upnpManager.activeSession != nil {
            try? await upnpManager.stop()
            await upnpManager.disconnect()
        }

        if plexPlayerManager.activeSession != nil {
            try? await plexPlayerManager.stop()
            await plexPlayerManager.disconnect()
        }

        // Clear Sonos room selection
        selectedSonosRooms.removeAll()

        // Unregister all files from local media server
        LocalMediaServer.shared.unregisterAll()

        // Clear casting state
        await MainActor.run {
            // Stop video cast update timer
            self.stopVideoCastUpdateTimer()

            // Use wasVideoCast (captured before disconnect) — currentCast is .none by now
            if wasVideoCast {
                // Clear video cast state
                self.videoCastTitle = nil
                self.videoCastDuration = 0
                self.isVideoCastPlaying = false

                // Clear video title from main window
                if !AudioEngine.isHeadless {
                    WindowManager.shared.mainWindowController?.clearVideoTrackInfo()
                }
            }
            
            self.resolvedAudioEngine.stopCastPlayback()
            NotificationCenter.default.post(name: Self.sessionDidChangeNotification, object: nil)
            NotificationCenter.default.post(name: Self.playbackStateDidChangeNotification, object: nil)
        }
    }

    /// Stop casting and wait for the session to be fully torn down
    /// Used to ensure clean state transitions when switching media types
    func stopCastingAndAwaitTeardown() async {
        await MainActor.run {
            castTrackGeneration += 1
        }
        let task = await enqueueInflight { [self] in
            await self._stopCastingAndAwaitTeardownCore()
        }
        try? await task.value
    }

    /// Stop casting and wait for teardown. Call directly only from an already-serialized inflight operation.
    private func _stopCastingAndAwaitTeardownCore() async {
        NSLog("CastManager: stopCastingAndAwaitTeardown - waiting for session nil (currentCast=%@)",
              String(describing: currentCast))
        await _stopCastingCore()
        await CueCast.shared.removeAll()

        // Wait for activeSession to become nil
        var attempts = 0
        let maxAttempts = 100  // 5 seconds max (100 * 50ms)
        while activeSession != nil && attempts < maxAttempts {
            try? await Task.sleep(nanoseconds: 50_000_000)  // 50ms
            attempts += 1
        }

        if activeSession != nil {
            NSLog("CastManager: stopCastingAndAwaitTeardown timeout after %dms - session still active", attempts * 50)
        } else {
            NSLog("CastManager: stopCastingAndAwaitTeardown complete after %dms", attempts * 50)
        }

        // Brief delay for Chromecast to fully close the previous session.
        // Without this, a rapid reconnect may reuse the same transport and skip CEC wake.
        if chromecastManager.activeSession == nil && upnpManager.activeSession == nil {
            try? await Task.sleep(nanoseconds: 400_000_000)  // 400ms
        }
    }

    /// Synchronous stop for app termination - stops cast devices without MainActor work
    /// This avoids deadlock when called from applicationWillTerminate on the main thread
    func stopCastingSync() {
        NSLog("CastManager: Stopping casting (sync for termination)")
        MainActor.assumeIsolated { EQCast.stop() }
        try? FileManager.default.removeItem(at: CueCast.folder)
        
        // Stop Sonos polling and topology refresh
        stopSonosPolling()
        stopTopologyRefresh()
        consecutiveFireAndForgetFailures = 0
        
        // Stop Chromecast - these are synchronous
        if chromecastManager.activeSession != nil {
            chromecastManager.stop()
            chromecastManager.disconnect()
        }
        
        // Stop UPnP/Sonos - use sync disconnect to avoid blocking on async stop()
        if upnpManager.activeSession != nil {
            upnpManager.disconnectSync()
        }

        MainActor.assumeIsolated { leavePlexPlayerPlaying() }
        
        // Clear Sonos room selection
        selectedSonosRooms.removeAll()
        
        // Unregister all files from local media server
        LocalMediaServer.shared.unregisterAll()
        
        // Skip MainActor state cleanup - app is terminating anyway
    }
    
    /// Soft-stop policy for end-of-playlist and the Stop button.
    /// Sonos and Plex players stop playback but keep the session active so the next track can reuse the same target.
    /// Chromecast and non-Sonos UPnP/DLNA preserve the existing full-disconnect behavior.
    func softStopForActiveDevice() async {
        if [.sonos, .plexPlayer].contains(activeSession?.device.type) {
            do {
                try await stopPlayback()
            } catch {
                NSLog("CastManager.softStopForActiveDevice: stopPlayback failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
            return
        }

        await stopCasting()
    }

    /// Handle stop button using the active device's soft-stop policy.
    func handleStopForActiveDevice() async {
        await softStopForActiveDevice()
    }
    
    /// Stop playback on the cast device but keep the session active
    /// Used for Sonos/DLNA - allows playing another track without re-selecting device
    func stopPlayback() async throws {
        if chromecastManager.activeSession != nil {
            chromecastManager.stop()
        } else if upnpManager.activeSession != nil {
            // Record intent BEFORE the multi-second Stop SOAP so the STOPPED poll it triggers is
            // classified as an intended stop, not a natural end-of-track finish (GH #415).
            await MainActor.run {
                self.sonosRecentSeek = nil
                self.sonosLocalStopState.requestStop()
            }
            try await upnpManager.stop()
        } else if plexPlayerManager.activeSession != nil {
            try await plexPlayerManager.stop()
        } else {
            throw CastError.sessionNotActive
        }
        
        // Reset time to 0 but keep cast session active
        await MainActor.run {
            if case .video = self.currentCast {
                self.activeSession?.position = 0
                self.activeSession?.playbackStartDate = nil
                self.activeSession?.isPlaying = false
                self.isVideoCastPlaying = false
            } else {
                // Reset time to 0 but keep cast session active
                self.activeSession?.position = 0
                self.activeSession?.playbackStartDate = nil
                self.activeSession?.isPlaying = false
                if self.resolvedAudioEngine.state != .stopped {
                    self.resolvedAudioEngine.resetCastTime()
                }
            }
            NotificationCenter.default.post(name: Self.playbackStateDidChangeNotification, object: nil)
        }
    }
    
    /// Pause playback on the cast device
    func pause() async throws {
        if chromecastManager.activeSession != nil {
            chromecastManager.pause()
        } else if upnpManager.activeSession != nil {
            try await upnpManager.pause()
        } else if plexPlayerManager.activeSession != nil {
            try await plexPlayerManager.pause()
        } else {
            throw CastError.sessionNotActive
        }
        
        // Update local time tracking
        await MainActor.run {
            if case .video = self.currentCast {
                // Save current position before pausing
                if let startDate = self.activeSession?.playbackStartDate {
                    self.activeSession?.position += Date().timeIntervalSince(startDate)
                }
                self.activeSession?.playbackStartDate = nil
                self.activeSession?.isPlaying = false
                self.isVideoCastPlaying = false
            } else {
                self.resolvedAudioEngine.pauseCastPlayback()
            }
        }
    }
    
    /// Resume playback on the cast device
    func resume() async throws {
        let resumingAfterLocalSonosStop = await MainActor.run {
            self.activeSession?.device.type == .sonos
                && self.sonosLocalStopState.suppressesNaturalFinish
        }

        if chromecastManager.activeSession != nil {
            chromecastManager.resume()
        } else if upnpManager.activeSession != nil {
            try await upnpManager.resume()
        } else if plexPlayerManager.activeSession != nil {
            try await resumePlexPlayer()
        } else {
            throw CastError.sessionNotActive
        }
        
        // Update local time tracking
        await MainActor.run {
            if self.activeSession?.device.type == .sonos {
                self.sonosLocalStopState.clear()
                if resumingAfterLocalSonosStop {
                    // A failed Stop SOAP may have left a stale near-end position. Do not let a
                    // post-resume STOPPED poll misclassify that old position as another finish.
                    self.activeSession?.position = 0
                }
            }
            if case .video = self.currentCast {
                self.activeSession?.playbackStartDate = Date()
                self.activeSession?.isPlaying = true
                self.isVideoCastPlaying = true
            } else {
                self.resolvedAudioEngine.resumeCastPlayback()
            }
        }
    }
    
    /// Seek to a position on the cast device
    func seek(to time: TimeInterval) async throws {
        let seekSession = activeSession

        if chromecastManager.activeSession != nil {
            chromecastManager.seek(to: time)
        } else if upnpManager.activeSession != nil {
            try await upnpManager.seek(to: time)
        } else if plexPlayerManager.activeSession != nil {
            try await plexPlayerManager.seek(to: time)
        } else {
            throw CastError.sessionNotActive
        }
        
        // Re-anchor audio and video cast tracking immediately. Sonos seeks are fire-and-forget;
        // without this update, a near-EOF seek can finish before the next poll and STOPPED is then
        // classified using the stale pre-seek position as an external stop instead of a track end.
        await MainActor.run {
            guard let session = self.activeSession, session === seekSession else { return }
            session.updateTrackingAfterSeek(to: time)
            if session.device.type == .sonos {
                self.sonosRecentSeek = session.isPlaying
                    ? (session: session, target: time, requestedAt: Date())
                    : nil
            }
        }
    }
    
    // MARK: - Volume Control
    
    /// Set volume on the cast device (0.0 - 1.0)
    @MainActor
    func setVolume(_ volume: Float) async throws {
        if chromecastManager.activeSession != nil {
            // Chromecast uses an ordered socket, so out-of-order landing isn't a concern.
            chromecastManager.setVolume(volume)
        } else if upnpManager.activeSession != nil {
            // Route UPnP/Sonos through the coalescer so a fast slider drag lands monotonically (GH #414).
            let volumePercent = max(0, min(100, Int((volume * 100).rounded())))
            await sonosVolumeCoalescer.submit(volumePercent)
        } else if plexPlayerManager.activeSession != nil {
            await plexPlayerManager.setVolume(max(0, min(100, Int((volume * 100).rounded()))))
        } else {
            throw CastError.sessionNotActive
        }
    }
    
    /// Get current volume from the cast device (0.0 - 1.0)
    func getVolume() async -> Float {
        if chromecastManager.activeSession != nil {
            return chromecastManager.getVolume()
        } else if upnpManager.activeSession != nil {
            if let volume = try? await upnpManager.getVolume() {
                return Float(volume) / 100.0
            }
        }
        return 0
    }
    
    /// Set mute state on the cast device
    func setMute(_ muted: Bool) async throws {
        if chromecastManager.activeSession != nil {
            chromecastManager.setMuted(muted)
        } else if upnpManager.activeSession != nil {
            // No retries: a rapid re-toggle should supersede, not queue behind a stale retry.
            try await upnpManager.setMute(muted, retries: 0)
        } else {
            throw CastError.sessionNotActive
        }
    }
    
    // MARK: - Sonos Playback State Polling (Fix 1)
    
    /// Start polling Sonos for playback state and position
    private func startSonosPolling() {
        NSLog("CastManager: Starting Sonos polling (5s interval)")
        stopSonosPolling()
        DispatchQueue.main.async {
            self.sonosPollingTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
                self?.pollSonosState()
            }
            RunLoop.main.add(self.sonosPollingTimer!, forMode: .common)
        }
    }

    /// Stop Sonos playback state polling
    private func stopSonosPolling() {
        if sonosPollingTimer != nil {
            NSLog("CastManager: Stopping Sonos polling")
        }
        sonosPollingTimer?.invalidate()
        sonosPollingTimer = nil
    }
    
    /// Poll Sonos transport state and sync position with AudioEngine
    private func pollSonosState() {
        // Capture the session this poll belongs to. A failing poll takes ~5s (SOAP timeout)
        // and the timer fires every 5s, so an in-flight poll can outlive a teardown + re-cast
        // (stopSonosPolling only invalidates the timer; it can't cancel a running Task). Bind the
        // result to this session so a stale failure can't increment/tear down a newer one, and a
        // stale success can't write its position into it. CastSession is a class, so === is identity.
        let polledSession = activeSession
        Task {
            // Captured before the two SOAP reads: a replacement cast that starts during them makes this result
            // span a track change, so the stale STOPPED of the outgoing song is discarded, not read as a stop.
            let polledGeneration = await MainActor.run { castTrackGeneration }
            guard let result = await upnpManager.pollSonosPlaybackState() else {
                await MainActor.run {
                    // Ignore results from a poll that belonged to an already-replaced session.
                    guard self.activeSession === polledSession else {
                        NSLog("CastManager: Sonos poll failure ignored — session changed since poll started")
                        return
                    }
                    // Ignore poll failures once we're no longer routing audio to a cast (post-stop races).
                    guard self.resolvedAudioEngine.isAudioCastRoutingActive else { return }
                    consecutiveSonosPollFailures += 1
                    NSLog("CastManager: Sonos poll failed (%d consecutive) — %@",
                          consecutiveSonosPollFailures, self.activeSession?.device.name ?? "nil")
                    if consecutiveSonosPollFailures >= maxConsecutiveSonosPollFailures {
                        NSLog("CastManager: Sonos unreachable after %d poll failures — tearing down session",
                              consecutiveSonosPollFailures)
                        // Teardown is enqueued async via the inflight serializer and may run later,
                        // but the 5s timer keeps firing until _stopCastingCore() calls stopSonosPolling().
                        // Stop the timer and reset the counter now so a poll in the meantime can't
                        // re-trip the threshold and enqueue a second teardown.
                        stopSonosPolling()
                        consecutiveSonosPollFailures = 0
                        _ = enqueueInflight { [self] in
                            await _stopCastingCore()
                            await CueCast.shared.removeAll()
                        }
                    }
                }
                return
            }

            await MainActor.run {
                // Ignore results from a poll that belonged to an already-replaced session, so a stale
                // success can't reset the new session's failure counter or overwrite its position.
                guard self.activeSession === polledSession,
                      self.castTrackGeneration == polledGeneration else {
                    NSLog("CastManager: Sonos poll result ignored — session changed since poll started")
                    return
                }
                consecutiveSonosPollFailures = 0
                let engine = self.resolvedAudioEngine
                guard engine.isAudioCastRoutingActive else {
                    NSLog("CastManager: Sonos poll result ignored — audio cast routing inactive")
                    return
                }
                let track = engine.currentTrack
                let session = self.activeSession
                let startupElapsed = self.sonosTrackStartDate.map { Date().timeIntervalSince($0) } ?? .infinity
                let engineNow = engine.currentTime
                NSLog("CastManager: Sonos poll — state=%@ t=%.1f dur=%.1f sessionT=%.1f sessionDur=%.1f engineT=%.1f engineState=%@ seen=%d startup=%.1f url=%@ track='%@' subsonic=%@",
                      result.state,
                      result.position,
                      result.duration,
                      session?.position ?? -1,
                      session?.duration ?? -1,
                      engineNow,
                      String(describing: engine.state),
                      self.sonosHasSeenActivePlayback ? 1 : 0,
                      startupElapsed.isFinite ? startupElapsed : -1,
                      session?.currentURL?.redacted ?? "nil",
                      track?.title ?? "nil",
                      track?.subsonicId ?? "nil")
                
                switch result.state {
                case "PLAYING":
                    self.sonosHasSeenActivePlayback = true
                    // A PLAYING poll that races the Stop SOAP leaves the state at `.requested`.
                    // Only PLAYING observed after STOPPED represents a genuine external restart.
                    self.sonosLocalStopState.observePlaying()
                    // Observe (do not change) the incoming sync for the stuck-clock signature.
                    if result.position == 0 && result.duration == 0 {
                        if castClockLoggingEnabled {
                            NSLog("CastManager: [CLOCKDBG] PLAYING poll carries position=0 duration=0 (likely failed getPositionInfo) — overwriting engineT=%.1f sessionT=%.1f; clock will reset",
                                  engineNow, session?.position ?? -1)
                        }
                    } else if engineNow > result.position + 2.0 {
                        if castClockLoggingEnabled {
                            NSLog("CastManager: [CLOCKDBG] PLAYING poll REWINDS clock: engineT=%.1f -> result.position=%.1f (delta=%.1f)",
                                  engineNow, result.position, engineNow - result.position)
                        }
                    }
                    if result.duration > 0, (session?.duration ?? 0) == 0 {
                        if castClockLoggingEnabled {
                            NSLog("CastManager: [CLOCKDBG] Sonos reports duration=%.1f but session.duration=0 (Plex nil-duration?)", result.duration)
                        }
                    }
                    // Sync position from Sonos and reset playbackStartDate so currentTime interpolates
                    self.activeSession?.position = result.position
                    self.activeSession?.playbackStartDate = Date()
                    self.activeSession?.isPlaying = true
                    engine.updateCastPosition(
                        currentTime: result.position,
                        isPlaying: true,
                        isBuffering: false
                    )
                case "PAUSED_PLAYBACK":
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false
                    if engine.state == .playing {
                        engine.pauseCastPlayback()
                        NSLog("CastManager: Sonos reported PAUSED (external pause detected)")
                    }
                case "STOPPED", "NO_MEDIA_PRESENT":
                    if self.castReplacementsPending > 0 {
                        NSLog("CastManager: Sonos reported %@ while a replacement track is being cast — not a stop", result.state)
                        return
                    }
                    let locallyStopped = self.sonosLocalStopState.suppressesNaturalFinish
                    if !locallyStopped,
                       !self.sonosHasSeenActivePlayback,
                       result.position <= 0.5,
                       startupElapsed < self.sonosStartupStopGraceInterval {
                        NSLog("CastManager: Sonos reported %@ at startup t=%.1f after %.1fs — waiting for playback",
                              result.state, result.position, startupElapsed)
                        return
                    }
                    // Classify BEFORE clearing playbackStartDate — once it's nil, `engine.currentTime`
                    // falls back to the stale session.position. Sonos reports position 0 at STOPPED,
                    // so read the interpolated engine clock, not result.position.
                    let lastKnownPosition = engine.currentTime
                    let expectedDuration = track?.duration ?? session?.duration ?? 0
                    let stoppedAfterNearEndSeek: Bool
                    if let recentSeek = self.sonosRecentSeek,
                       let session,
                       recentSeek.session === session {
                        stoppedAfterNearEndSeek = Self.sonosStopFollowsNearEndSeek(
                            position: lastKnownPosition,
                            expectedDuration: expectedDuration,
                            seekTarget: recentSeek.target,
                            elapsedSinceSeek: Date().timeIntervalSince(recentSeek.requestedAt),
                            nearEndWindow: self.sonosNearEndSeekWindow,
                            stopGraceInterval: self.sonosPostSeekStopGraceInterval)
                    } else {
                        stoppedAfterNearEndSeek = false
                    }

                    if locallyStopped {
                        self.sonosRecentSeek = nil
                        self.sonosLocalStopState.observeStopped()
                        self.activeSession?.position = 0
                        self.activeSession?.playbackStartDate = nil
                        self.activeSession?.isPlaying = false
                        if engine.state != .stopped {
                            engine.resetCastTime()
                        }
                        NSLog("CastManager: Sonos reported %@ after an app-initiated Stop — keeping playback stopped",
                              result.state)
                        CastManager.postNotificationOnMain(name: Self.playbackStateDidChangeNotification)
                        return
                    }

                    let endedNaturally = stoppedAfterNearEndSeek || Self.sonosStopIsNaturalFinish(
                        position: lastKnownPosition,
                        expectedDuration: expectedDuration,
                        tolerance: self.sonosNaturalFinishTolerance,
                        locallyStopped: locallyStopped)

                    self.sonosRecentSeek = nil
                    self.activeSession?.playbackStartDate = nil
                    self.activeSession?.isPlaying = false

                    if endedNaturally {
                        NSLog("CastManager: Sonos reported %@ at %.1f/%.1f — treating as track finish (track='%@' postSeek=%d)",
                              result.state, lastKnownPosition, expectedDuration, track?.title ?? "nil",
                              stoppedAfterNearEndSeek ? 1 : 0)
                        engine.castPlaybackDidEndNaturally()
                        return
                    }

                    NSLog("CastManager: Sonos reported %@ - playback ended externally (track='%@' subsonic=%@ sonosT=%.1f engineT=%.1f expDur=%.1f sessionT=%.1f url=%@ seen=%d local=%d)",
                          result.state,
                          track?.title ?? "nil",
                          track?.subsonicId ?? "nil",
                          result.position,
                          lastKnownPosition,
                          expectedDuration,
                          session?.position ?? -1,
                          session?.currentURL?.redacted ?? "nil",
                          self.sonosHasSeenActivePlayback ? 1 : 0,
                          locallyStopped ? 1 : 0)
                    // Don't auto-disconnect, just update state so UI reflects reality
                    engine.pauseCastPlayback()
                    CastManager.postNotificationOnMain(name: Self.playbackStateDidChangeNotification)
                    CastManager.postNotificationOnMain(name: Self.audioCastDidEndNotification)
                case "TRANSITIONING":
                    // Sonos is loading/buffering - don't change state, just wait
                    break
                default:
                    NSLog("CastManager: Unknown Sonos state: %@", result.state)
                }
            }
        }
    }
    
    // MARK: - Mac Sleep/Wake Handling (Fix 8)
    
    @objc private func handleWillSleep() {
        NSLog("CastManager: Mac going to sleep, casting will be interrupted")
        // Nothing to do proactively -- Sonos will stop on its own when it can't reach the server
    }
    
    @objc private func handleDidWake() {
        NSLog("CastManager: Mac woke up, checking cast state")
        
        Task {
            // Wait a moment for network to reconnect
            try? await Task.sleep(nanoseconds: 2_000_000_000) // 2 seconds
            
            // Check if LocalMediaServer IP changed
            if let oldIP = LocalMediaServer.shared.localIPAddress,
               let newIP = LocalMediaServer.shared.refreshIPAddress(),
               oldIP != newIP {
                NSLog("CastManager: IP changed after wake (%@ -> %@)", oldIP, newIP)
            }

            upnpManager.refreshNetworkStateAfterWake()

            guard isCasting else { return }
            
            // Poll Sonos to see if it's still playing
            if let result = await upnpManager.pollSonosPlaybackState() {
                NSLog("CastManager: Post-wake Sonos state: %@, position: %.1f", result.state, result.position)
                if result.state == "STOPPED" || result.state == "NO_MEDIA_PRESENT" {
                    NSLog("CastManager: Sonos stopped during sleep")
                    await MainActor.run {
                        self.resolvedAudioEngine.pauseCastPlayback()
                        NotificationCenter.default.post(name: Self.playbackStateDidChangeNotification, object: nil)
                    }
                }
            }
        }
    }
    
    // MARK: - Sonos Group Topology Refresh (Fix 9)
    
    /// Start periodic group topology refresh during Sonos casting
    private func startTopologyRefresh() {
        stopTopologyRefresh()
        DispatchQueue.main.async {
            self.topologyRefreshTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
                Task {
                    await self?.refreshSonosGroups()
                }
            }
        }
    }
    
    /// Stop periodic group topology refresh
    private func stopTopologyRefresh() {
        topologyRefreshTimer?.invalidate()
        topologyRefreshTimer = nil
    }
    
    // MARK: - Proxy URL Preparation
    
    /// Prepare a proxy URL for casting a Subsonic/Jellyfin track to Sonos.
    /// Starts LocalMediaServer if needed, rewrites localhost URLs, detects content type
    /// via upstream HEAD request when track.contentType is nil, and registers the proxy.
    /// Returns the proxy URL and the effective content type for DIDL-Lite metadata.
    private func prepareProxyURL(for track: Track, device: CastDevice, contentTypeOverride: String? = nil) async throws -> (url: URL, contentType: String?) {
        if !LocalMediaServer.shared.isRunning {
            do {
                try await LocalMediaServer.shared.start()
            } catch {
                throw CastError.localServerError("Could not start local media server: \(error.localizedDescription)")
            }
        }
        
        let rewrittenURL = rewriteLocalhostForCasting(track.url)
        
        // Detect content type from upstream if track doesn't have it
        var effectiveContentType = contentTypeOverride ?? track.contentType
        if effectiveContentType == nil {
            effectiveContentType = await detectUpstreamContentType(rewrittenURL)
            NSLog("CastManager: Detected upstream content type: %@", effectiveContentType ?? "nil")
        }
        
        let debugLabel = "\(track.title) [subsonic=\(track.subsonicId ?? "nil") jellyfin=\(track.jellyfinId ?? "nil") emby=\(track.embyId ?? "nil")]"
        guard let proxyURL = LocalMediaServer.shared.registerStreamURL(rewrittenURL, contentType: effectiveContentType, debugLabel: debugLabel) else {
            throw CastError.localServerError("Could not register stream with local media server")
        }
        
        return (proxyURL, effectiveContentType)
    }
    
    /// Send a HEAD request to an upstream URL to detect its Content-Type.
    /// Returns the MIME type if it starts with "audio/", nil otherwise.
    private func detectUpstreamContentType(_ url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              let ct = http.value(forHTTPHeaderField: "Content-Type"),
              (ct.hasPrefix("audio/") || ct.hasPrefix("video/")) else {
            NSLog("CastManager: HEAD content type detection failed or returned unsupported media for %@", url.host ?? "unknown")
            return nil
        }
        NSLog("CastManager: HEAD response Content-Type: %@", ct)
        return ct
    }
    
    // MARK: - Content Type Detection (Fix 2)
    
    /// Detect audio content type from a file extension string (e.g. "flac" -> "audio/flac")
    static func detectAudioContentType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "mp3":                   return "audio/mpeg"
        case "flac":                  return "audio/flac"
        case "m4a", "aac":            return "audio/mp4"
        case "wav":                   return "audio/wav"
        case "aiff", "aif":          return "audio/aiff"
        case "ogg":                   return "audio/ogg"
        case "opus":                  return "audio/opus"
        case "wma":                   return "audio/x-ms-wma"
        case "alac":                  return "audio/mp4"
        default:                      return "audio/mpeg"  // Safe default
        }
    }
    
    /// Detect audio content type from URL path extension
    static func detectAudioContentType(for url: URL) -> String {
        // A radio HLS playlist is not audio: the receiver needs the playlist type to fetch its variants.
        if HLSAudioSource.handles(url), RadioManager.shared.isActive { return "application/x-mpegURL" }
        return detectAudioContentType(forExtension: url.pathExtension)
    }

    private static func isAudioContentType(_ contentType: String?) -> Bool {
        guard let mimeType = contentType?
            .split(separator: ";", maxSplits: 1)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() else {
            return false
        }
        return mimeType.hasPrefix("audio/")
    }

    // MARK: - Sonos Format Compatibility

    /// Extensions that Sonos hardware cannot decode regardless of resolution.
    /// ALAC: decoder absent on S1 devices. AIFF: not in Sonos's UPnP supported-format list.
    /// WavPack (.wv): unsupported codec on all Sonos hardware.
    /// Monkey's Audio (.ape): proprietary codec, not supported by Sonos.
    /// Opus: not in the speaker's `GetProtocolInfo`; it answers 500. A local file is cast as FLAC (`sonosNeedsFLAC`).
    static let sonosUnsupportedExtensions: Set<String> = ["alac", "aiff", "aif", "wv", "ape", "opus"]

    /// Sonos S1 fails above 48 kHz PCM; use as conservative safe limit.
    static let sonosMaxSampleRate: Int = 48000

    /// Lossless extensions whose unknown sample rate is unsafe for remote streams.
    private static let sonosLosslessExtensions: Set<String> = ["flac", "wav"]

    /// Map common audio MIME types to their extension equivalent for format checking.
    private static func contentTypeToExtension(_ ct: String) -> String {
        let mimeType = ct
            .split(separator: ";", maxSplits: 1)
            .first
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? ""

        switch mimeType {
        case "audio/x-aiff", "audio/aiff":  return "aiff"
        case "audio/alac", "audio/x-alac":  return "alac"
        case "audio/flac", "audio/x-flac":  return "flac"
        case "audio/opus":                  return "opus"
        case "audio/wav", "audio/x-wav":    return "wav"
        default:                            return ""
        }
    }

    private static func sonosFormatExtension(for track: Track) -> String {
        let urlExtension = track.url.pathExtension.lowercased()
        if !urlExtension.isEmpty { return urlExtension }
        return track.contentType.map(contentTypeToExtension) ?? ""
    }

    /// Best-effort Sonos sample rate when track metadata has no rate.
    /// Plex can resolve it from server metadata; local files are probed directly.
    /// Do not gate this on the URL extension or MIME type: a known high sample rate
    /// must never bypass Sonos's 48 kHz ceiling merely because its container is unknown.
    static func resolveSonosSampleRate(for track: Track) async -> Int? {
        if let sampleRate = track.sampleRate { return sampleRate }

        if let ratingKey = track.plexRatingKey {
            let sampleRate = await PlexManager.shared.fetchSampleRate(for: ratingKey)
            NSLog("CastManager: resolved Sonos sample rate for '%@' via Plex: %@",
                  track.title, sampleRate.map { "\($0) Hz" } ?? "nil")
            return sampleRate
        }

        guard track.url.isFileURL else { return nil }
        let sampleRate = await probeLocalSampleRate(track.url)
        NSLog("CastManager: resolved Sonos sample rate for '%@' via local file probe: %@",
              track.title, sampleRate.map { "\($0) Hz" } ?? "nil")
        return sampleRate
    }

    private static func probeLocalSampleRate(_ url: URL) async -> Int? {
        // AVAudioFile is the most reliable path for ordinary local PCM/lossless files.
        if let audioFile = try? AVAudioFile(forReading: url),
           let sampleRate = normalizedSampleRate(audioFile.processingFormat.sampleRate) {
            return sampleRate
        }

        // Load AVAsset properties asynchronously rather than repeating Track.init's
        // synchronous fallback, which may have observed an incompletely loaded asset.
        let asset = AVURLAsset(url: url)
        guard let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
              let audioTrack = audioTracks.first,
              let formatDescriptions = try? await audioTrack.load(.formatDescriptions),
              let formatDescription = formatDescriptions.first,
              let description = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee else {
            return nil
        }
        return normalizedSampleRate(description.mSampleRate)
    }

    private static func normalizedSampleRate(_ sampleRate: Double) -> Int? {
        guard sampleRate.isFinite, sampleRate > 0, sampleRate <= Double(Int.max) else {
            return nil
        }
        return Int(sampleRate.rounded())
    }

    /// Returns false if the track format or known sample rate is unsupported by Sonos.
    /// Falls back to `track.contentType` when the URL has no file extension
    /// (e.g. server-streamed tracks from Subsonic/Jellyfin/Emby/Plex).
    static func isSonosCompatible(_ track: Track, sampleRateOverride: Int? = nil,
                                   allowUnknownSampleRate: Bool = false) -> Bool {
        let ext = sonosFormatExtension(for: track)

        // The MIME type counts even when the URL has an extension: a server names the codec, not the container.
        let codecExt = track.contentType.map(contentTypeToExtension) ?? ""
        if sonosUnsupportedExtensions.contains(ext) || codecExt == "opus", !sonosNeedsFLAC(track) { return false }

        // The hardware limit applies regardless of which container or MIME type
        // identified the audio. Restricting this check to FLAC/WAV let high-rate
        // tracks with an unfamiliar extension or content type reach the speaker.
        let effectiveSampleRate = sampleRateOverride ?? track.sampleRate
        if let sampleRate = effectiveSampleRate, sampleRate > sonosMaxSampleRate {
            return false
        }

        if sonosLosslessExtensions.contains(ext) {
            if effectiveSampleRate == nil && !allowUnknownSampleRate {
                return false  // nil SR in strict mode → block
            }
            // nil SR + allowUnknownSampleRate → pass through (let caller fetch and verify)
        }

        return true
    }

    // MARK: - Sonos Radio URI (Fix 10)
    
    /// Convert HTTP radio stream URL to Sonos x-rincon-mp3radio:// scheme for better buffering
    private func sonosRadioURL(for url: URL, device: CastDevice) -> URL {
        // Only for Sonos devices, only for http:// streams, only for radio
        // An HLS playlist is not an MP3 stream: the rewrite would hand Sonos the manifest as one.
        guard device.type == .sonos,
              url.scheme == "http" || url.scheme == "https",
              !HLSAudioSource.handles(url),
              RadioManager.shared.isActive else {
            return url
        }
        // Replace http:// with x-rincon-mp3radio://
        var urlString = url.absoluteString
        if urlString.hasPrefix("http://") {
            urlString = "x-rincon-mp3radio://" + urlString.dropFirst(7)
        } else if urlString.hasPrefix("https://") {
            urlString = "x-rincon-mp3radio://" + urlString.dropFirst(8)
        }
        return URL(string: urlString) ?? url
    }
    
    // MARK: - Error Handling
    
    /// Post an error notification for user feedback
    func postError(_ error: CastError) {
        let errorMessage = error.localizedDescription
        NSLog("CastManager: Error - %@", errorMessage)
        // Read now: a test has put it back by the time the block runs, and the alert then waits for a click.
        let isHeadless = AudioEngine.isHeadless
        
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: Self.errorNotification,
                object: nil,
                userInfo: ["error": error]
            )
            // A modal alert would block the CLI's main thread; it reports errors itself.
            guard !isHeadless else { return }

            // Show alert to user
            let alert = NSAlert()
            alert.messageText = "Casting Error"
            alert.informativeText = errorMessage
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }
    
    // MARK: - Helpers
    
    /// The server's artwork for a track, as the cast device reaches it; nil for a local file or a stream.
    func castArtworkURL(for track: Track, size: Int = 300) -> URL? {
        track.serverArtworkURL(size: size).map(rewriteLocalhostForCasting)
    }
    
    /// Redact sensitive tokens from URL for safe logging
    private func redactedURL(_ url: URL) -> String {
        url.redacted
    }
    
    /// Replace localhost/127.0.0.1 with the Mac's actual network IP for casting
    /// Cast devices (Sonos, Chromecast) can't reach localhost - they need the real IP
    private func rewriteLocalhostForCasting(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        
        // Check if host is localhost or loopback
        let host = components.host?.lowercased() ?? ""
        guard host == "localhost" || host == "127.0.0.1" || host == "::1" else {
            return url  // Not localhost, return unchanged
        }
        
        // Get the Mac's local network IP
        guard let localIP = LocalMediaServer.shared.localIPAddress else {
            NSLog("CastManager: WARNING - Cannot rewrite localhost URL, no local IP found")
            return url
        }
        
        NSLog("CastManager: Rewriting localhost to %@ for casting", localIP)
        components.host = localIP
        
        return components.url ?? url
    }
}

#if DEBUG
extension CastManager {
    var debugDiscoveredDevices: [CastDevice]? {
        get { _debugDiscoveredDevices }
        set { _debugDiscoveredDevices = newValue }
    }

    var debugActiveSessionForTesting: CastSession? {
        get { _debugActiveSession }
        set { _debugActiveSession = newValue }
    }

    func debugSetVideoCastingStateForTesting(_ isVideoCasting: Bool) {
        if isVideoCasting {
            if _debugActiveSession == nil {
                let dummyDevice = CastDevice(id: "debug-device", name: "Test TV",
                                            type: .chromecast, address: "127.0.0.1", port: 8009)
                let session = CastSession(device: dummyDevice)
                session.state = .casting
                _debugActiveSession = session
            }
            _debugActiveSession?.metadata = CastMetadata(
                title: _debugActiveSession?.metadata?.title ?? "Test Video",
                mediaType: .video
            )
        } else {
            _debugActiveSession = nil
        }
    }

    func debugSetActiveCastSessionForTesting(device: CastDevice, startPosition: TimeInterval, duration: TimeInterval) {
        let session = CastSession(device: device)
        session.state = .casting
        session.position = startPosition
        session.duration = duration
        session.playbackStartDate = Date()
        session.metadata = CastMetadata(title: "Test Video", mediaType: .video)
        _debugActiveSession = session
    }

    func debugSetAudioCastSessionForTesting(device: CastDevice) {
        let session = CastSession(device: device)
        session.state = .casting
        session.metadata = CastMetadata(title: "Test Audio Track", mediaType: .audio)
        _debugActiveSession = session
    }

    func debugSetActiveSessionStateForTesting(_ state: CastState) {
        _debugActiveSession?.state = state
        CastManager.postNotificationOnMain(name: Self.sessionDidChangeNotification)
    }

    @MainActor
    func debugRestoreChromecastLoadedStateAfterLoadForTesting() {
        guard let session = _debugActiveSession else { return }
        restoreChromecastLoadedStateAfterLoad(session)
    }

    func debugSetChromecastHasSeenActivePlaybackForTesting(_ value: Bool) {
        chromecastHasSeenActivePlayback = value
    }
}
#endif

// MARK: - PlexManager Extension for Casting

extension PlexManager {
    
    /// Get a castable stream URL with token embedded
    /// Cast devices can't send custom headers, so the token must be in the URL
    func getCastableStreamURL(for url: URL) -> URL? {
        guard let token = account?.authToken else { return url }
        
        // Check if this is a Plex URL
        guard url.absoluteString.contains("/library/") ||
              url.absoluteString.contains("/transcode/") else {
            return url
        }
        
        // Add token as query parameter if not already present
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var queryItems = components?.queryItems ?? []
        
        // Remove existing token if present
        queryItems.removeAll { $0.name == "X-Plex-Token" }
        
        // Add current token
        queryItems.append(URLQueryItem(name: "X-Plex-Token", value: token))
        
        components?.queryItems = queryItems
        return components?.url
    }
    
    /// Generate a cast-ready URL for a Plex track
    func getCastableStreamURL(for track: PlexTrack) -> URL? {
        guard let baseURL = streamURL(for: track) else { return nil }
        return getCastableStreamURL(for: baseURL)
    }
}
