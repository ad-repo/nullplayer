import AppKit

/// The Classic windows that roll up into a 14px strip.
enum ClassicShadeWindow: String, CaseIterable, Codable {
    case main, equalizer, playlist
}

extension SkinElements {
    /// Windowshade mode: a Classic window rolled up into a 14px strip of its own art. The main
    /// window's is in TITLEBAR.BMP, the equalizer's in EQ_EX.BMP, the playlist's in PLEDIT.BMP; the
    /// positions are measured from skins' sheets. Skin coordinates, top-left origin, unscaled.
    enum Windowshade {
        static let height: CGFloat = 14
        /// The width of the main window's strip and the equalizer's.
        static let width: CGFloat = 275

        enum Control: Equatable {
            case button(ButtonType)
            case position, volume, balance

            /// A slider follows the pointer.
            var isSlider: Bool {
                if case .button = self { return false }
                return true
            }
        }

        /// The roll-up button in a full-height title bar, whose glyph the title-bar art carries.
        static let rollUpButton = NSRect(x: 253, y: 0, width: 11, height: height)
        /// The playlist's, in its own right corner.
        static func playlistRollUpButton(width: CGFloat) -> NSRect {
            NSRect(x: width - 22, y: 0, width: 10, height: height)
        }

        enum Main {
            static let active = NSRect(x: 27, y: 29, width: 275, height: 14)
            static let inactive = NSRect(x: 27, y: 42, width: 275, height: 14)
            static let rollUpPressed = NSRect(x: 9, y: 18, width: 9, height: 9)
            static let unrollPressed = NSRect(x: 9, y: 27, width: 9, height: 9)
            static let positionTrack = NSRect(x: 0, y: 36, width: 17, height: 7)
            /// The position thumb leans with where it stands: left, middle, right.
            static let positionThumbs = [17, 20, 23].map { NSRect(x: $0, y: 36, width: 3, height: 7) }

            static let position = NSRect(x: 226, y: 4, width: 17, height: 7)
            static let visualization = NSRect(x: 79, y: 5, width: 38, height: 5)
            /// Minutes end left of the colon the art bakes in at 144; seconds start right of it.
            static let minutesEnd = NSPoint(x: 143, y: 4)
            static let seconds = NSPoint(x: 147, y: 4)
        }

        enum Equalizer {
            static let active = NSRect(x: 0, y: 0, width: 275, height: 14)
            static let inactive = NSRect(x: 0, y: 15, width: 275, height: 14)
            static let volumeThumbs = [1, 4, 7].map { NSRect(x: $0, y: 30, width: 3, height: 7) }
            static let balanceThumbs = [11, 14, 17].map { NSRect(x: $0, y: 30, width: 3, height: 7) }
            static let rollUpPressed = NSRect(x: 1, y: 38, width: 9, height: 9)
            static let unrollPressed = NSRect(x: 1, y: 47, width: 9, height: 9)
            static let closePressed = NSRect(x: 11, y: 47, width: 9, height: 9)

            static let volume = NSRect(x: 61, y: 4, width: 97, height: 7)
            static let balance = NSRect(x: 164, y: 4, width: 43, height: 7)
        }

        enum Playlist {
            static let leftCorner = NSRect(x: 72, y: 42, width: 25, height: 14)
            static let tile = NSRect(x: 72, y: 57, width: 25, height: 14)
            static let rightCornerActive = NSRect(x: 99, y: 42, width: 50, height: 14)
            static let rightCornerInactive = NSRect(x: 99, y: 57, width: 50, height: 14)
            static let closePressed = NSRect(x: 52, y: 42, width: 9, height: 9)
            static let rollUpPressed = NSRect(x: 62, y: 42, width: 9, height: 9)
            static let unrollPressed = NSRect(x: 150, y: 42, width: 9, height: 9)

            static let text = NSPoint(x: 5, y: 4)
            /// Where the song's length ends, clear of the corner's buttons.
            static func timeEnd(width: CGFloat) -> CGFloat { width - 33 }
        }

        /// Where each control is clicked on `window`'s strip, `width` wide.
        static func controls(of window: ClassicShadeWindow, width: CGFloat) -> [(control: Control, rect: NSRect)] {
            func full(_ x: CGFloat, _ width: CGFloat) -> NSRect { NSRect(x: x, y: 0, width: width, height: height) }
            switch window {
            case .main:
                // The full title bar's Minimize reaches a pixel into the seek track.
                let minimizeX = Main.position.maxX
                return [(.button(.close), TitleBar.HitPositions.closeButton), (.button(.shade), rollUpButton),
                        (.button(.minimize), full(minimizeX, rollUpButton.minX - minimizeX)), (.button(.menu), TitleBar.HitPositions.menuButton),
                        (.button(.previous), full(166, 10)), (.button(.play), full(176, 9)), (.button(.pause), full(185, 11)),
                        (.button(.stop), full(196, 9)), (.button(.next), full(205, 8)), (.button(.eject), full(213, 11)),
                        (.position, full(Main.position.minX, Main.position.width))]
            case .equalizer:
                return [(.button(.close), TitleBar.HitPositions.closeButton), (.button(.shade), rollUpButton),
                        (.volume, full(Equalizer.volume.minX, Equalizer.volume.width)),
                        (.balance, full(Equalizer.balance.minX, Equalizer.balance.width))]
            case .playlist:
                return [(.button(.close), full(width - 12, 12)), (.button(.shade), playlistRollUpButton(width: width))]
            }
        }

        static func control(at point: NSPoint, of window: ClassicShadeWindow, width: CGFloat) -> Control? {
            controls(of: window, width: width).first { $0.rect.contains(point) }?.control
        }

        /// The track a slider's thumb moves in, nil for a button.
        static func track(of control: Control) -> NSRect? {
            switch control {
            case .position: Main.position
            case .volume: Equalizer.volume
            case .balance: Equalizer.balance
            default: nil
            }
        }

        private static let thumbWidth: CGFloat = 3

        /// The thumb's place in `track` at `value`, 0 to 1.
        static func thumbRect(in track: NSRect, value: CGFloat) -> NSRect {
            NSRect(x: track.minX + ((track.width - thumbWidth) * min(1, max(0, value))).rounded(),
                   y: track.minY, width: thumbWidth, height: track.height)
        }

        /// The value under a pointer at `x`, the thumb centred on it.
        static func value(at x: CGFloat, in track: NSRect) -> CGFloat {
            min(1, max(0, (x - track.minX - thumbWidth / 2) / (track.width - thumbWidth)))
        }

        /// Which of a leaning thumb's three sprites shows at `value`.
        static func thumb(_ sprites: [NSRect], value: CGFloat) -> NSRect {
            sprites[min(sprites.count - 1, max(0, Int(value * CGFloat(sprites.count))))]
        }
    }
}
