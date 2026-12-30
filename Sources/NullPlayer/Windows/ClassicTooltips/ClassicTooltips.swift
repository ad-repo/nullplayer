import AppKit

/// The tooltips of a Classic skin's window: each control's name, with its key where it has one and
/// its value where it is a slider. The standard macOS tooltip, so the skin's drawing is untouched.
///
/// A view keeps one of these, because AppKit doesn't retain a tooltip's owner. The conformance has to
/// be declared: without it AppKit shows the owner's `description`.
final class ClassicTooltips: NSObject, NSViewToolTipOwner {
    /// A control's place in the skin (top-down skin coordinates), and its text at the time it shows.
    struct Area {
        let rect: NSRect
        let text: () -> String
    }

    private var placed: [NSRect] = []
    private var texts: [NSView.ToolTipTag: () -> String] = [:]

    /// Puts `areas` on `view`; `viewRect` is the view's own conversion from the skin to itself. Call it
    /// whenever the view is laid out or drawn: areas that haven't moved are kept, so a tooltip on screen
    /// or about to show isn't lost.
    func place(_ areas: [Area], on view: NSView, viewRect: (NSRect) -> NSRect) {
        let rects = areas.map { viewRect($0.rect) }
        guard rects != placed else { return }
        placed = rects
        texts.keys.forEach(view.removeToolTip)
        texts = [:]
        for (area, rect) in zip(areas, rects) {
            texts[view.addToolTip(rect, owner: self, userData: nil)] = area.text
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        texts[tag]?() ?? ""
    }
}

// MARK: - Transport

extension ClassicTooltips {
    /// The five transport buttons, which both the main window and the playlist have, with the keys both
    /// answer (the main window by the key's place, as on a US keyboard; the playlist by its letter). While a
    /// video plays, play and pause are one toggle and previous and next skip within it (`WindowManager.perform`).
    static func text(for action: TransportAction, video: Bool = WindowManager.shared.isVideoActivePlayback) -> String {
        switch action {
        case .previous: return video ? "Back 10 Seconds (Z)" : "Previous (Z)"
        case .play: return video ? "Play/Pause (X)" : "Play (X)"
        case .pause: return video ? "Play/Pause (C)" : "Pause (C)"
        case .stop: return "Stop (V)"
        case .next: return video ? "Forward 10 Seconds (B)" : "Next (B)"
        }
    }
}

// MARK: - Main window

extension ClassicTooltips {
    /// The main window's controls, in the areas that take their clicks.
    static var mainWindowAreas: [Area] {
        RegionManager.shared.mainWindowRegions.compactMap { region in
            text(for: region.action).map { Area(rect: region.rect, text: $0) }
        }
    }

    /// `action`'s text; nil for one that isn't a control of the main window's, or needs no name.
    /// Of these buttons only the transport's have a key in `MainWindowView.keyDown`.
    static func text(for action: PlayerAction) -> (() -> String)? {
        switch action {
        case .previous: return { text(for: TransportAction.previous) }
        case .play: return { text(for: TransportAction.play) }
        case .pause: return { text(for: TransportAction.pause) }
        case .stop: return { text(for: TransportAction.stop) }
        case .next: return { text(for: TransportAction.next) }
        case .eject: return { "Open File" }
        case .shuffle: return { "Shuffle" }
        case .repeat: return { "Repeat" }
        case .toggleEQ: return { "Equalizer" }
        case .togglePlaylist: return { "Playlist" }
        case .openPlexBrowser: return { "Library Browser" }
        case .openMainMenu: return { "Visualizations" }
        case .minimize: return { "Minimize" }
        case .shade: return { "Roll Up" }
        case .close: return { "Quit" }
        case .clutterbar(.options): return { "Options Menu" }
        case .clutterbar(.alwaysOnTop): return { "Always on Top" }
        case .clutterbar(.fileInfo): return { "About Playing" }
        case .clutterbar(.doubleSize): return { "Double Size" }
        case .clutterbar(.visualization): return { "Visuals Menu" }
        case .setVolume: return { volume(WindowManager.shared.audioEngine.volume) }
        case .setBalance: return { balance(WindowManager.shared.audioEngine.balance) }
        case .seekPosition: return { position }
        default: return nil
        }
    }

    static func volume(_ value: Float) -> String {
        "Volume: \(Int((value * 100).rounded()))%"
    }

    static func balance(_ value: Float) -> String {
        let percent = Int((abs(value) * 100).rounded())
        return percent == 0 ? "Balance: Center" : "Balance: \(percent)% \(value < 0 ? "Left" : "Right")"
    }

    private static var position: String {
        let wm = WindowManager.shared
        return wm.isVideoActivePlayback ? position(wm.videoCurrentTime, of: wm.videoDuration)
            : position(wm.audioEngine.currentTime, of: wm.audioEngine.duration)
    }

    /// No times without a length, as on a radio station, where the bar can't seek either.
    static func position(_ time: TimeInterval, of duration: TimeInterval) -> String {
        guard duration.isFinite, duration > 0 else { return "Position" }
        let clock = { (seconds: TimeInterval) in PlaylistView.clock(Int(seconds), hours: true) }
        return "Position: \(clock(time)) / \(clock(duration))"
    }
}

// MARK: - Equalizer

extension ClassicTooltips {
    /// A slider's value in decibels; the preamp and the bands read alike.
    static func gain(_ name: String, _ value: Float) -> String {
        let tenths = (value * 10).rounded() / 10
        return tenths == 0 ? "\(name): 0 dB" : String(format: "%@: %+.1f dB", name, tenths)
    }

    /// The equalizer's band label ("310", "1K") as a frequency.
    static func frequency(_ label: String) -> String {
        label.hasSuffix("K") ? "\(label.dropLast()) kHz" : "\(label) Hz"
    }
}

extension EQView {
    var tooltipAreas: [ClassicTooltips.Area] {
        typealias Area = ClassicTooltips.Area
        let metrics = Metrics.classic
        // The roll-up button takes the clicks where the close button's area runs under it.
        return [Area(rect: SkinElements.TitleBar.HitPositions.closeButton) { "Close" },
                Area(rect: SkinElements.Windowshade.rollUpButton) { "Roll Up" },
                Area(rect: metrics.onOff) { "Equalizer On/Off" },
                Area(rect: metrics.auto) { "Auto: Preset by Genre" },
                Area(rect: metrics.presets) { "Presets" },
                Area(rect: metrics.preamp) { [weak self] in ClassicTooltips.gain("Preamp", self?.preamp ?? 0) }]
            + zip(metrics.bands, Layout.frequencies).enumerated().map { index, band in
                Area(rect: band.0) { [weak self] in
                    ClassicTooltips.gain(ClassicTooltips.frequency(band.1), self?.bands[index] ?? 0)
                }
            }
    }
}

// MARK: - Playlist

extension ClassicTooltips {
    /// The playlist's controls. The rows have none: a tooltip there would cover the next songs.
    static func playlistAreas(size: NSSize, closeWidth: CGFloat, winampStyle: Bool) -> [Area] {
        let close = Area(rect: NSRect(x: size.width - closeWidth, y: 0, width: closeWidth, height: 14)) { "Close" }
        guard winampStyle else { return [close] }
        let rollUp = Area(rect: Shade.playlistRollUpButton(width: size.width)) { "Roll Up" }
        return [close, rollUp] + SkinElements.Playlist.Editor.Control.allCases.map { control in
            Area(rect: SkinElements.Playlist.Editor.rect(for: control, size: size)) { text(for: control) }
        }
    }

    /// The keys are `WinampPlaylistBar.Hotkey`'s.
    static func text(for control: SkinElements.Playlist.Editor.Control) -> String {
        switch control {
        case .add: return "Add"
        case .remove: return "Remove"
        case .select: return "Select"
        case .misc: return "Sort and File Info"
        case .list: return "New, Save or Load Playlist"
        case .previous: return text(for: TransportAction.previous)
        case .play: return text(for: TransportAction.play)
        case .pause: return text(for: TransportAction.pause)
        case .stop: return text(for: TransportAction.stop)
        case .next: return text(for: TransportAction.next)
        case .eject: return "Add Files (L)"
        case .scrollUp: return "Scroll Up"
        case .scrollDown: return "Scroll Down"
        }
    }
}

extension PlaylistView {
    /// From the draw, not the layout: the controls are drawn and clicked at the main window's scale, which
    /// changes without this view being laid out. The Classic family's own playlist only.
    func placeTooltips() {
        guard canChooseStyle else { return }
        tooltips.place(ClassicTooltips.playlistAreas(size: effectiveWindowSize, closeWidth: Layout.closeWidth,
                                                     winampStyle: isWinampStyle), on: self, viewRect: viewRect)
    }

    /// Where `rect` of the skin (top-down) is in this view: the inverse of `convertToSkinCoordinates`.
    func viewRect(_ rect: NSRect) -> NSRect {
        let scale = WindowManager.shared.playlistChromeScale
        return NSRect(x: rect.minX * scale, y: (effectiveWindowSize.height - rect.maxY) * scale,
                      width: rect.width * scale, height: rect.height * scale)
    }
}
