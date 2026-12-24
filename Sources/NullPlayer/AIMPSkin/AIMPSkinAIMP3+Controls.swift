import CoreGraphics
import Foundation

extension AIMPSkinAIMP3.Shape {
    /// The controls in `item`, back to front, less those parked.
    func controls(in item: String, size: CGSize) -> [AIMPSkinAIMP3.Spec] {
        (objects[item.lowercased()] ?? []).flatMap { object -> [AIMPSkinAIMP3.Spec] in
            // Parked objects sit left of or above the item; those past its right or bottom edge
            // show when the window grows (Vega's EQ, right of the info panel), as does one anchored
            // to both sides that has no room yet at the item's own size.
            guard !AIMPPlacement.isParked(anchors: object.anchors, margins: object.margins, size: object.size,
                                          in: size) else { return [] }
            return control(object)
        }
    }

    /// The control, or controls, an object is.
    func control(_ object: AIMPSkinAIMP3.Object) -> [AIMPSkinAIMP3.Spec] {
        typealias Spec = AIMPSkinAIMP3.Spec
        let name = object.name
        var spec = Spec(name: name, placement: Self.place(anchors: object.anchors, margins: object.margins, size: object.size))
        if picture(name) != nil { spec.picture = name }
        let thumb = picture(name + "_thumb") != nil
        func align() { spec.alignment = [1: "taRightJustify", 2: "taCenter"][object.textAlign ?? 0] }
        // Its picture with nothing playing, the display over it.
        func backed(_ front: Spec) -> [Spec] {
            var back = spec
            back.type = .textDisplay
            back.links = []
            back.name = name + "Back"
            return [back, front]
        }
        switch object.kind {
        case .text(let template):
            spec.type = .textDisplay
            if template.contains("%") {
                spec.template = template
                spec.bind("prvPlayingFileInfo", "FileInfo", "DisplayValue")
            } else {
                spec.caption = template
            }
            spec.font = object.font
            align()
        case .time(let time, let digits, let indent):
            spec.type = .timeDisplay
            (spec.digits, spec.indent) = (digits, indent)
            switch time {
            case .duration: spec.bind("prvPlayerState", "TrackDuration", "DisplayValue")
            case .remaining: spec.bind("prvPlayerState", "TrackPositionRemaining", "DisplayValue")
            case .position: spec.bind("prvPlayerState", "TrackPosition", "DisplayValue")
            case .sleepTimer: spec.bind("prvSleepTime", "Time", "DisplayValue")
            }
        case .bitrate:
            spec.type = .digitsDisplay
            spec.bind("prvPlayingFileInfo", "Bitrate", "DisplayValue")
        case .sampleRate:
            spec.type = .digitsDisplay
            spec.bind("prvPlayingFileInfo", "SampleRate", "DisplayValue")
        case .status(let showsState):
            // A picture per state: stopped, playing, paused.
            spec.type = .digitsDisplay
            spec.digits = "1"
            if showsState { spec.bind("prvPlayerState", "State", "DisplayValue") }
        case .seekBar:
            spec.type = .seekBar
            if thumb { spec.thumb = name + "_thumb" }
        case .animator(let interval):
            // AIMP 3 runs them all the time (Vega's logo turns while stopped; a lamp over it hides
            // it while playing).
            spec.type = .animator
            spec.interval = interval
            spec.bind(AIMPFormRole.mainForm, "Visible", "Accessibility")
        case .spectrum(let peaks, let indent, let colour, let hangs, let masked, let peakColour):
            var bars = Spec(name: name, placement: spec.placement)
            bars.type = .spectrum
            (bars.columns, bars.columnsIndent, bars.hangs) = (peaks, indent, hangs)
            // AIMP 3.0's `[Spectrum]` peak lines (`PeakColor`, `DisablePeaks`), drawn over each bar.
            bars.peakColor = peakColour.map(AIMPSkinColor.argb(delphi:))
            // With `SkinHitTestMask` 1 the picture is the bars, lit up to each one's level and see-through
            // elsewhere (GREEX's fifty spectra a pixel apart, black bars smeared into one shape over
            // its blue display): no backdrop, no `Color`. One that draws nothing gives way to
            // `<name>Peaks` as it is drawn (`Spectrum.lit`: aero_style's all-key-colour `Spectrum`).
            if masked, picture(name) != nil {
                bars.peakColumns = name
                if picture(name + "Peaks") != nil { bars.blankFallback = name + "Peaks" }
                return [bars]
            }
            // Its picture is the empty display; the bars are `Peaks` columns of `<name>Peaks`, the
            // display lit, where the skin has one (AIMP 5.40 on ABP Black: its dark gradient, not
            // `Color`'s grey), else `Color` (a Delphi colour). `Color` also fills when that picture
            // has no frame to light with (a `SkinFrames` past its width).
            let peaks = picture(name + "Peaks")
            if peaks != nil { bars.peakColumns = name + "Peaks" }
            if peaks?.frame(0) == nil { bars.color = colour.map(AIMPSkinColor.argb(delphi:)) }
            return backed(bars)
        case .coverArt:
            // Its own picture, not a backing: frame 0 with no artwork, and AIMP 3's cover frame over
            // either (`Cover.aimp3Defaults`): Comfortable New AIO's triangle in its vignette box.
            var cover = Spec(name: name, placement: spec.placement)
            cover.type = .coverArt
            cover.picture = spec.picture
            return [cover]
        case .levelGauge(let channel, let reaction):
            Self.levelMeter(&spec, channel: channel, reaction: reaction)
        case .rating(let indent):
            // Bound as AIMP's conversion binds it: the playing file's mark, shown while the file can carry one.
            spec.type = .rating
            spec.indent = indent
            spec.bind("prvPlayingFileInfo", "Mark", "DisplayValue")
            spec.bind("prvPlayingFileInfo", "MarkAvailable", "Visibility")
        case .equalizerDisplay(let curve, let preamp):
            // Its picture is the grid; the curve is `EQVISE`, the preamp line `EQVISL`.
            spec.type = .equalizer
            spec.curve = curve.map(AIMPSkinColor.argb(delphi:))
            spec.preamp = preamp.map(AIMPSkinColor.argb(delphi:))
        case .object("multidisplay"):
            // The visualization screen: its picture (QMP 5's logo) shows when none runs, the
            // visualization over it otherwise; VisPrev and VisNext step it.
            var screen = Spec(name: name, placement: spec.placement)
            screen.type = .visualDisplay
            // Its right click opens the visualization menu, as an AIMP 4 skin's `VisualDisplay`
            // names `pmDisplay` (AIMP 5.40 on 4CarPC, ad-repo/nullplayer#1041).
            screen.popupMenu = Self.visualizationMenu
            return backed(screen)
        case .object(let key):
            guard aimpObject(key, thumb: thumb, orientation: object.orientation, into: &spec) else { return [] }
            if ["infobar", "countlabel", "lengthlabel", "quicksearch", "dspbox"].contains(key) || Self.miniPlayer[key] == .runningLine {
                spec.font = object.font
            }
            // A quick search box with no picture of its own AIMP fills with its `Color` (Windows 7:
            // flat (235, 243, 250) over the "Поиск…" in the window's picture; Metro Evolution, Skumfuk
            // v1.3). One with a picture AIMP shows as it is (Aero Style, WMP Series, hm pure blue), and
            // `Color=-1` is no colour at all (Eres Blue v2: AIMP leaves its box unfilled).
            if key == "quicksearch", spec.picture == nil, let color = object.color, color != -1 {
                spec.color = AIMPSkinColor.argb(delphi: color)
            }
            if ["countlabel", "lengthlabel", "dspbox"].contains(key) { align() }
        }
        return [spec]
    }

    /// AIMP's own object `key` as `spec`'s class and bindings; false for an object NullPlayer has no
    /// counterpart for and that draws nothing.
    private func aimpObject(_ key: String, thumb: Bool, orientation: Int?, into spec: inout AIMPSkinAIMP3.Spec) -> Bool {
        if let window = equalizerWindow, key == "eqbtn" || key == "hidebtn" {
            // AIMP 2's equalizer is a window beside the player: its key and the window's own hide key
            // show and hide it. So is an AIMP 3.0 skin's `EqFrame` that no dock site names (AIMP's
            // conversion binds both keys to `EqualizerFrame.Visible`).
            spec.bind(window, "Visible", "Action")
        } else if let site = playlistSite, key == "plsbtn" {
            // An AIMP 3.0 deck's playlist key shows and hides its docked playlist, the deck growing
            // and shrinking with it (Crysis 2 Nanosuite: 415x558, 415x288 hidden, in AIMP 5.40), never
            // a second playlist beside it. Its `Visibility`: the site is an item of the deck, not a
            // window (a key bound to a form named for the playlist opens NullPlayer's).
            spec.bind(site, "Visibility", "Action")
        } else if let action = Self.actions[key] {
            spec.bind(action, "Action", "Action")
        } else if key == "playpausebtn" {
            // Play's four frames, then pause's, shown while playing.
            spec.framesPerState = 4
            spec.bind("acPlayerPlayPause", "Action", "Action")
            spec.bind("prvPlayerState", "State", "State")
        } else if let action = Self.switches[key] {
            spec.type = .toggle
            spec.framesPerState = 3
            spec.bind(action, "Action", "Action")
        } else if let part = Self.miniPlayer[key] {
            switch part {
            case .toggle(let pin):
                // The Mini Player's own switch, lit by what it turns.
                spec.type = .toggle
                spec.framesPerState = 3
                spec.bind(AIMPFormRole.miniPlayerForm, pin, "Action")
                spec.bind(AIMPFormRole.miniPlayerForm, pin, "State")
            case .restore:
                // The Mini Player's key back to the deck.
                spec.bind(AIMPFormRole.miniPlayerForm, "RestoreFromTray", "Action")
            case .level(let channel):
                Self.levelMeter(&spec, channel: channel, reaction: nil)
            case .runningLine:
                // The playing file's line, as the player's `Infobar` shows, with no action of its own.
                spec.type = .runningLine
            }
        } else if let menu = Self.menus[key] {
            spec.popupMenu = menu
        } else if let provider = Self.sliders[key] ?? (key == "preamp" || key.hasPrefix("aimpslider") ? "prvEqualizer" : nil) {
            // `Orientation` 0 upright, 1 across, 2 a knob turned through its frames.
            spec.type = orientation == 2 ? .sliderMasked : orientation == 1 ? .slider : .sliderVertical
            if thumb, spec.type != .sliderMasked { spec.thumb = spec.name + "_thumb" }
            spec.bind(provider, key == "preamp" ? "Preamp" : key.hasPrefix("aimpslider") ? "Band" + key.dropFirst(10) : "Action", "Action")
        } else if let provider = Self.effects[key] {
            // AIMP's sound effects (Experience's FLANGER, REVERB, CHORUS, ECHO): NullPlayer has none,
            // so they rest at off (`AIMPSkinHostState`).
            spec.type = orientation == 0 ? .sliderVertical : .slider
            if thumb { spec.thumb = spec.name + "_thumb" }
            spec.bind(provider, "Action", "Action")
        } else if key == "quicksearch" {
            // The playlist's quick search box. AIMP 5.40 shows "Quick search" in it until it is
            // typed into (Vega AIO; its `QuickSearchBtn` arrow starts typing, `acSearchQuick`).
            spec.isSearch = true
            spec.caption = "Quick search"
        } else if key == "dspbox" {
            // The equalizer's preset box: the preset's name in its `Font` (AIMP 5.40 writes "General"
            // in Crysis 2 Nanosuite's, its flat default), the presets on a click.
            spec.bind("prvEqualizer", "Preset", "DisplayValue")
            spec.bind("prvEqualizer", "Preset", "Action")
        } else if key == "infobar" {
            // A click on the running line opens File Info, as AIMP does.
            spec.type = .runningLine
            spec.bind("acPlayableFileShowFileInfoAtCursor", "Action", "Action")
        } else if key == "countlabel" || key == "lengthlabel" {
            spec.type = .textDisplay
            spec.bind("Playlist", key == "countlabel" ? "Count" : "Duration", "DisplayValue")
            if key == "lengthlabel" { spec.template = "%time(HMS;:;)" }
        } else if spec.picture == nil {
            return false
        }
        return true
    }

    private static let actions = [
        "playbtn": "acPlayerPlay", "pausebtn": "acPlayerPause", "stopbtn": "acPlayerStop",
        "prevbtn": "acPlayerPrevTrack", "nextbtn": "acPlayerNextTrack", "openbtn": "acPlayerOpenFiles",
        "closebtn": "acMainExit", "totraybtn": "acMainMinimize", "fileinfo": "acPlayableFileShowFileInfoAtCursor",
        "tageditbtn": "acSendToTagEditor", "tagedit": "acSendToTagEditor", "eqbtn": "acEqualizerShow",
        "plsbtn": "acPlaylistShow", "lib": "acMainShowMusicLibrary", "visualbtn": "acVisualizationShow",
        "dspbtn": "acMainDSPManager", "capradio": "acPlayerRadioCapture",
        "visprev": "acVisualPrev", "visnext": "acVisualNext", "quicksearchbtn": "acSearchQuick",
        "qficopyfile": "acPlayableFileCopyFileToClipboard", "qficopyfileinfo": "acPlayableFileCopyInfoToClipboard",
        // As AIMP 5.40's conversion binds them (hm Touch's Opt., copy, help and sleep keys, Ecoute 2's
        // search); help and sleep NullPlayer has not, so they come out dimmed (`AIMPSkinLayout.unavailable`).
        "aimpoptions": "acOptions", "filecopy": "acPlayableFileCopyFileToClipboard", "findbtn": "acSearchAdvanced",
        "helpbtn": "acHelp", "sleepbtn": "acOptionShutdown",
        // The Mini Player's (AIMP 2's tray control), as AIMP 5.40's conversion of Azenis 2 binds them.
        "trayplay": "acPlayerPlay", "traypause": "acPlayerPause", "traystop": "acPlayerStop",
        "trayprev": "acPlayerPrevTrack", "traynext": "acPlayerNextTrack", "trayopen": "acMainOpenFiles", "trayopt": "acOptions",
    ]
    private static let switches = ["shuffle": "acPlayerShuffle", "repeat_": "acPlayerRepeat", "stayontop": "acMainStayOnTop",
                                   "mutebtn": "acPlayerVolumeMute", "eqswitch": "acEqualizerSwitch",
                                   "trayrep": "acPlayerRepeat", "trayrnd": "acPlayerShuffle"]
    /// The Mini Player's own objects (AIMP 2's tray control), by key: its switches of itself (on top,
    /// its strip pinned open), its key back to the deck, its level meters and its running line.
    private enum MiniPlayerPart: Equatable {
        case toggle(pin: String), restore, level(AIMPSkinAIMP3.Kind.Channel), runningLine
    }
    private static let miniPlayer: [String: MiniPlayerPart] = [
        "traysot": .toggle(pin: "StayOnTop"), "traydhfi": .toggle(pin: "PinChildren"), "trayroll": .restore,
        "traylc": .level(.left), "trayrc": .level(.right), "trayrs": .runningLine,
    ]
    /// The visualization menu, a visualization's right click opens it.
    private static let visualizationMenu = "pmDisplay"
    /// A level meter on `channel`'s `prvVisual` pin, eased at `reaction` if it has one; the
    /// visualization menu on a right click. Shared by AIMP 3's `ClassLevelGauge` and the Mini Player's meters.
    private static func levelMeter(_ spec: inout AIMPSkinAIMP3.Spec, channel: AIMPSkinAIMP3.Kind.Channel,
                                   reaction: (up: Double, down: Double)?) {
        spec.type = .gauge
        spec.reaction = reaction
        spec.popupMenu = visualizationMenu
        spec.bind("prvVisual", channel.pin, "DisplayValue")
    }
    private static let sliders = ["volumebar": "prvVolume", "balanceslider": "prvBalance", "speedslider": "prvSpeed",
                                  "temposlider": "prvTempo", "pitchslider": "prvPitch", "trayvol": "prvVolume"]
    /// AIMP's sound-effect sliders: NullPlayer's effects (`AIMPSkinProvider.soundEffect`).
    private static let effects = Dictionary(uniqueKeysWithValues: SoundEffect.allCases.map { ($0.rawValue, $0.wireName) })
    private static let menus = ["menubtn": "pmMainMenu", "addbtn": "pmAdd", "delbtn": "pmDelete", "sortbtn": "pmSort",
                                "miscbtn": "pmMisc", "plsmanbtn": "pmManagePlaylist",
                                // As AIMP 5.40 opens them under Vega AIO's two keys: the playback
                                // options (jump to the next playlist, repeat it, stand by) and the
                                // list of playlists, and hm Touch's Utils: NullPlayer's player menu,
                                // its playlist menu and the utilities (`AIMPSkinPopup`).
                                "plsopt": "pmQuickOptions", "btnplaylistslistmenu": "pmPlaylistList", "utils": "pmUtilities"]

    // MARK: - Playlist

    /// The playlist in `[Playlist]`'s fonts and colours, its scroll bar down the right.
    func playlistControls() -> [AIMPSkinAIMP3.Spec] {
        var resources: [String: String] = [:]
        // AIMP 3 draws a track on two lines, the title in the `…Hdr` font and the details under it in
        // the plain one; NullPlayer's one line is the title. A title colour of 0 is AIMP's automatic
        // one, light over a dark row and dark over a light one (GREEX's white titles on blue,
        // Aero Style's black on white glass): the row's own fill where it has one.
        let dark = listIsDark()
        // Keyed by the list's own flat names (`Playlist.flatFontKey`), so they reach it as written.
        typealias Row = AIMPSkinControl.Playlist.Row
        let rows: [(row: Row, title: String, details: String, fill: String?)] = [
            (.normal, "NrmHdr", "Nrm", nil), (.playing, "ActHdr", "Act", "ABK"), (.selected, "SelHdr", "Sel", "SBK"),
            // A playing and selected row is filled by `SABK` alone (`playlist(_:)`): with none, the list shows through.
            (.playingSelected, "SelActHdr", "SelAct", "SABK"),
        ]
        for (row, title, details, fill) in rows {
            let resource = AIMPSkinControl.Playlist.flatFontKey("ItemLine1", row)
            if let font = playlist[title] {
                resources[resource] = Self.automaticColour(font, dark: rowIsDark(fill, list: dark))
            } else if let font = playlist[details] {
                resources[resource] = font
            }
            // The details under it, in the plain fonts.
            if let font = playlist[details] { resources[AIMPSkinControl.Playlist.flatFontKey("ItemLine2", row)] = font }
        }
        // A group's header in `Header`.
        if let font = playlist["Header"] { resources["HeaderFont"] = font }
        for (resource, name) in [("HeaderExpandButtons", "PlaylistExpandButtons"), ("ItemSwitches", "PlaylistSwitches"),
                                 ("ItemMarks", "PlaylistRating")] where picture(name) != nil {
            resources[resource] = name
        }
        for (resource, key) in [("BackgroundColor", "BK"), ("ItemHighlightColorPlaying", "ABK"),
                                ("ItemHighlightColorSelected", "SBK"), ("ItemHighlightColorSelectedPlaying", "SABK"),
                                ("OverlayColor", "Overlay"), ("OverlayAlpha", "OverlayAlpha"), ("FocusRectColor", "FocusColor")] {
            if let value = playlist[key] { resources[resource] = value }
        }
        let bar = Int(picture("PlaylistScroll")?.frameSize.width ?? 0)
        // `PlaylistWallpaper` is the list's background where the skin has one (GREEX's blue, Aero
        // Style's white glass; 14 of the catalogue's AIMP 3 skins), over `BK`.
        if picture("PlaylistWallpaper") != nil { resources["Skin"] = "PlaylistWallpaper" }
        // The side borders frame the list and its scroll bar, which AIMP 5.40 keeps between them
        // (A simple series' 9 and 10 px, Siveria's, Granatum's: row 152).
        let borders = playlistBorders()
        let left = Int(borders["PlsLBrdr"]?.frameSize.width ?? 0), right = Int(borders["PlsRBrdr"]?.frameSize.width ?? 0)
        var specs: [AIMPSkinAIMP3.Spec] = []
        if left > 0 { specs.append(Self.playlistBorderSpec(name: "PlsLBrdr", width: left, anchors: [1, 1, 0, 1])) }
        if right > 0 { specs.append(Self.playlistBorderSpec(name: "PlsRBrdr", width: right, anchors: [0, 1, 1, 1])) }
        var list = AIMPSkinAIMP3.Spec(name: "Playlist", placement: Self.place(anchors: [1, 1, 1, 1], margins: [left, 0, right + bar, 0], size: .zero))
        list.type = .panel
        list.isPlaylist = true
        list.confined = true
        list.playlist = resources
        guard bar > 0 else { return specs + [list] }
        var scroll = AIMPSkinAIMP3.Spec(name: "PlaylistScroll",
                                        placement: Self.place(anchors: [0, 1, 1, 1], margins: [0, 0, right, 0], size: CGSize(width: bar, height: 0)))
        scroll.type = .scrollBar
        scroll.confined = true
        scroll.picture = "PlaylistScroll"
        scroll.links = [.init(source: "Playlist", pin: "Position", target: "Action")]
        if picture("PlaylistScroll_thumb") != nil { scroll.thumb = "PlaylistScroll_thumb" }
        if AIMPControlClass.ScrollArrowNames.aimp3.pictures.allSatisfy({ picture($0) != nil }) { scroll.arrows = .aimp3 }
        return specs + [list, scroll]
    }

    /// The list's side borders the skin has, by name: `PlsLBrdr` down the left, `PlsRBrdr` down the right.
    func playlistBorders() -> [String: AIMPSkinImage] {
        Dictionary(uniqueKeysWithValues: ["PlsLBrdr", "PlsRBrdr"].compactMap { name in picture(name).map { (name, $0) } })
    }

    /// The least height the list's site keeps for its borders: the taller of the two, nil with neither.
    func playlistBorderHeight() -> CGFloat? {
        playlistBorders().values.map(\.frameSize.height).max()
    }

    /// A list border: a confined panel picture `width` wide, hugging the sides its `anchors` name.
    private static func playlistBorderSpec(name: String, width: Int, anchors: [Int]) -> AIMPSkinAIMP3.Spec {
        var border = AIMPSkinAIMP3.Spec(name: name, placement: place(anchors: anchors, margins: [0, 0, 0, 0],
                                                                      size: CGSize(width: width, height: 0)))
        border.type = .panel
        border.picture = name
        border.confined = true
        return border
    }

    /// Whether a row with the fill `key` names (`ABK`, `SBK`, `SABK`) is dark: its own fill where the
    /// skin gives one, else the list's (Hysteria's playing row, light grey on its dark list, takes
    /// black titles).
    private func rowIsDark(_ key: String?, list: Bool) -> Bool {
        guard let key, let dark = Self.isDark(playlist[key]) else { return list }
        return dark
    }

    /// Whether the list's background, its `PlaylistWallpaper` (under its `Overlay` at
    /// `OverlayAlpha`, as it is painted) or else its `BK` colour, is dark.
    private func listIsDark() -> Bool {
        if let picture = picture("PlaylistWallpaper")?.frame(0) {
            // The context draws into the buffer only while it is borrowed.
            var pixel = [UInt8](repeating: 0, count: 4)
            let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .medium
                context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return true
            }
            if drawn {
                var rgb = pixel.prefix(3).map(Double.init)
                if let alpha = playlist["OverlayAlpha"].flatMap({ Int($0) }), alpha > 0, let overlay = playlist["Overlay"].flatMap({ Int64($0) }) {
                    let argb = AIMPSkinColor.argb(delphi: overlay), a = Double(min(alpha, 255)) / 255
                    let tint = [(argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF].map(Double.init)
                    rgb = zip(rgb, tint).map { $0 * (1 - a) + $1 * a }
                }
                return Self.luminance(red: rgb[0], green: rgb[1], blue: rgb[2]) < 0.5
            }
        }
        return Self.isDark(playlist["BK"]) ?? true
    }

    /// Whether a `[Playlist]` colour, a Delphi number, is dark, decoded as the list is painted
    /// (`playlist(_:)`: a system colour such as the window's, `$FF000005`, is white); nil for no number.
    private static func isDark(_ value: String?) -> Bool? {
        guard let number = value.flatMap({ Int64($0) }) else { return nil }
        let argb = AIMPSkinColor.argb(delphi: number)
        return luminance(red: Double((argb >> 16) & 0xFF), green: Double((argb >> 8) & 0xFF), blue: Double(argb & 0xFF)) < 0.5
    }

    /// A colour's luminance in 0...1, Rec. 601 weights.
    private static func luminance(red: Double, green: Double, blue: Double) -> Double {
        (0.299 * red + 0.587 * green + 0.114 * blue) / 255
    }

    /// An AIMP font (`name,colour,height,style`) with a colour of 0, AIMP's automatic one, made
    /// white over a dark list; black stays as it is over a light one.
    static func automaticColour(_ font: String, dark: Bool) -> String {
        var parts = font.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 1, Int(parts[1].trimmingCharacters(in: .whitespaces)) == 0, dark else { return font }
        parts[1] = "16777215"
        return parts.joined(separator: ",")
    }
}
