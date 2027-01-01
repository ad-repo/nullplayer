import AppKit

/// Protocol abstracting the main player window.
/// Both the classic `MainWindowController` and modern `ModernMainWindowController`
/// conform to this protocol. `WindowManager` holds a reference to whichever is active,
/// allowing the rest of the app to be agnostic about which UI system is in use.
protocol MainWindowProviding: ModeDependentWindow {
    /// The underlying window
    var window: NSWindow? { get }

    /// Whether the window is currently visible
    var isWindowVisible: Bool { get }

    /// Show the window
    func showWindow(_ sender: Any?)

    /// Update the displayed track info (title, artist, bitrate, etc.)
    func updateTrackInfo(_ track: Track?)

    /// The station playing as `track` named another song, or none (`AudioEngine.playingTrack`).
    func radioSongDidChange(_ track: Track?)

    /// Update video track info display
    func updateVideoTrackInfo(title: String, artworkTrack: Track?)

    /// Clear video track info and revert to audio display
    func clearVideoTrackInfo()

    /// Update the time display
    func updateTime(current: TimeInterval, duration: TimeInterval)

    /// Update playback state indicators (play/pause/stop)
    func updatePlaybackState()

    /// Feed spectrum analyzer data for visualization
    func updateSpectrum(_ levels: [Float])

    /// Notify that the skin has changed and views should redraw
    func skinDidChange()

    /// Notify that window visibility of sibling windows changed (for toggle button states)
    func windowVisibilityDidChange()

    /// Mark the window content as needing redraw
    func setNeedsDisplay()

    /// The frame saved for the next launch, which `restoreFrame` or `clampRestoredFrame` is given back.
    var frameForPersistence: NSRect? { get }

    /// Constrain a frame restored from saved state to what this window can actually render.
    ///
    /// Classic and NullPlayer-modern main windows are fixed-size, so their saved frame is always
    /// valid. A `.wal` skin sizes itself from its own layout and is freely resizable between that
    /// layout's `minimum_*`/`maximum_*`, so a frame saved in another session (or another skin) can
    /// be smaller than anything the scene can draw. The saved top-left is always preserved.
    func clampRestoredFrame(_ frame: NSRect) -> NSRect

    /// The play queue changed. A skin that draws its own queue (`.wal`, `.wmz`) re-bases its
    /// selection onto the playing row and repaints, as the Classic and Modern playlists' `reloadData`
    /// do (M48). Classic, Original and Audion keep no queue here.
    func playlistContentDidChange()

    /// The queue's ∿ EQ profile row markers changed; the queue and its selection did not. A skin
    /// that draws its own queue repaints it.
    func playlistMarkersDidChange()

    /// The app is quitting: save what a skin's scripts would have saved on unload, which they are
    /// never given the chance to do (`.wmz` `onClose`, a ClassicPro strip's closed tabs).
    func prepareForTermination()
}

// MARK: - Default Implementations

extension MainWindowProviding {
    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    func setNeedsDisplay() {
        window?.contentView?.needsDisplay = true
    }

    var frameForPersistence: NSRect? { window?.frame }

    func clampRestoredFrame(_ frame: NSRect) -> NSRect { frame }

    func radioSongDidChange(_ track: Track?) { updateTrackInfo(track) }

    func playlistContentDidChange() {}

    func playlistMarkersDidChange() {}

    func prepareForTermination() {}
}

/// A main window whose size is its skin's own canvas (`.wal`, `.wmz`, an Audion face): UI Size
/// multiplies that canvas, not `Skin.mainWindowSize`. `WindowManager.applyDoubleSize` tells the
/// controller the scale, then sets the player's frame from `mainWindowSize(atScale:)`.
protocol SkinSizedMainWindow: MainWindowProviding {
    func applyUIScale(_ scale: CGFloat)
    /// The window size the skin wants at `scale`; nil when it cannot answer yet.
    func mainWindowSize(atScale scale: CGFloat) -> NSSize?
}

extension WinampModernMainWindowController: SkinSizedMainWindow {}
extension WMPMainWindowController: SkinSizedMainWindow {}

/// A main window whose skin opens top-level windows of its own beside the player, in a family whose
/// `PlayerUIControllerFamily.hasSkinOwnedWindows` says so: `WindowManager` manages and raises them
/// through this (`skinOwnedWindowsProvider`), with no branch per family.
protocol SkinOwnedWindowsProviding: MainWindowProviding {
    /// The skin's windows made so far, in the order they are raised, each as `WindowManager` manages
    /// it (`managedWindowRecords`).
    var managedSkinWindows: [ManagedSkinWindow] { get }
}

/// One of a skin's own windows as `WindowManager` manages it: in the centre stack or not, a snap
/// target or not.
struct ManagedSkinWindow {
    let window: NSWindow
    var centerStack = false
    var snapTarget = true
}

/// A main window that shows one skin file it loads itself (Audion's faces and Sonique's skins, both
/// `PlayerUIControllerFamily.isSingleCanvas`, and AIMP's skins, which may open windows of their own):
/// the skin decides its size, so a restored frame places
/// only its top-left. The family supplies its selection, its loader and what to show; choosing,
/// reloading and resetting the skin are shared. Nothing here assumes the skin is the family's only
/// window.
protocol SkinFileMainWindow: NSWindowController, SkinSizedMainWindow {
    associatedtype Skin
    var skinLoad: SkinLoadTask { get }
    var skinSelection: SkinSelection { get }
    /// The skin on screen, nil while the family's fallback stands in.
    var loadedSkinURL: URL? { get }
    /// The colours NullPlayer's own windows wear beside the skin on screen.
    var surfaceStyle: SkinnedSurfaceStyle { get }
    /// `surfaceStyle` with no skin on screen, and with no window yet.
    static var unskinnedSurfaceStyle: SkinnedSurfaceStyle { get }
    /// The selected skin's location, nil when nothing is selected; throws when the selection is gone.
    func selectedSkinURL() throws -> URL?
    static func loadSkin(at url: URL) async throws -> Skin
    /// Shows `shown`, or with nil the family's fallback, saying why when `error` is set.
    func present(_ shown: (skin: Skin, url: URL)?, error: Error?)

    // The Skins menu (`SkinFileMainWindow+SkinsMenu`).
    associatedtype Importer: SkinFileImporting
    /// The mode the family's window runs in, and the feature that gates it.
    static var mode: PlayerUIMode { get }
    static var feature: AppFeature { get }
    /// The family's installed skins and saved choice.
    static func importer() -> Importer
    /// The window's own panel for loading a skin from a file.
    func importFromPanel()
    /// Puts the window back where it was saved. A requirement, so a family whose user sizes the window
    /// (Plexamp) keeps its size; the default below places only the top-left, as the skin sizes the rest.
    func restoreFrame(_ frame: NSRect)
}

/// What the Skins menu needs of a skin-file family's installed skins (`SkinFileMainWindow`).
protocol SkinFileImporting {
    var folder: SkinInstallFolder { get }
    var selection: SkinSelection { get }
    /// Deletes the installed skin of that name, clearing the selection if it was that one. Asked
    /// from the Skins menu, on the main thread.
    @MainActor func removeSkin(named name: String) async throws
}

extension SkinFileMainWindow {
    func restoreFrame(_ frame: NSRect) {
        guard frame != .zero, let window else { return }
        window.setFrameTopLeftPoint(NSPoint(x: frame.minX, y: frame.maxY))
    }

    /// Loads the saved selection off the main thread, or shows the family's fallback when there is
    /// none or it fails. `switching`: a skin switch within the mode (chosen, imported), whose
    /// windows are placed afresh beside the skin as presented, as a `.wal` or `.wmz` switch places
    /// them. Launch passes nothing and its windows reopen where left.
    func reloadSelectedSkin(switching: Bool = false) {
        let url: URL?
        do {
            url = try selectedSkinURL()
        } catch {
            skinLoad.cancel()
            return presentOnScreen(nil, error: error, switching: switching)
        }
        guard let url else {
            skinLoad.cancel()
            return presentOnScreen(nil, error: nil, switching: switching)
        }
        skinLoad.run({ try await Self.loadSkin(at: url) },
                     done: { [weak self] skin in
                         self?.presentOnScreen((skin, url), error: nil, switching: switching)
                     },
                     failed: { [weak self] error in
                         self?.presentOnScreen(nil, error: error, switching: switching)
                     })
    }

    /// `present`, then every window brought back within reach. The window is the skin's size and
    /// keeps its top-left corner across a switch, so a smaller skin after one wider or taller than
    /// the screen, left with that corner past an edge, would otherwise open wholly off screen. After
    /// `present` returns, so the windows a switch carries open are rescued too.
    ///
    /// A switch forgets the placement before `present`, not when the load starts: a window the user
    /// opens while the incoming skin is still loading must not keep the outgoing skin's frame.
    private func presentOnScreen(_ shown: (skin: Skin, url: URL)?, error: Error?, switching: Bool) {
        if switching { WindowManager.shared.forgetSkinWindowPlacement() }
        present(shown, error: error)
        WindowManager.shared.ensureAllWindowsOnScreen()
    }

    func selectSkin(named name: String) {
        skinSelection.select(name)
        reloadSelectedSkin(switching: true)
    }

    /// After a removal, which clears the selection if it was that skin: one picked since stays.
    func skinWasRemoved() {
        if skinSelection.name == nil { resetToUnskinned() }
    }

    func resetToUnskinned() {
        skinLoad.cancel()
        skinSelection.reset()
        presentOnScreen(nil, error: nil, switching: true)
    }
}

extension AudionFaceMainWindowController: SkinFileMainWindow {}
extension SoniqueSkinMainWindowController: SkinFileMainWindow {}
