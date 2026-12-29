import CoreGraphics
import Foundation

/// AIMP 3.0 skins (`.acs3` kinds 1 and 2: Vega AIO, GREEX, Aero Style), read straight into the
/// model (`reference/format.md` § *AIMP 3.0*):
/// - `MainFrame.xml` (and `PlaylistFrame.xml`, `EqFrame.xml` for the dock sites that name them) is
///   the item tree, attribute style: `Class` `TAIMPLayoutContainerItem` (a picture named after the
///   item), `TAIMPLayoutTextureItem`, `TAIMPLayoutItem`, `TAIMPLayoutDockSiteItem`; `Align` (none is
///   top), `AlignLevel` (lower docks first), `AlignMargins`, `MinSize`, `MaxSize`.
/// - `main.ini` places the controls: `[Parents]` names each one's item, its own section its
///   `PlaceAnchors`, `PlaceMargins`, `PlaceWidth`/`PlaceHeight` and `ZOrder`. What a control is
///   comes from its name (AIMP's own objects: `PlayPauseBtn`, `VolumeBar`), `[Clones]` (a copy of
///   one) or `[CustomObjects]` (`ClassTextLabel`, `ClassNumLabel;4`). Its picture is `<name>.myimg`,
///   or `<name>.bmp` cut as its section says (`bitmapLayouts`).
/// Objects AIMP 3 parks left of or above their item (every unused one) are left out. Its colours are
/// Delphi's (`$00BBGGRR`). It has no scripts, providers or resources.
enum AIMPSkinAIMP3 {
    /// The floating equalizer's window name: AIMP's conversion calls the form `EqualizerFrame`.
    static let equalizerWindow = "EqualizerFrame"
    /// The strip over the Mini Player: AIMP's conversion calls the form `TrayControlFlow`.
    static let miniPlayerStrip = "TrayControlFlow"

    /// The main form, its index, read from the skin's layout documents and `main.ini`, and the
    /// window beside it: the skin's equalizer, where `EqFrame.xml` is docked nowhere.
    static func read(_ documents: AIMPSkinDocuments, ini: INIFile, images: [String: AIMPSkinImage],
                     strings: [String: String] = [:], dialect: AIMPSkinDialect) throws -> (index: AIMPSkinIndex, companions: [AIMPSkin.Companion]) {
        let layout = try documents.throwing("MainFrame.xml", missing: "An AIMP 3.0 skin with no MainFrame.xml.", documents.node)
        // A dock site's frame that does not read is a finding (`documents`), and the site is left as
        // if it had none. A frame several dock sites name is converted once, then answered from `walked`.
        var walked: [String: [Layout]] = [:]
        var shape = Shape(frame: { name in
            if let items = walked[name.lowercased()] { return items }
            guard let frame = documents.node(name) else { return nil }
            let items = Layout.items(of: frame)
            walked[name.lowercased()] = items
            return items
        }, images: images, objects: objects(ini), playlist: playlistSettings(ini))
        shape.tabRow = TabRow.aimp3(ini["TabCtrl"])
        let main = Layout.items(of: layout)
        func site(_ name: String, in items: [Layout]) -> Bool {
            items.contains { ($0.isDockSite && $0.name?.caseInsensitiveCompare(name) == .orderedSame) || site(name, in: $0.items) }
        }
        if site("PlaylistFrame", in: main) { shape.playlistSite = "PlaylistFrame" }
        // The list is no shorter than its side borders (row 152).
        shape.playlistMinimum = shape.playlistBorderHeight()
        // `EqFrame.xml` that no dock site names is a window of its own beside the deck: AIMP 5.40
        // opens one for each of the 139 AIMP 3.0 catalogue skins so made (Crysis 2 Nanosuite's
        // "GRAPHIC EQUALIZER", 399x262 at 401,11 beside its 415-px deck), its key and its own hide
        // key showing and hiding it. One docked in the deck or the playlist frame stays there.
        let playlistFrame = documents.node("PlaylistFrame.xml").map(Layout.items) ?? []
        let equalizer = site("EqualizerFrame", in: main + playlistFrame) ? nil : documents.node("EqFrame.xml")
        if equalizer != nil { shape.equalizerWindow = equalizerWindow }
        // A layout that lets neither side be sized is a window of its own size: AIMP 5.40 keeps Glass
        // Elegant at 332x475 however its edges are dragged, its `SizingHitTestAreaWidth` notwithstanding.
        let locks = (width: layout["AllowResizeByWidth"] == "0", height: layout["AllowResizeByHeight"] == "0")
        let form = shape.form(main, sizingEdge: locks.width && locks.height ? nil : ini["MainFrame", "SizingHitTestAreaWidth"])
        var companions: [(companion: AIMPSkin.Companion, root: Shaped)] = []
        if let equalizer {
            // Its items lock their sizes (Crysis's `EQ`, `AllowResizeBy*` 0): it keeps the size it opens at.
            let root = shape.form(Layout.items(of: equalizer), sizingEdge: nil).root
            var companion = AIMPSkin.Companion(name: equalizerWindow, title: "Equalizer", initiallyVisible: false, role: .other,
                                               placement: .right)
            // AIMP's equalizer action is its key's: NullPlayer's equalizer opens it, not a second one.
            companion.standsForEqualizer = true
            // `[EquaForm] Extends` (left, top, right, bottom) places it beside the deck, as AIMP's
            // conversion writes its `Placement` (2, right, the same margins): Crysis's 14,11,14,0
            // opens it 11 px down from the deck's top.
            let extends = AIMPNode.numbers(ini["EquaForm", "Extends"])
            if extends.count == 4 { companion.declaredPlacement = .init(side: .right, margins: .init(left: extends[0], top: extends[1], right: extends[2], bottom: extends[3])) }
            companions.append((companion, root))
        }
        // `TrayControl.xml` is the Mini Player and `TrayControlFlow.xml` the strip over it (Desktop Player's
        // catalogue screenshot shows both). One with nothing in it, or whose items have no size, is none.
        let tray = [AIMPFormRole.miniPlayerForm, miniPlayerStrip].map { name in
            documents.node(name + ".xml").map(Layout.items).flatMap { $0.isEmpty ? nil : $0 }
        }
        if let player = tray[0] { companions += shape.miniPlayer(player, strip: tray[1]) }
        // A layout that locks one side keeps it and sizes by the other: AIMP 5.40 sizes Millenium AIO
        // v1.0 (`AllowResizeByWidth="0"`) by its bottom edge and not its right.
        var index = Build(shape: shape, dialect: dialect, strings: strings).index(form, companions: companions, locks: locks)
        // The deck gives up its playlist's room when its key hides it.
        if let site = shape.playlistSite { index.collapsibleItems = [site] }
        return (index, companions.map(\.companion))
    }

    /// How each BMP picture is cut, by lowercased object name: its `main.ini` section's `SkinFrames`,
    /// `SkinLayout` (1 stacked), `SkinHitTestMask` (1) and its frame, `Margins` (left, top, right, bottom)
    /// and the two stretched columns `TLC` and `TRC` (each `left, top, right, bottom`): columns stretch a bitmap whatever its `StretchMode`.
    static func bitmapLayouts(_ ini: INIFile) -> [String: AIMPSkinImage.Layout] {
        var layouts: [String: AIMPSkinImage.Layout] = [:]
        for section in ini.sections {
            var layout = AIMPSkinImage.Layout()
            layout.frames = max(1, Int(section["SkinFrames"] ?? "") ?? 1)
            layout.stacked = section["SkinLayout"] == "1"
            if section["SkinHitTestMask"] == "1" { layout.namedHitFrame = Int(section["SkinHitTestMaskFrame"] ?? "") ?? 0 }
            let m = AIMPNode.numbers(section["Margins"])
            if m.count == 4 { layout.margins = .init(left: m[0], top: m[1], right: m[2], bottom: m[3]) }
            let left = AIMPNode.numbers(section["TLC"]), right = AIMPNode.numbers(section["TRC"])
            if left.count == 4, right.count == 4 {
                layout.columns = .init((left[0], left[2] - left[0]), (right[0], right[2] - right[0]))
            }
            layouts[section.name.lowercased()] = layout
        }
        // An arrow whose section names no `SkinFrames` takes the default states (`ScrollArrowNames.frames`).
        for name in AIMPControlClass.ScrollArrowNames.aimp3.pictures where ini[name, "SkinFrames"] == nil {
            layouts[name, default: .init()].frames = AIMPControlClass.ScrollArrowNames.frames
        }
        return layouts
    }
}

extension AIMPSkinAIMP3.Layout {
    /// A layout document's `<item>`s, as AIMP 3.0 writes them.
    static func items(of document: AIMPNode) -> [Self] {
        document.children("item").map(Self.init)
    }

    init(_ node: AIMPNode) {
        self.init(name: node["Name"], isDockSite: node["Class"] == "TAIMPLayoutDockSiteItem", align: node["Align"],
                  level: node["AlignLevel"], margins: node["AlignMargins"], minSize: node["MinSize"], maxSize: node["MaxSize"],
                  autoSize: node["AutoSize"], resizesByWidth: node["AllowResizeByWidth"], resizesByHeight: node["AllowResizeByHeight"],
                  clipsChildren: node["ClipChildrens"], items: Self.items(of: node))
    }
}

extension AIMPSkinAIMP3 {
    // MARK: - main.ini

    /// One object `main.ini` places.
    struct Object {
        let name: String
        /// The item it is placed in.
        let item: String
        /// AIMP 3's `PlaceInfo`: the edges it keeps (left, top, right, bottom), its distances from
        /// them, and its own size.
        let anchors: [Int]
        let margins: [Int]
        let size: CGSize
        /// Back to front.
        let z: Int
        let kind: Kind
        /// `Font`: `name,BGR,height,style`.
        let font: String?
        /// `TextAlign`: 0 left, 1 right, 2 centred.
        let textAlign: Int?
        /// A slider's `Orientation`: 0 upright, 1 across, 2 a knob turned through its frames.
        let orientation: Int?
        /// `Color` (Delphi): the quick search box's fill.
        var color: Int64? = nil
    }

    /// What an object is: `[CustomObjects]`' class, else AIMP's own object its name names.
    enum Kind {
        /// `ClassTextLabel`: a caption, or a template of the playing file's tags (`%T`).
        case text(String)
        /// `ClassNumLabel;4`: the time in `digits` places, `indent` apart.
        case time(Time, digits: String, indent: String)
        /// `ClassNumLabel;5` and `;6`.
        case bitrate, sampleRate
        /// `ClassStatusLabel`: a picture per play state; `;2` shows the player's.
        case status(showsState: Bool)
        case seekBar
        /// `ClassAnimator`, a frame every `interval` ms.
        case animator(interval: String)
        /// `ClassSpectrum`: `peaks` bars `indent` apart in `colour` (Delphi), hanging from the top when `hangs`.
        /// `masked`: `SkinHitTestMask` 1, the picture is the bars themselves (`control`). `peakColour` is the
        /// peak lines' colour (Delphi), nil with `DisablePeaks` 1.
        case spectrum(peaks: String, indent: String, colour: Int64?, hangs: Bool, masked: Bool, peakColour: Int64?)
        case coverArt
        /// A level meter's channel: the `prvVisual` pin it shows (`LevelL`, `LevelR`).
        enum Channel: Equatable {
            case left, right

            var pin: String { self == .left ? "LevelL" : "LevelR" }
        }
        /// `ClassLevelGauge`, and the Mini Player's `TrayLC`/`TrayRC`: a level meter on `channel`
        /// (`Source` 0 the left level, 1 the right), drawn as its `Style` says and eased at its
        /// `ReactionSpeedLevelUp`/`Down` (`AIMPControlClass.Gauge`; Gentator v1.0's 16-frame needles,
        /// `Style=3`; 220V AIO's bars).
        case levelGauge(channel: Channel, gauge: AIMPControlClass.Gauge)
        /// `ClassRating`: the playing track's rating, five stars of its picture `indent` apart (AIMP's
        /// conversion makes it a `Rating`, `IndentBetweenDigits` its `IndentBetweenFrames`; hm Touch's
        /// 60x12 strip of 12-px stars, MESS v1.1's 150-px strip of 38-px stars 10 px over each other).
        case rating(indent: String?)
        /// `AIMPEQDisplay`: the curve's and the preamp line's colours (`EQVISE`, `EQVISL`, Delphi).
        case equalizerDisplay(curve: Int64?, preamp: Int64?)
        /// AIMP's own object (`playpausebtn`, `volumebar`), lowercased: the name, or through
        /// `[Clones]` the object it copies.
        case object(String)

        /// `sleepTimer`: AIMP's sleep timer, which NullPlayer does not have, so it reads zero as
        /// AIMP's does when off (GREEX's `00:00:00` under its clock).
        enum Time { case position, remaining, duration, sleepTimer }

        /// `custom` the `[CustomObjects]` class (`ClassNumLabel;4`), `base` the AIMP object the name
        /// is or copies, `setting` the object's own keys. Nil for a class NullPlayer does not draw.
        init?(custom: String?, base: String, setting: (String) -> String?) {
            let parts = custom?.split(separator: ";").map(String.init) ?? []
            switch parts.first {
            case "ClassTextLabel":
                guard let template = setting("Template"), !template.isEmpty else { return nil }
                self = .text(template)
            case "ClassNumLabel":
                switch parts.dropFirst().first {
                case "4":
                    let time: Time = setting("Static") == "1" ? .duration : setting("Reverse") == "1" ? .remaining : .position
                    self = .time(time, digits: setting("Digits") ?? "5", indent: setting("IndentBetweenDigits") ?? "0")
                case "1": self = .time(.sleepTimer, digits: setting("Digits") ?? "6", indent: setting("IndentBetweenDigits") ?? "0")
                case "5": self = .bitrate
                case "6": self = .sampleRate
                default: return nil
                }
            case "ClassStatusLabel": self = .status(showsState: parts.dropFirst().first == "2")
            case "ClassSeekBar": self = .seekBar
            case "ClassAnimator": self = .animator(interval: setting("AnimationInterval") ?? "50")
            case "ClassSpectrum": self = Self.classSpectrum(setting)
            case "ClassCoverArt": self = .coverArt
            case "ClassLevelGauge": self = Self.levelGauge(setting, right: false)
            case "ClassRating": self = .rating(indent: setting("IndentBetweenDigits"))
            default:
                func colour(_ key: String) -> Int64? { setting(key).flatMap { UInt32($0) }.map(Int64.init) }
                switch base {
                case "aimpeqdisplay": self = .equalizerDisplay(curve: colour("EQVISE"), preamp: colour("EQVISL"))
                // AIMP's own sleep timer display, a digit strip like `ClassNumLabel;1`.
                case "sleeptime": self = .time(.sleepTimer, digits: setting("Digits") ?? "6", indent: setting("IndentBetweenDigits") ?? "0")
                // AIMP's own `Spectrum` takes `ClassSpectrum`'s settings, as AIMP 2's does (ABP Black's
                // rising bars, its `Orientation=1` clone under them their reflection).
                case "spectrum": self = Self.classSpectrum(setting)
                // The Mini Player's level meters take `ClassLevelGauge`'s keys (220V AIO's bars, A
                // simple series' upright pair); with no `Source`, the channel their name says.
                case "traylc": self = Self.levelGauge(setting, right: false)
                case "trayrc": self = Self.levelGauge(setting, right: true)
                default: self = .object(base)
                }
            }
        }

        /// A level meter read from the object's own keys; `right` the channel when it names no `Source`.
        private static func levelGauge(_ setting: (String) -> String?, right: Bool) -> Kind {
            func speed(_ key: String) -> Double { setting(key).flatMap(Double.init) ?? 0 }
            let channelIsRight = setting("Source").map { $0 == "1" } ?? right
            return .levelGauge(channel: channelIsRight ? .right : .left,
                               gauge: AIMPControlClass.Gauge(kind: setting("Style"), up: speed("ReactionSpeedLevelUp"),
                                                             down: speed("ReactionSpeedLevelDown")))
        }

        /// `ClassSpectrum`'s bars, read from the object's own keys.
        private static func classSpectrum(_ setting: (String) -> String?) -> Kind {
            .spectrum(peaks: setting("Peaks") ?? "16", indent: setting("Indent") ?? "1",
                      colour: setting("Color").flatMap { Int64($0) }, hangs: setting("Orientation") == "1",
                      masked: setting("SkinHitTestMask") == "1", peakColour: AIMPControlClass.Spectrum.peaksDisabled(setting("DisablePeaks")) ? nil
                        : setting("PeakColor").flatMap { Int64($0) } ?? 0xFF_FFFF)
        }
    }

    /// The objects, `[Parents]` in file order, each placed by its own section.
    static func objects(_ ini: INIFile) -> [Object] {
        let clones = Dictionary((ini["Clones"]?.lines ?? []).map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        var originals: [String: String] = [:]
        return (ini["Parents"]?.lines ?? []).compactMap { name, item in
            let own = ini[name]
            func setting(_ key: String) -> String? { own?[key] }
            // Held as the layout's numbers are (`AIMPNode.numbers`): a size near `Int.max` would
            // round past it as a `CGFloat` and trap where it is made whole again.
            func dimension(_ key: String) -> Int { AIMPNode.held(Int(setting(key) ?? "") ?? 0) }
            guard let kind = Kind(custom: ini["CustomObjects", name], base: original(of: name, clones: clones, memo: &originals), setting: setting) else {
                return nil
            }
            return Object(name: name, item: item,
                          anchors: AIMPNode.numbers(setting("PlaceAnchors") ?? "1,1,0,0"),
                          margins: AIMPNode.numbers(setting("PlaceMargins") ?? "0,0,0,0"),
                          size: CGSize(width: dimension("PlaceWidth"), height: dimension("PlaceHeight")),
                          z: Int(setting("ZOrder") ?? "") ?? 0, kind: kind, font: setting("Font"),
                          textAlign: setting("TextAlign").flatMap { Int($0) }, orientation: setting("Orientation").flatMap { Int($0) },
                          color: setting("Color").flatMap { Int64($0) })
        }
    }

    /// The AIMP object `name` is, lowercased: itself, or through `clones` the object it copies (a
    /// copy of a copy too; a loop ends where it would come round, at the object before the one it
    /// came round to). `memo` keeps each name's answer across the objects of one load, so many
    /// objects cloning into one long chain walk it once, not once each.
    static func original(of name: String, clones: [String: String], memo: inout [String: String]) -> String {
        let start = name.lowercased()
        var path: [String] = [], at: [String: Int] = [:]
        var base = start
        var answer: String
        while true {
            // Known: every name on the way here ends where it does (the same object, or the same
            // place in the same loop).
            if let known = memo[base] { answer = known; break }
            at[base] = path.count
            path.append(base)
            guard let next = clones[base]?.lowercased() else { answer = base; break }
            if let entry = at[next] {
                // A loop, `path[entry...]`: each of its names ends at the one before it in the loop;
                // a name leading into it ends where the loop's first name does, at the last walked.
                let loop = path[entry...]
                for (k, member) in loop.enumerated() { memo[member] = loop[loop.startIndex + (k + loop.count - 1) % loop.count] }
                for member in path[..<entry] { memo[member] = base }
                return memo[start] ?? base
            }
            base = next
        }
        for member in path { memo[member] = answer }
        return answer
    }

    /// `[Playlist]`'s fonts and colours, as AIMP 3 names them.
    static func playlistSettings(_ ini: INIFile) -> [String: String] {
        var found: [String: String] = [:]
        for key in ["Nrm", "Act", "Sel", "SelAct", "NrmHdr", "ActHdr", "SelHdr", "SelActHdr", "Header", "BK", "ABK", "SBK", "SABK", "Overlay", "OverlayAlpha", "FocusColor"] {
            found[key] = ini["Playlist", key]
        }
        return found
    }
}
