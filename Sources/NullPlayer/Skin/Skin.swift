import AppKit

/// Represents a loaded classic skin skin with all its assets
struct Skin {
    // MARK: - Main Window Assets
    
    /// Main window background (main.bmp)
    let main: NSImage?
    
    /// Control buttons sprite sheet (cbuttons.bmp)
    let cbuttons: NSImage?
    
    /// Mono/stereo indicator (monoster.bmp)
    let monoster: NSImage?
    
    /// Time display numbers (numbers.bmp)
    let numbers: NSImage?
    
    /// Extended numbers (nums_ex.bmp) - optional
    let numsEx: NSImage?
    
    /// Play/pause status indicator (playpaus.bmp)
    let playpaus: NSImage?
    
    /// Position/seek bar (posbar.bmp)
    let posbar: NSImage?
    
    /// Shuffle/repeat buttons (shufrep.bmp)
    let shufrep: NSImage?
    
    /// Scrolling text font (text.bmp)
    let text: NSImage?
    
    /// Title bar elements (titlebar.bmp)
    let titlebar: NSImage?
    
    /// Volume slider (volume.bmp)
    let volume: NSImage?
    
    /// Balance slider (balance.bmp)
    let balance: NSImage?
    
    // MARK: - Equalizer Assets
    
    /// Equalizer background (eqmain.bmp)
    let eqmain: NSImage?
    
    /// EQ extras (eq_ex.bmp) - optional
    let eqEx: NSImage?
    
    // MARK: - Playlist Assets
    
    /// Playlist editor background (pledit.bmp)
    let pledit: NSImage?
    
    // MARK: - Generic/AVS/ProjectM Window Assets
    
    /// Generic window sprites including font (gen.bmp)
    let gen: NSImage?

    /// The letters of `gen`, or nil without all of them
    let genFont: SkinElements.GenFont?
    
    // MARK: - NullPlayer Custom Assets (loaded from .wsz if present)
    
    /// Library window image (library-window.png inside .wsz)
    let libraryWindow: NSImage?
    
    /// NullPlayer logo icon (null_outline.png inside .wsz)
    let nullPlayerLogo: NSImage?
    
    /// Playlist colors
    let playlistColors: PlaylistColors
    
    // MARK: - Other Assets
    
    /// The lines of `viscolor.txt`, in the file's order: see `SkinElements.Visualization.colorCount`
    let visColors: [NSColor]

    /// All 16 colours the file has for the bars, from the bottom row up, empty without them: for the Spectrum Analyzer,
    /// Cava and meters. The main window's own rows differ a little: see `SkinRenderer.drawSpectrumAnalyzer`.
    var spectrumBarColors: [NSColor] {
        visColors.count >= SkinElements.Visualization.colorCount ? visColors[2...17].reversed() : []
    }

    /// The colour of the peak caps, the last of `viscolor.txt`'s lines
    var spectrumPeakColor: NSColor? {
        visColors.count >= SkinElements.Visualization.colorCount ? visColors[SkinElements.Visualization.colorCount - 1] : nil
    }
    
    /// Window regions for non-rectangular shapes
    let regions: WindowRegions?
    
    /// Custom cursors
    let cursors: [String: NSCursor]

    /// The built-in skin's equalizer, for a skin with no `eqmain` of its own. Apart from `eqmain`, whose
    /// colours the titles of other windows are drawn in.
    var borrowedEqmain: NSImage?

    // MARK: - Sheets To Draw From

    /// Many skins of the Winamp 1 and 2.0 days have no balance.bmp. It is laid out like volume.bmp, which
    /// stands in for it, as in Webamp.
    var balanceSheet: NSImage? { balance ?? volume }

    /// What the equalizer window is drawn from; nil draws it plain.
    var equalizerSheet: NSImage? { eqmain ?? borrowedEqmain }

    // MARK: - Window Dimensions
    
    /// Scale factor for the UI (1.25 = 25% larger than original)
    static let scaleFactor: CGFloat = 1.25
    
    /// Base classic skin dimensions (275x116 in classic classic skin) - used for sprite coordinate calculations
    static let baseMainSize = NSSize(width: 275, height: 116)
    
    /// Main window size scaled - actual window dimensions
    static let mainWindowSize = NSSize(width: baseMainSize.width * scaleFactor, height: baseMainSize.height * scaleFactor)
    
    /// Base EQ dimensions (same as main in classic classic skin)
    static let baseEQSize = NSSize(width: 275, height: 116)
    
    /// Equalizer window size scaled
    static let eqWindowSize = NSSize(width: baseEQSize.width * scaleFactor, height: baseEQSize.height * scaleFactor)
    
    /// Playlist minimum size scaled
    static let playlistMinSize = NSSize(width: baseMainSize.width * scaleFactor, height: baseMainSize.height * scaleFactor)

    // MARK: - Custom Window Image Helpers
    
    /// Get the library window image from this skin instance (loaded from .wsz)
    /// Returns nil if not present in the skin package
    var libraryWindowImage: NSImage? { libraryWindow }
    
    /// Get the NullPlayer logo icon from this skin instance (loaded from .wsz)
    /// Returns nil if not present in the skin package
    var nullPlayerLogoImage: NSImage? { nullPlayerLogo }

    /// The sprite sheets above that the skin has or is lent: what `SkinRenderer` cuts sprites from.
    var spriteSheets: [NSImage] {
        [main, cbuttons, monoster, numbers, numsEx, playpaus, posbar, shufrep, text, titlebar,
         volume, balance, eqmain, borrowedEqmain, eqEx, pledit, gen].compactMap { $0 }
    }
}

// MARK: - Playlist Colors

struct PlaylistColors {
    let normalText: NSColor
    let currentText: NSColor
    let normalBackground: NSColor
    let selectedBackground: NSColor
    let font: NSFont
    /// Text on a selected row. Defaults to `currentText`, which is exactly what the draw sites read
    /// before this field existed, so a classic `.wsz` skin is a zero-pixel change and `SkinLoader`
    /// needs no edit. Only `WinampModernSurfaceStyle` passes something else — a colour it has checked
    /// against `selectedBackground` (backlog B48).
    let selectedText: NSColor

    static let `default` = PlaylistColors(
        normalText: NSColor(hex: "#00FF00") ?? .green,
        currentText: .white,
        normalBackground: .black,
        selectedBackground: NSColor(hex: "#0000FF") ?? .blue,
        font: .systemFont(ofSize: 8)
    )
    
    init(normalText: NSColor, currentText: NSColor, normalBackground: NSColor, selectedBackground: NSColor,
         font: NSFont, selectedText: NSColor? = nil) {
        self.normalText = normalText
        self.currentText = currentText
        self.normalBackground = normalBackground
        self.selectedBackground = selectedBackground
        self.font = font
        self.selectedText = selectedText ?? currentText
    }
}

extension SkinnedSurfaceRoles {
    /// A Classic skin's surface colours, for a NullPlayer-drawn surface that follows the skin.
    init(classic colors: PlaylistColors) {
        self.init(background: colors.normalBackground, text: colors.normalText, currentText: colors.currentText,
                  selectionBackground: colors.selectedBackground, selectionText: colors.selectedText,
                  treeText: colors.normalText, treeSelection: colors.selectedBackground)
    }
}

// MARK: - Window Regions

struct WindowRegions {
    let mainNormal: [NSPoint]?
    let eqNormal: [NSPoint]?
    let playlistNormal: [NSPoint]?
}

// MARK: - NSColor Extension

extension NSColor {
    convenience init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")
        
        var rgb: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }
        
        let r = CGFloat((rgb & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((rgb & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(rgb & 0x0000FF) / 255.0
        
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
    
}
