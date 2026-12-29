import CoreGraphics
import Foundation

extension AIMPSkinAIMP2 {
    /// AIMP 2's built-in objects that AIMP 3.0 writes as `[CustomObjects]`, by lowercased name.
    private static let builtIns = [
        "time": "ClassNumLabel;4", "brinfo": "ClassNumLabel;5", "srinfo": "ClassNumLabel;6",
        "playermode": "ClassStatusLabel;2", "spectrum": "ClassSpectrum", "seekbar": "ClassSeekBar",
        "ititle": "ClassTextLabel;1", "iartist": "ClassTextLabel;2", "ialbum": "ClassTextLabel;3", "igenre": "ClassTextLabel;5",
        // The Mini Player's, as AIMP 5.40's conversion of Azenis 2 makes them.
        "traytime": "ClassNumLabel;4", "traykbps": "ClassNumLabel;5", "traykhz": "ClassNumLabel;6",
        "traystatus": "ClassStatusLabel;2", "trayseek": "ClassSeekBar",
    ]
    /// The equalizer panel's own names for sliders the player has too.
    private static let aliases = [("balance", "BalanceSlider"), ("speed", "SpeedSlider")]
    /// The sleep timer's display: NullPlayer has no sleep timer.
    private static let withoutCounterpart: Set<String> = ["sleeptime"]
    /// What a `ClassTextLabel;N` shows: title, artist, album, year, genre.
    private static let labelTemplates = ["1": "%T", "2": "%R", "3": "%A", "4": "%Y", "5": "%G"]
    /// The playlist's own parts (its detached title bar's keys, its scroll bar, its tab scroll keys):
    /// no panel's objects, whatever parent the skin gives them.
    private static let playlistParts: Set<String> = ["plsmenu", "plsclose", "playlistscroll", "tcn", "tcp"]
    /// The Mini Player's level meters.
    private static let levelMeters: Set<String> = ["traylc", "trayrc"]
    /// A playlist row's star strip: four states side by side.
    private static let ratingFrames = 4
    /// A digit strip's glyphs: 0–9, the separator, the minus and a blank, as AIMP 3's.
    private static let digitGlyphs = 13
    /// The largest window side a skin's `FormMinW`/`FormMinH` is taken at.
    private static let largestSide = 16_384
    /// The lit tab's caption is set in this many px past `ActiveTabMargineOffset`, as AIMP 5.40 sets it.
    private static let tabTextInset = 2

    /// One object as AIMP 2 places it, whichever version wrote it, before it is an `Object`.
    struct Placed {
        let name: String
        /// The panel's item.
        let item: String
        /// Left, top, right, bottom in the panel.
        let bounds: [Int]
        /// 0 keeps the left edge, 1 the right, 2 both, 3 neither.
        let align: Int
        /// The panel's size when the skin was saved (version 3's `ParentBounds`): a right-kept edge
        /// is measured from it, and what lies outside it does not show.
        let parentSize: CGSize?
        /// Its own keys (Font, TextAlign, Digits, Reverse, Static, Orientation, SkinFrames, Color,
        /// Peaks…), by lowercased key.
        var settings: [String: String]
        /// What it is when AIMP 3.0 would write it in `[CustomObjects]` (`ClassNumLabel;4`).
        var custom: String?
        /// The AIMP object it is or copies, lowercased.
        var base: String

        func setting(_ key: String) -> String? { settings[key.lowercased()] }
    }

    /// What `main.ini` says of the windows rather than their objects.
    struct Settings {
        /// The window sizes from its edges: every skin but a version 3 one with `FormDisableResizing` 1.
        var sizingEdge: String?
        /// `[Playlist]`'s fonts (`Nrm`, `Act`, `Sel`, `SelAct`) and colours (`BK`, `ABK`, `SBK`, `SABK`).
        var playlist: [String: String] = [:]
        /// The playlist's tab row .
        var tabs = AIMPSkinAIMP3.TabRow()
        /// The window's least size (`FormMinW`/`FormMinH`).
        var minimumSize: CGSize?
    }

    // MARK: Pictures

    /// Each object's picture cut into its states, a slider's lit track as its second frame, the
    /// panels' stretching columns, the docked `BottomDock` state, the playlist tab.
    func layOut(_ images: inout [String: AIMPSkinImage], objects: [Placed], playlistDocked: Bool) {
        for object in objects {
            let key = object.name.lowercased()
            guard let image = images[key + ".img"] else { continue }
            let cut = Self.cut(object, image)
            images[key + ".img"] = cut
            if let lit = images[key + "_sel.img"], cut.frameCount == 1, let track = AIMPSkinImage.stacking([image, lit]) {
                images[key + ".img"] = track
            }
        }
        for (panel, columns) in stretchColumns() {
            if let image = images[panel + ".img"] { images[panel + ".img"] = image.laidOut(AIMPSkinImage.Layout(columns: columns)) }
        }
        if let dock = images["bottomdock.img"], dock.height > 1 {
            let state = dock.stackedFrame(playlistDocked ? 1 : 0, of: 2) ?? dock
            // The dock keeps its own width, even past `MainClient`'s: Hameleon's is 348 px under a
            // 338-px player, and AIMP 5.40 opens the all-in-one window at 634 (348 + its 286-px equalizer).
            images["bottomdock.img"] = state
        }
        if let tab = images["activetab.img"] { images["tabctrltab.img"] = tab }
        if let rating = images["playlistrating.img"], rating.width >= Self.ratingFrames {
            images["playlistrating.img"] = rating.laidOut(AIMPSkinImage.Layout(frames: Self.ratingFrames))
        }
        // An arrow that declares no `SkinFrames` takes the default states AIMP 3.0's arrows without one do
        // (`ScrollArrowNames.frames`), a single-frame strip at least a state wide; a declared one stands.
        let frames = AIMPControlClass.ScrollArrowNames.frames
        for name in AIMPControlClass.ScrollArrowNames.aimp3.pictures + AIMPSkinAIMP3.TabRow.keyPictures where ini[name, "SkinFrames"] == nil {
            if let arrow = images[name + ".img"], arrow.frameCount == 1, arrow.width >= frames {
                images[name + ".img"] = arrow.laidOut(AIMPSkinImage.Layout(frames: frames))
            }
        }
    }

    /// An object's picture cut into its states. A tray level meter's two states lie one below the other, unlit
    /// then lit (Breeze v1.2.1's 33x14 `TrayLC` in a 33x7 box, as 211 of the catalogue's 212): drawn as one
    /// frame, only its lit part showed, and the red its panel keeps under it. So it is stacked as its two frames.
    private static func cut(_ object: Placed, _ image: AIMPSkinImage) -> AIMPSkinImage {
        if levelMeters.contains(object.base), image.height == 2 * (object.bounds[3] - object.bounds[1]) {
            return image.laidOut(AIMPSkinImage.Layout(frames: 2, stacked: true))
        }
        return image.laidOut(AIMPSkinImage.Layout(frames: frameCount(object, stripWidth: image.width)))
    }

    /// How many states an object's picture holds: a digit strip's glyphs, else `SkinFrames` when the
    /// strip divides by it, else as many box widths as it holds exactly. A digit or status strip may
    /// leave columns over (Digital Light's 144-px digits; Eternity's 152-px `PlayerMode` in a 50-px
    /// box, of which AIMP 5.40 shows one box-wide state); any other picture is then one state.
    private static func frameCount(_ object: Placed, stripWidth: Int) -> Int {
        let kind = object.custom?.split(separator: ";").first
        if kind == "ClassNumLabel" { return digitGlyphs }
        if let frames = Int(object.setting("SkinFrames") ?? ""), frames > 0, stripWidth % frames == 0 { return frames }
        let box = object.bounds[2] - object.bounds[0]
        guard box > 0 else { return 1 }
        if kind == "ClassStatusLabel" { return max(1, stripWidth / box) }
        return stripWidth % box == 0 ? stripWidth / box : 1
    }

    /// The two stretching columns of each panel, by lowercased panel name, from `TLC` and `TRC`
    /// (`x1,0,x2,0`); a panel with one stretches it as two halves.
    private func stretchColumns() -> [String: AIMPSkinImage.StretchColumns] {
        var ranges: [String: [[Int]]] = [:]
        if isVersion2 {
            for (key, value) in ini["SKIN_RECTS"]?.lines ?? [] where key.uppercased().hasSuffix("_TLC") || key.uppercased().hasSuffix("_TRC") {
                ranges[key.dropLast(4).lowercased(), default: []].append(AIMPNode.numbers(value))
            }
        } else {
            for section in ini.sections {
                // In any case, the first of each, as `TMemIniFile` reads a key (`tlc`, `TLC`).
                let corner = ["TLC", "TRC"].compactMap { section[$0] }.map { AIMPNode.numbers($0) }
                if !corner.isEmpty { ranges[section.name.lowercased()] = corner }
            }
        }
        return ranges.compactMapValues { corners in
            let spans = corners.filter { $0.count == 4 && $0[2] > $0[0] }.map { (x: $0[0], width: $0[2] - $0[0]) }.sorted { $0.x < $1.x }
            switch spans.count {
            case 2: return AIMPSkinImage.StretchColumns(spans[0], spans[1])
            case 1 where spans[0].width >= 2:
                let half = spans[0].width / 2
                return AIMPSkinImage.StretchColumns((spans[0].x, half), (spans[0].x + half, spans[0].width - half))
            default: return nil
            }
        }
    }

    // MARK: Objects

    /// The panel an object's parent names, as the item it is placed in; nil for AIMP's own windows.
    private static func item(ofPanel panel: String) -> String? {
        switch panel.lowercased() {
        case "main": return "MainFrame"
        case "eq": return "MainEquaFrame"
        case "top": return "TopPanel"
        case "btm": return "BottomPanel"
        // Version 3's tray control: the Mini Player (`TrayControl`) and the strip over it.
        case "tcctrl": return AIMPSkinAIMP2.miniPlayerPanel
        case "tcinfo": return AIMPSkinAIMP2.miniPlayerInfoPanel
        case let container where container.hasPrefix("container"): return panel
        default: return nil
        }
    }

    /// Version 3: a section per object, in file order, its panel in `[Parents]`.
    func version3Objects() -> [Placed] {
        ini.sections.compactMap { section -> Placed? in
            guard let bounds = section["Bounds"].map(AIMPNode.numbers), bounds.count == 4,
                  let item = ini["Parents", section.name].flatMap(Self.item(ofPanel:)) else { return nil }
            let parent = section["ParentBounds"].map(AIMPNode.numbers)
            var settings: [String: String] = [:]
            for (key, value) in section.lines where settings[key.lowercased()] == nil { settings[key.lowercased()] = value }
            return Placed(name: section.name, item: item, bounds: bounds, align: Int(section["Align"] ?? "") ?? 0,
                          parentSize: parent.flatMap { $0.count == 4 ? CGSize(width: $0[2] - $0[0], height: $0[3] - $0[1]) : nil },
                          settings: settings, base: section.name.lowercased())
        }
    }

    /// Version 2: bounds in `[SKIN_OBJS]`, the rest in sections of their own. A tray object's panel
    /// is its `[TC_PARENTS]` value: empty the Mini Player, `INFO` the strip over it; any other value
    /// is none of AIMP 2's and the object is left out.
    func version2Objects() -> [Placed] {
        let tray = Dictionary((ini["TC_PARENTS"]?.lines ?? []).map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        func itemName(of key: String) -> String? {
            guard let trayValue = tray[key] else { return Self.item(ofPanel: ini["PARENTS", key] ?? "EQ") }
            switch trayValue.trimmingCharacters(in: .whitespaces).uppercased() {
            case "": return Self.miniPlayerPanel
            case "INFO": return Self.miniPlayerInfoPanel
            default: return nil
            }
        }
        return (ini["SKIN_OBJS"]?.lines ?? []).compactMap { name, value in
            let key = name.lowercased()
            let bounds = AIMPNode.numbers(value)
            guard bounds.count == 4, !Self.playlistParts.contains(key), !key.hasPrefix("qfi"),
                  let item = itemName(of: key) else { return nil }
            var settings: [String: String] = [:]
            settings["font"] = ini["SKIN_FONTS", key]
            settings["textalign"] = ini["SKIN_TEXTALIGNS", key]
            settings["digits"] = ini["SKIN_WIDTHS", key + "digits"]
            settings["orientation"] = ini["SKIN_WIDTHS", key + "_horizontal"]
            switch key {
            case "aimpeqdisplay":
                settings["eqvise"] = ini["SKIN_FONTS", "EQVISE"]
                settings["eqvisl"] = ini["SKIN_FONTS", "EQVISL"]
            case "spectrum":
                settings["color"] = ini["SKIN_OPTIONS", "spectrumcolor"]
                settings["peaks"] = ini["SKIN_OPTIONS", "spectrumpeaks"]
            default: break
            }
            return Placed(name: name, item: item, bounds: bounds, align: Int(ini["SKIN_WIDTHS", key + "_align"] ?? "") ?? 0,
                          parentSize: nil, settings: settings, base: key)
        }
    }

    /// `[Clones]` (version 2: `[SKIN_VIRTUAL_OBJS]`), then the equalizer panel's aliases, by the copy's
    /// lowercased name, the first winning.
    private var clones: [String: String] {
        let own = (isVersion2 ? ini["SKIN_VIRTUAL_OBJS"] : ini["Clones"])?.lines ?? []
        return Dictionary((own + Self.aliases.map { (key: $0.0, value: $0.1) }).map { ($0.key.lowercased(), $0.value) },
                          uniquingKeysWith: { first, _ in first })
    }

    /// Each object's `[CustomObjects]` class: the skin's own (version 3), else the one AIMP 3.0
    /// gives AIMP 2's built-in object it is or clones; a text label's template; a digit strip's
    /// places, as many glyphs as fit when the skin gives none; a slider's direction, from its
    /// shape when the skin gives none.
    func classified(_ objects: [Placed]) -> [Placed] {
        let clones = self.clones
        var originals: [String: String] = [:]
        return objects.filter { object in
            // A panel is a window: what lies outside it does not show (cPro Insomnis' labels in
            // its collapsed top panel).
            let b = object.bounds
            return !Self.withoutCounterpart.contains(object.name.lowercased())
                && CGRect(x: b[0], y: b[1], width: b[2] - b[0], height: b[3] - b[1]).intersects(CGRect(origin: .zero, size: panelSize(object)))
        }.map { object in
            var object = object
            object.base = AIMPSkinAIMP3.original(of: object.name, clones: clones, memo: &originals)
            object.custom = ini["CustomObjects", object.name] ?? Self.builtIns[object.base]
            let width = object.bounds[2] - object.bounds[0], height = object.bounds[3] - object.bounds[1]
            let parts = object.custom?.split(separator: ";").map(String.init) ?? []
            if parts.first == "ClassTextLabel", object.setting("Template") == nil {
                object.settings["template"] = Self.labelTemplates[parts.count > 1 ? parts[1] : ""]
            }
            if parts.first == "ClassNumLabel", object.setting("Digits") == nil,
               let strip = images[object.name.lowercased() + ".img"], strip.width >= Self.digitGlyphs {
                object.settings["digits"] = String(width / (strip.width / Self.digitGlyphs))
            }
            if object.setting("Orientation") == nil, images[object.name.lowercased() + "_thumb.img"] != nil {
                object.settings["orientation"] = width > height ? "1" : "0"
            }
            return object
        }
    }

    /// The objects as AIMP 3.0 places them, stacked in the order found: `PlaceAnchors` and
    /// `PlaceMargins` from the bounds and `Align`. The playlist's own parts are left out only here, once
    /// `layOut` has cut their pictures by their `SkinFrames`.
    func objects(_ placed: [Placed]) -> [Object] {
        placed.filter { !Self.playlistParts.contains($0.name.lowercased()) }.enumerated().compactMap { z, object in
            guard let kind = AIMPSkinAIMP3.Kind(custom: object.custom, base: object.base, setting: object.setting) else { return nil }
            let b = object.bounds
            let right = Int(panelSize(object).width) - b[2]
            let (anchors, margins): ([Int], [Int])
            switch object.align {
            case 1: (anchors, margins) = ([0, 1, 1, 0], [0, b[1], right, 0])
            case 2: (anchors, margins) = ([1, 1, 1, 0], [b[0], b[1], right, 0])
            case 3: (anchors, margins) = ([0, 1, 0, 0], [b[0], b[1], right, 0])
            default: (anchors, margins) = ([1, 1, 0, 0], [b[0], b[1], 0, 0])
            }
            return Object(name: object.name, item: object.item, anchors: anchors, margins: margins,
                          size: CGSize(width: b[2] - b[0], height: b[3] - b[1]), z: z, kind: kind, font: object.setting("Font"),
                          textAlign: object.setting("TextAlign").flatMap { Int($0) },
                          orientation: object.setting("Orientation").flatMap { Int($0) },
                          color: object.setting("Color").flatMap { Int64($0) })
        }
    }

    /// The playlist's fonts and colours (version 2: `[SKIN_WIDTHS]` `Switch_*`) and the tabs' font.
    func settings() -> Settings {
        guard isVersion2 else {
            // `[File]`: `FormDisableResizing` 0 lets the window be sized from its edges, never below
            // `FormMinW`×`FormMinH` (Hameleon: 540 px tall, its playlist's left panel laid out for it).
            // Held to a window's sensible bounds: a wild value would not convert back to `Int`.
            let side = { (key: String) in min(max(0, Int(ini["File", key] ?? "") ?? 0), Self.largestSide) }
            let least = CGSize(width: side("FormMinW"), height: side("FormMinH"))
            return Settings(sizingEdge: ini["File", "FormDisableResizing"] == "1" ? nil : Self.sizingEdge,
                            playlist: AIMPSkinAIMP3.playlistSettings(ini), tabs: Self.tabRow(ini["TabCtrl"], fonts: ini["TabCtrl"]),
                            minimumSize: least == .zero ? nil : least)
        }
        let switchOf = { (key: String) in ini["SKIN_WIDTHS", "switch_" + key] }
        // The list's body is `Switch_BK`, and `Switch_SBK` the selected row (AIMP 5.40 on Azenis 2:
        // 0x282A2D under a blue selection). A `Switch_BK` of -1, a system colour AIMP 5.40 does not
        // paint, gives the body to `Switch_SBK` (Yellow v1.1's 0x282828, Dark night v1.0.1's 0x696969).
        let bk = switchOf("BK")
        let body = (bk.flatMap { Int64($0) } ?? -1) >= 0 ? bk : (switchOf("SBK") ?? bk)
        var playlist: [String: String] = [:]
        for (key, value) in [("Nrm", switchOf("Nrm")), ("Act", switchOf("Act")), ("Sel", switchOf("Sel")),
                             ("BK", body), ("ABK", switchOf("ABK")), ("SBK", switchOf("SBK"))] {
            playlist[key] = value
        }
        // Version 2 has no resizing key, and AIMP 5.40 sizes its deck by height (Azenis 2, #1170: 275 to
        // 475 px from its bottom edge, its width locked, as `windowWidthFixed` holds it). AIMP's floor is
        // 275; NullPlayer does not enforce it yet (A134).
        return Settings(sizingEdge: Self.sizingEdge, playlist: playlist, tabs: Self.tabRow(ini["SKIN_WIDTHS"], fonts: ini["SKIN_FONTS"]))
    }

    /// The tab row as AIMP 5.40's conversions draw it: the lit tab `Offset` px in, its caption centred
    /// between `ActiveTabMargineOffset` + `tabTextInset` px at each side, `ActiveTabTextOffset` down. An
    /// idle tab's by `CustomTab`'s.
    private static func tabRow(_ section: INIFile.Section?, fonts: INIFile.Section?) -> AIMPSkinAIMP3.TabRow {
        let number = { (key: String) in section?[key].flatMap { Int($0) } ?? 0 }
        // A skin may write any number: held to the largest window side, so the inset cannot overflow.
        let offsets = { (tab: String) in
            let inset = min(max(number(tab + "MargineOffset"), -Self.largestSide), Self.largestSide) + Self.tabTextInset
            return AIMPSkinImage.Margins(left: inset, top: number(tab + "TextOffset"), right: inset, bottom: 0)
        }
        let active = AIMPSkinFont(flat: fonts?["ActiveTab"]) ?? .standard
        return AIMPSkinAIMP3.TabRow(
            offsets: AIMPSkinImage.Margins(left: number("Offset"), top: 0, right: 0, bottom: 0),
            tabs: .init(
                optionsPicture: AIMPSkinAIMP3.TabRow.picture, font: active, activeFont: active, playingFont: active,
                isVertical: false, offsets: offsets("ActiveTab"), alignment: .center,
                idleFont: AIMPSkinFont(flat: fonts?["CustomTab"]), idleOffsets: offsets("CustomTab")),
            scrollKeys: scrollKeys(section))
    }

    /// AIMP 2's `ScrollBtnPlacement`: 1 puts one key at each end of the row, anything else both at its right end.
    private static func scrollKeys(_ section: INIFile.Section?) -> AIMPSkinAIMP3.TabRow.ScrollKeys {
        section?["ScrollBtnPlacement"] == "1" ? .bothEnds : .right
    }

    /// The panel's size as the skin was saved: version 3's `ParentBounds`, else its picture's
    /// (the player's is `MainClient` over a state of `BottomDock`).
    private func panelSize(_ object: Placed) -> CGSize {
        if let size = object.parentSize { return size }
        guard object.item == "MainFrame" else { return images[object.item.lowercased() + ".img"]?.frameSize ?? .zero }
        let client = images["mainclient.img"]?.frameSize ?? .zero
        let dock = images["bottomdock.img"].map { $0.height > 1 && $0.height % 2 == 0 ? $0.height / 2 : $0.height } ?? 0
        return CGSize(width: client.width, height: client.height + CGFloat(dock))
    }

    // MARK: Layout

    /// The player's layout: version 3's `MainLayout.xml` (the playlist frame's `PlaylistLayout.xml`),
    /// which it must have and read, or version 2's fixed one.
    func mainLayout() throws -> [Layout] {
        let main = isVersion2 ? [Panel(control: "MainFrame", align: "top", level: "0"), Panel(control: "PlaylistFrame", align: "client", level: "0")]
            : try documents.throwing("MainLayout.xml", missing: "An AIMP 2 skin with no MainLayout.xml.", documents.items).map(Panel.init)
        return try main.map(layout)
    }

    /// `PlaylistLayout.xml`'s panels, which version 3 must have and read when its layout holds the
    /// playlist frame, or version 2's: tabs over the top panel when `TabCtrlIsUp`, under it otherwise.
    private func playlistLayout() throws -> [Panel] {
        guard isVersion2 else {
            return try documents.throwing("PlaylistLayout.xml", missing: "An AIMP 2 skin with no PlaylistLayout.xml.", documents.items)
                .map(Panel.init)
        }
        let tabsUp = ini["SKIN_WIDTHS", "tabctrlisup"] != "0"
        return [Panel(control: "TabCtrl", align: "top", level: tabsUp ? "0" : "1"),
                Panel(control: "TopPanel", align: "top", level: tabsUp ? "1" : "0"),
                Panel(control: "BottomPanel", align: "bottom", level: "0"),
                Panel(control: "Container", align: "client", level: "0")]
    }

    /// One of AIMP 2's layout items (`<item Align Level Control>`): the panel it places.
    struct Panel {
        var control: String?
        var align: String?
        var level: String?
        var items: [Panel] = []

        init(control: String?, align: String?, level: String?, items: [Panel] = []) {
            (self.control, self.align, self.level, self.items) = (control, align, level, items)
        }

        init(_ node: AIMPNode) {
            self.init(control: node["Control"], align: node["Align"], level: node["Level"], items: node.children("item").map(Panel.init))
        }
    }

    /// One AIMP 2 layout item as the model's layout: named after its panel, the playlist and its tabs
    /// dock sites, the player and the playlist frame groups of their parts.
    private func layout(_ panel: Panel) throws -> Layout {
        var layout = Layout(align: panel.align ?? "top", level: panel.level ?? "0", items: try panel.items.map(self.layout))
        switch panel.control {
        case "MainFrame":
            layout.name = "MainFrame"
            layout.items = [Layout(name: "MainClient", align: "top", level: "0"), Layout(name: "BottomDock", align: "top", level: "1")]
        case "EqualizerFrame":
            layout.name = "MainEquaFrame"
        case "PlaylistFrame":
            layout.name = "PlaylistFrame"
            let list = Layout(align: "client", level: "2", items: try playlistLayout().map(self.layout))
            layout.items = [("PlsBottomBar", "bottom", "0"), ("PlsLeftBar", "left", "1"), ("PlsRightBar", "right", "1")]
                .filter { images[$0.0.lowercased() + ".img"] != nil }
                .map { Layout(name: $0.0, align: $0.1, level: $0.2) } + [list]
        case let control?:
            layout.name = control
            layout.isDockSite = control == "Container" || control == "TabCtrl"
        case nil:
            break
        }
        return layout
    }
}
