import AppKit

// MARK: - Player Actions

/// All possible actions from UI interactions
enum PlayerAction: Equatable {
    // Transport controls
    case previous
    case play
    case pause
    case stop
    case next
    case eject
    
    // Window controls
    case close
    case minimize
    case shade

    // Toggle controls
    case shuffle
    case `repeat`
    case toggleEQ
    case togglePlaylist
    
    // Sliders
    case seekPosition(CGFloat)  // 0.0 - 1.0
    case setVolume(CGFloat)     // 0.0 - 1.0
    case setBalance(CGFloat)    // -1.0 to 1.0
    
    // Playlist actions
    case playlistAdd
    case playlistAddDir
    case playlistAddFile
    case playlistRemove
    case playlistRemoveAll
    case playlistRemoveCrop
    case playlistSelectAll
    case playlistSelectNone
    case playlistSelectInvert
    case playlistSortByTitle
    case playlistSortByPath
    case playlistReverse
    case playlistRandomize
    
    // Generic slider interaction
    case sliderDrag(SliderType, CGFloat)
    
    // Menu actions
    case openMainMenu
    
    // Clutterbar (O A I D V)
    case clutterbar(SkinElements.Clutterbar.Button)

    // Plex
    case openPlexBrowser
    
    // Spectrum
    case toggleSpectrum

    // The free-scale grip (`FreeScaleDrag`)
    case resizeGrip
}

// MARK: - Clickable Region

/// Defines a clickable area with associated action
struct ClickableRegion {
    let rect: NSRect
    let action: PlayerAction
    let cursorType: CursorType
    
    init(rect: NSRect, action: PlayerAction, cursor: CursorType = .normal) {
        self.rect = rect
        self.action = action
        self.cursorType = cursor
    }
}

/// Cursor types for different regions
enum CursorType {
    case normal
    case pointer    // Hand cursor for buttons
    case hResize    // Horizontal resize for sliders
    case move       // Move cursor for window dragging
    case diagonalResize  // The free-scale grip (`FreeScaleDrag.cursor`)
}

// MARK: - Region Manager

/// Manages clickable regions for all windows
class RegionManager {
    
    // MARK: - Singleton
    
    static let shared = RegionManager()
    
    private init() {}
    
    // MARK: - Main Window Regions
    
    /// All clickable regions for the main window (275x116)
    /// Note: Y coordinates are in skin's coordinate system (top-down)
    /// Convert to macOS coordinates (bottom-up) when using
    lazy var mainWindowRegions: [ClickableRegion] = {
        var regions: [ClickableRegion] = []
        
        // Window control buttons (top right) - close first for priority
        // Enlarged hit areas extend to window edges for easier clicking
        regions.append(ClickableRegion(
            rect: SkinElements.TitleBar.HitPositions.closeButton,
            action: .close,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: SkinElements.TitleBar.HitPositions.minimizeButton,
            action: .minimize,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: SkinElements.Windowshade.rollUpButton,
            action: .shade,
            cursor: .pointer
        ))
        
        // Menu button (top left) - enlarged hit area
        regions.append(ClickableRegion(
            rect: SkinElements.TitleBar.HitPositions.menuButton,
            action: .openMainMenu,
            cursor: .pointer
        ))
        
        for button in SkinElements.Clutterbar.Button.allCases {
            regions.append(ClickableRegion(rect: button.rect, action: .clutterbar(button), cursor: .pointer))
        }

        // Transport buttons
        regions.append(ClickableRegion(
            rect: NSRect(x: 16, y: 88, width: 23, height: 18),
            action: .previous,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: NSRect(x: 39, y: 88, width: 23, height: 18),
            action: .play,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: NSRect(x: 62, y: 88, width: 23, height: 18),
            action: .pause,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: NSRect(x: 85, y: 88, width: 23, height: 18),
            action: .stop,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: NSRect(x: 108, y: 88, width: 22, height: 18),
            action: .next,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: NSRect(x: 136, y: 89, width: 22, height: 16),
            action: .eject,
            cursor: .pointer
        ))
        
        // Shuffle/Repeat buttons
        regions.append(ClickableRegion(
            rect: NSRect(x: 164, y: 89, width: 47, height: 15),
            action: .shuffle,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: NSRect(x: 211, y: 89, width: 28, height: 15),
            action: .repeat,
            cursor: .pointer
        ))
        
        // EQ/Playlist toggle buttons
        regions.append(ClickableRegion(
            rect: NSRect(x: 219, y: 58, width: 23, height: 12),
            action: .toggleEQ,
            cursor: .pointer
        ))
        regions.append(ClickableRegion(
            rect: NSRect(x: 242, y: 58, width: 23, height: 12),
            action: .togglePlaylist,
            cursor: .pointer
        ))
        
        // Note: Spectrum analyzer area uses double-click to open (handled in MainWindowView)
        
        // Position slider (seek bar)
        regions.append(ClickableRegion(
            rect: NSRect(x: 16, y: 72, width: 248, height: 10),
            action: .seekPosition(0),  // Actual value calculated during interaction
            cursor: .hResize
        ))
        
        // Volume slider
        regions.append(ClickableRegion(
            rect: NSRect(x: 107, y: 57, width: 68, height: 13),
            action: .setVolume(0),
            cursor: .hResize
        ))
        
        // Balance slider
        regions.append(ClickableRegion(
            rect: NSRect(x: 177, y: 57, width: 38, height: 13),
            action: .setBalance(0),
            cursor: .hResize
        ))
        
        // Logo area (bottom-right corner) - opens Plex browser
        regions.append(ClickableRegion(
            rect: NSRect(x: 248, y: 91, width: 20, height: 20),
            action: .openPlexBrowser,
            cursor: .pointer
        ))

        // The free-scale grip, last so that every control above it wins where they overlap.
        let grip = FreeScaleDrag.gripSize
        regions.append(ClickableRegion(
            rect: NSRect(x: Skin.baseMainSize.width - grip, y: Skin.baseMainSize.height - grip,
                         width: grip, height: grip),
            action: .resizeGrip,
            cursor: .diagonalResize
        ))

        return regions
    }()
    
    // MARK: - Playlist Window Regions
    
    /// Clickable regions for playlist window (dynamically sized)
    func playlistRegions(for bounds: NSRect) -> [ClickableRegion] {
        var regions: [ClickableRegion] = []
        
        // Close button (top right)
        regions.append(ClickableRegion(
            rect: NSRect(x: bounds.width - 11, y: 3, width: 9, height: 9),
            action: .close,
            cursor: .pointer
        ))
        
        // Bottom button bar (25 pixels from bottom)
        let buttonY: CGFloat = 4
        let buttonHeight: CGFloat = 18
        
        // Add buttons
        regions.append(ClickableRegion(
            rect: NSRect(x: 14, y: buttonY, width: 22, height: buttonHeight),
            action: .playlistAddFile,
            cursor: .pointer
        ))
        
        // Remove buttons
        regions.append(ClickableRegion(
            rect: NSRect(x: 54, y: buttonY, width: 22, height: buttonHeight),
            action: .playlistRemove,
            cursor: .pointer
        ))
        
        // Select buttons
        regions.append(ClickableRegion(
            rect: NSRect(x: 104, y: buttonY, width: 22, height: buttonHeight),
            action: .playlistSelectAll,
            cursor: .pointer
        ))
        
        return regions
    }
    
    // MARK: - Hit Testing
    
    /// Perform hit test on main window
    /// - Parameters:
    ///   - point: Point in window coordinates (macOS bottom-up)
    ///   - windowHeight: Height of the window for coordinate conversion
    /// - Returns: The action if a region was hit, nil otherwise
    func hitTest(point: NSPoint, in windowType: WindowType, windowSize: NSSize) -> PlayerAction? {
        let regions: [ClickableRegion]
        
        switch windowType {
        case .main:
            regions = mainWindowRegions
        case .playlist:
            regions = playlistRegions(for: NSRect(origin: .zero, size: windowSize))
        case .equalizer, .mediaLibrary:
            return nil
        }
        
        // Convert macOS coordinates (origin bottom-left) to skin coordinates (origin top-left)
        let skinPoint = NSPoint(x: point.x, y: windowSize.height - point.y)
        
        for region in regions {
            if region.rect.contains(skinPoint) {
                // For sliders, calculate the actual value based on position
                return adjustedAction(for: region, at: skinPoint)
            }
        }
        
        return nil
    }
    
    /// Get the appropriate cursor for a point
    func cursor(for point: NSPoint, in windowType: WindowType, windowSize: NSSize) -> NSCursor {
        let regions: [ClickableRegion]
        
        switch windowType {
        case .main:
            regions = mainWindowRegions
        case .playlist:
            regions = playlistRegions(for: NSRect(origin: .zero, size: windowSize))
        case .equalizer, .mediaLibrary:
            return .arrow
        }
        
        let skinPoint = NSPoint(x: point.x, y: windowSize.height - point.y)
        
        for region in regions {
            if region.rect.contains(skinPoint) {
                switch region.cursorType {
                case .normal:
                    return .arrow
                case .pointer:
                    return .pointingHand
                case .hResize:
                    return .resizeLeftRight
                case .move:
                    return .openHand
                case .diagonalResize:
                    return FreeScaleDrag.cursor
                }
            }
        }
        
        if isInTitleBar(point, windowType: windowType, windowSize: windowSize) {
            return .openHand
        }
        
        return .arrow
    }
    
    /// Adjust action based on slider position
    private func adjustedAction(for region: ClickableRegion, at point: NSPoint) -> PlayerAction {
        switch region.action {
        case .seekPosition:
            let value = (point.x - region.rect.minX) / region.rect.width
            return .seekPosition(min(1.0, max(0.0, value)))
            
        case .setVolume:
            let value = (point.x - region.rect.minX) / region.rect.width
            return .setVolume(min(1.0, max(0.0, value)))
            
        case .setBalance:
            let normalized = (point.x - region.rect.minX) / region.rect.width
            let value = (normalized * 2.0) - 1.0  // Convert to -1...1
            return .setBalance(min(1.0, max(-1.0, value)))
            
        default:
            return region.action
        }
    }
    
    // MARK: - Region Lookup by Action
    
    /// Get the hit rect for a specific action in the main window
    func hitRect(for action: PlayerAction) -> NSRect? {
        for region in mainWindowRegions {
            if actionsMatch(region.action, action) {
                return region.rect
            }
        }
        return nil
    }
    
    /// Check if two actions are the same type (ignoring associated values)
    private func actionsMatch(_ a: PlayerAction, _ b: PlayerAction) -> Bool {
        switch (a, b) {
        case (.previous, .previous),
             (.play, .play),
             (.pause, .pause),
             (.stop, .stop),
             (.next, .next),
             (.eject, .eject),
             (.close, .close),
             (.minimize, .minimize),
             (.shade, .shade),
             (.shuffle, .shuffle),
             (.repeat, .repeat),
             (.toggleEQ, .toggleEQ),
             (.togglePlaylist, .togglePlaylist),
             (.resizeGrip, .resizeGrip):
            return true
        case (.seekPosition, .seekPosition),
             (.setVolume, .setVolume),
             (.setBalance, .setBalance):
            return true
        default:
            return false
        }
    }
    
    // MARK: - Title Bar Detection
    
    /// Check if a point is in the draggable title bar area
    func isInTitleBar(_ point: NSPoint, windowType: WindowType, windowSize: NSSize) -> Bool {
        // Convert to skin coordinates
        let skinY = windowSize.height - point.y
        
        guard skinY < SkinElements.titleBarHeight else { return false }

        let regions: [ClickableRegion]
        switch windowType {
        case .main:
            regions = mainWindowRegions
        case .playlist:
            regions = playlistRegions(for: NSRect(origin: .zero, size: windowSize))
        case .equalizer, .mediaLibrary:
            return false
        }

        let skinPoint = NSPoint(x: point.x, y: skinY)
        return !regions.contains { region in
            region.cursorType == .pointer && region.rect.contains(skinPoint)
        }
    }
}

// MARK: - Custom Window Region Support

extension RegionManager {
    
    /// Apply custom region from skin's region.txt
    func applyCustomRegion(_ points: [NSPoint]?, to window: NSWindow) {
        guard let points = points, !points.isEmpty else { return }
        
        // Create a path from the points
        let path = NSBezierPath()
        path.move(to: points[0])
        for point in points.dropFirst() {
            path.line(to: point)
        }
        path.close()
        
        // Note: NSWindow doesn't directly support non-rectangular shapes
        // This would need to be implemented using a transparent window with
        // custom hit testing, or by setting the window's shape mask
    }
}
