import AppKit

/// The tooltips of the windowshade strips and of the buttons that roll a window up.
extension ClassicTooltips {
    typealias Shade = SkinElements.Windowshade

    static func shadeAreas(of window: ClassicShadeWindow, width: CGFloat) -> [Area] {
        Shade.controls(of: window, width: width).compactMap { control, rect in
            text(for: control, of: window).map { Area(rect: rect, text: $0) }
        }
    }

    private static func text(for control: Shade.Control, of window: ClassicShadeWindow) -> (() -> String)? {
        switch control {
        case .position: return text(for: PlayerAction.seekPosition(0))
        case .volume: return text(for: PlayerAction.setVolume(0))
        case .balance: return text(for: PlayerAction.setBalance(0))
        case .button(.shade): return { "Roll Down" }
        case .button(.close) where window != .main: return { "Close" }
        case .button(let button): return mainWindowAction(for: button).flatMap { text(for: $0) }
        }
    }

    /// The main window's action for a button its strip has too.
    private static func mainWindowAction(for button: ButtonType) -> PlayerAction? {
        switch button {
        case .previous: return .previous
        case .play: return .play
        case .pause: return .pause
        case .stop: return .stop
        case .next: return .next
        case .eject: return .eject
        case .close: return .close
        case .minimize: return .minimize
        case .menu: return .openMainMenu
        default: return nil
        }
    }
}

extension ClassicShadeView {
    /// From the draw: the playlist's strip is drawn at the main window's scale.
    func placeTooltips() {
        tooltips.place(ClassicTooltips.shadeAreas(of: kind, width: skinWidth), on: self, viewRect: viewRect)
    }
}
