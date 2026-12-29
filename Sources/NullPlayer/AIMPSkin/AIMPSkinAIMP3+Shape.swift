import CoreGraphics
import Foundation

extension AIMPSkinAIMP3 {
    /// One item of a form's layout as AIMP 3.0 declares it (`MainFrame.xml`'s attribute-style
    /// `<item>`: `Name`, `Class`, `Align`, `AlignLevel`, `AlignMargins`, `MinSize`, `MaxSize`, the
    /// resize flags), or as AIMP 2's `main.ini` gives it, read by `Shape` alike.
    struct Layout {
        var name: String?
        /// `TAIMPLayoutDockSiteItem`: it holds a frame (`Shape.frame`), the playlist or its tabs.
        var isDockSite = false
        /// `top` (also when none is given), `bottom`, `left`, `right`, `client`.
        var align: String?
        var level: String?
        var margins: String?
        var minSize: String?
        var maxSize: String?
        /// `AutoSize`, `AllowResizeByWidth`, `AllowResizeByHeight`: `0` is false.
        var autoSize: String?
        var resizesByWidth: String?
        var resizesByHeight: String?
        /// `ClipChildrens`: `1` shows the controls `[Parents]` puts in it only within it, drawing and
        /// clicks (AIMP Win7's equalizer sliders, below its 246-px cover panel at the default size).
        var clipsChildren: String?
        var items: [Layout] = []
    }

    /// One item of the form as the layout documents give it: its docking, picture and natural
    /// size, the items in it, and what each control in it is (`Spec`), not yet read into the model.
    struct Shaped {
        let name: String
        let layout: AIMPSkinItem.Layout
        let texture: String?
        let items: [Shaped]
        let controls: [Spec]
        /// What it takes up when nothing stretches it, its margins around it.
        let natural: CGSize
        /// The item whose visibility picks the picture's frame (its `State`), as AIMP's conversion
        /// binds it: an AIMP 3.0 `MainDock` reads its playlist dock site.
        var stateSource: String? = nil
    }

    /// A control, as an AIMP 4 form would declare it: its class, placement, picture and what its
    /// class reads (`Build.control`).
    struct Spec {
        enum Class: String {
            case button = "Button", toggle = "Switch", textDisplay = "TextDisplay", timeDisplay = "TimeDisplay"
            case digitsDisplay = "DigitsDisplay", seekBar = "SeekBar", animator = "Animator"
            case spectrum = "SpectrumDisplay", coverArt = "CoverArtDisplay", equalizer = "EqualizerDisplay"
            case visualDisplay = "VisualDisplay"
            case slider = "Slider", sliderVertical = "SliderVertical", sliderMasked = "SliderMasked"
            case runningLine = "RunningLine", scrollBar = "ScrollBar", panel = "Panel", rating = "Rating", gauge = "Gauge"
        }

        /// One binding, `source`'s `pin` to `target`.
        struct Link {
            let source: String, pin: String, target: String
            var expression: String? = nil
        }

        var name: String
        var type: Class = .button
        let placement: AIMPPlacement.Info
        var picture: String?
        var links: [Link] = []
        /// `Frame` and `FramesPerState`.
        var frame: Int?
        var framesPerState: Int?
        var caption: String?
        var template: String?
        /// `name,BGR,height,style`.
        var font: String?
        var alignment: String?
        var thumb: String?
        /// A playlist scroll bar's arrow keys.
        var arrows: AIMPControlClass.ScrollArrowNames?
        var digits: String?
        var indent: String?
        var interval: String?
        /// A spectrum's bars and their colour (ARGB), its lit picture (`PeakColumns`), hanging.
        /// `color` is also a quick search box's fill (`[QuickSearch]`'s `Color`).
        var columns: String?
        var columnsIndent: String?
        var color: UInt32?
        var peakColumns: String?
        /// Lit in place of `peakColumns` where that picture draws nothing (`Spectrum.blankFallback`).
        var blankFallback: String?
        var hangs = false
        /// A spectrum's peak-line colour (ARGB); nil draws none.
        var peakColor: UInt32?
        /// An equalizer display's curve and preamp line (ARGB).
        var curve: UInt32?
        var preamp: UInt32?
        var popupMenu: String?
        /// A level meter's look and reaction speeds; unused by any other type.
        var gauge = AIMPControlClass.Gauge(kind: nil, up: 0, down: 0)
        /// The playlist's `Resources`, flat, as AIMP 4 names them.
        var playlist: [String: String]?
        /// A playlist's `link`.
        var isPlaylist = false
        /// AIMP 3.0's quick search box (`[QuickSearch]`): the playlist's, as AIMP 4's `SearchEdit` is.
        var isSearch = false
        /// One of AIMP's own widgets the reader stands in for (the tab strip, the list and its scroll
        /// bar): it lives inside its site (`AIMPSkinControl.confined`).
        var confined = false
        /// AIMP 3.0's playlist tab row, drawn as AIMP 4's `PlaylistTabs` (`Shape.tabs`).
        var tabs: AIMPSkinControl.Tabs?

        init(name: String, placement: AIMPPlacement.Info) {
            self.name = name
            self.placement = placement
        }

        /// One binding of this control: `source`'s `pin` to `target`.
        mutating func bind(_ source: String, _ pin: String, _ target: String) {
            links.append(.init(source: source, pin: pin, target: target))
        }
    }

    /// The playlist's tab row, as AIMP 3.0's `[TabCtrl]` and AIMP 2's settings give it (`Shape.tabs`).
    struct TabRow {
        /// The picture of the tabs.
        static let picture = "TabCtrlTab"
        /// The keys' names, and their pictures as `AIMPSkin` files them (lowercased).
        static let previousKey = "TCP", nextKey = "TCN"
        static let keyPictures = [previousKey, nextKey].map { $0.lowercased() }
        /// `TabsOffset`: the row of tabs set in from the left and top.
        var offsets = AIMPSkinImage.Margins()
        /// The tabs themselves; `Shape.tabs` places the row, so no `rowOffsets`.
        var tabs = AIMPSkinControl.Tabs(optionsPicture: picture, font: .standard, activeFont: .standard, playingFont: .standard, isVertical: false, alignment: .left)
        /// Where the keys that scroll the tabs go: AIMP 2's `ScrollBtnPlacement` gives `.right` (both at the row's
        /// right end) or `.bothEnds` (one at each end). `.none` for AIMP 3.0, whose skins place them as objects.
        enum ScrollKeys { case none, right, bothEnds }
        var scrollKeys: ScrollKeys = .none

        /// AIMP 3.0's `[TabCtrl]`. `PlayingActiveTab`'s font is `ActiveTab`'s where not given.
        static func aimp3(_ section: INIFile.Section?) -> TabRow {
            guard let section else { return TabRow() }
            let active = AIMPSkinFont(flat: section["ActiveTab"]) ?? .standard
            return TabRow(offsets: AIMPSkinImage.Margins(section["TabsOffset"]) ?? AIMPSkinImage.Margins(), tabs: .init(
                optionsPicture: picture, font: active, activeFont: active, playingFont: AIMPSkinFont(flat: section["PlayingActiveTab"]) ?? active,
                isVertical: section["VerticalLayout"] == "1", offsets: AIMPSkinImage.Margins(section["ActiveTabTextOffset"]),
                alignment: section["TextAlignment"] == "2" ? .center : .left,
                idleFont: AIMPSkinFont(flat: section["CustomTab"]), idleOffsets: AIMPSkinImage.Margins(section["CustomTabTextOffset"]),
                spacing: AIMPSkinControl.Tabs.spacing(section["IndentBetweenTabs"])))
        }
    }

    /// Reads the layout documents and the objects into `Shaped` items.
    struct Shape {
        /// The items of the frame a dock site holds, by its file name (`PlaylistFrame.xml`); nil for
        /// none.
        let frame: (String) -> [Layout]?
        let images: [String: AIMPSkinImage]
        /// Each item's objects, back to front, by the item's name without regard to case, as
        /// `[Parents]` and the layout may differ in it.
        let objects: [String: [Object]]
        /// The playlist's tab row.
        var tabRow = TabRow()
        /// `[Playlist]`'s fonts (`Nrm`, `Act`, `Sel`, `SelAct`, their `…Hdr` titles) and colours
        /// (`BK`, `ABK`, `SBK`, `SABK`).
        let playlist: [String: String]
        /// AIMP 2's, and an AIMP 3.0 skin's floating `EqFrame`: a window of the skin's own that the
        /// equalizer keys show and hide; nil when they open the equalizer as AIMP's action does.
        var equalizerWindow: String?
        /// An AIMP 3.0 deck's playlist dock site (`PlaylistFrame`): the playlist key shows and hides
        /// it, and the deck's `MainDock` picture follows it.
        var playlistSite: String?
        /// The playlist dock site's minimum height: AIMP 2's floor (`AIMPSkinDialect.playlistMinimum`), or
        /// an AIMP 3.0 skin's tallest side border (`playlistBorderHeight`, row 152); nil where neither.
        var playlistMinimum: CGFloat?
        var unnamed = 0
        /// The dock sites' frame documents being read into the tree (lowercased), and how many have
        /// been: a frame that docks itself, or frames that dock each other, would recurse until the
        /// stack ran out, and frames each docking two others would double at every level.
        private var framesReading: Set<String> = []
        private var framesRead = 0
        /// More frames than any AIMP 3.0 skin docks (`PlaylistFrame` and `EqFrame`).
        private static let mostFrames = 64
        /// Frames docked inside one another, deeper than any AIMP 3.0 skin nests them: each level is a
        /// frame's whole item tree on the worker's stack (`AIMPSkinWorker`), so the depth is capped.
        private static let mostNestedFrames = 8

        init(frame: @escaping (String) -> [Layout]?, images: [String: AIMPSkinImage], objects: [Object],
             playlist: [String: String]) {
            self.frame = frame
            self.images = images
            self.objects = Dictionary(grouping: objects, by: { $0.item.lowercased() }).mapValues { $0.sorted { $0.z < $1.z } }
            self.playlist = playlist
        }

        /// A picture that draws: AIMP 3.0 keeps a 0×0 one for every object.
        func picture(_ name: String) -> AIMPSkinImage? {
            images[(name + ".img").lowercased()].flatMap { $0.hasPixels ? $0 : nil }
        }

        /// The form's one item, `AIMP3Form`, holding the layout's items, no smaller than they take;
        /// `sizingEdge` (`[MainFrame] SizingHitTestAreaWidth`): the window sizes from its edges.
        /// `minimumSize`, AIMP 2's main window's: its least size, where the skin asks for more than its
        /// parts take (`[File] FormMinW`/`FormMinH`: Hameleon's playlist room).
        /// The `<layout>`'s own `MinSize`/`MaxSize` are left out: AIMP 5.40 opens Cute below its
        /// 830x550 and 4CarPC over its 800x480, at what their items take.
        mutating func form(_ layout: [Layout], sizingEdge: String?, minimumSize: CGSize? = nil) -> (root: Shaped, sizingEdge: String?) {
            var items: [Shaped] = []
            for child in layout { items.append(item(child)) }
            var size = Self.layout(dock: .client).slot(Self.aggregate(items))
            if let least = minimumSize {
                size = CGSize(width: max(size.width, least.width), height: max(size.height, least.height))
            }
            let least = CGSize(width: Int(size.width), height: Int(size.height))
            let root = Shaped(name: "AIMP3Form", layout: Self.layout(dock: .client, sizeMinimal: least), texture: nil,
                              items: items, controls: [], natural: .zero)
            return (root, sizingEdge)
        }

        /// One layout item, its children docked lowest `AlignLevel` first, and the controls
        /// `[Parents]` puts in it. `onPicture`: it docks in an item drawn with a picture of its own.
        mutating func item(_ source: Layout, onPicture: Bool = false) -> Shaped {
            let name: String
            if let given = source.name {
                name = given
            } else {
                unnamed += 1
                name = "AIMP3Item\(unnamed)"
            }
            let dock = AIMPSkinDock(["top": "laTop", "bottom": "laBottom", "left": "laLeft", "right": "laRight", "client": "laClient"][
                source.align ?? "top"] ?? "laTop")
            // Its level among its docked siblings, as AIMP's conversion writes it: the layout orders each
            // edge's items by it, also where a form's or frame's own items come in another order.
            let level = Int(source.level ?? "") ?? 0
            // The playlist frame's top dock is its caption while it floats: AIMP 5.40 shows it only
            // undocked (its conversion binds it `not PlaylistFrame.Docked`), and NullPlayer docks the
            // frame. NGuvu's 42-px caption over its 295-px bars, Bloom's 33-px one.
            let shown = !(name.caseInsensitiveCompare("PlsTopDock") == .orderedSame && framesReading.contains("playlistframe.xml"))
            let texture = picture(name) != nil ? name : nil
            var items: [Shaped] = []
            for child in source.items.enumerated()
                .sorted(by: { (Int($0.element.level ?? "") ?? 0, $0.offset) < (Int($1.element.level ?? "") ?? 0, $1.offset) }) {
                items.append(item(child.element, onPicture: texture != nil))
            }
            var controls: [Spec] = []
            // A dock site's own minimum, which wins over the item's limits and its content's size.
            var siteMinimum: CGSize?
            if source.isDockSite {
                // A dock site holds a frame of its own layout (`PlaylistFrame`; the equalizer's is
                // `EqFrame`); one that does not read is a finding, and the site is left as if it had none.
                let file = name.caseInsensitiveCompare("EqualizerFrame") == .orderedSame ? "EqFrame.xml" : name + ".xml"
                if !framesReading.contains(file.lowercased()), framesRead < Self.mostFrames, framesReading.count < Self.mostNestedFrames,
                   let layout = frame(file) {
                    framesRead += 1
                    framesReading.insert(file.lowercased())
                    items = []
                    for child in layout { items.append(item(child)) }
                    framesReading.remove(file.lowercased())
                } else if name == "TabCtrl" {
                    controls += tabs()
                    // With no bar of its own, the row is as tall as its tab; on a row's picture it takes that
                    // picture's height, unless docked to its top or bottom, where only the tab gives it one:
                    // AIMP 5.40 keeps Millenium v.2.0's at 30 px under its 31-px tab.
                    if !onPicture || dock == .top || dock == .bottom, picture(name) == nil, let tab = picture("TabCtrlTab") {
                        siteMinimum = CGSize(width: 0, height: Int(tab.frameSize.height))
                    }
                } else if name == "Container" {
                    // An AIMP 3.0 skin's playlist takes no room of its own beyond its side borders' height:
                    // AIMP 5.40 opens it at what its other parts take (Bloom's list, 0 px under its tab row;
                    // Pure White's and BYG's). Each reader sets `playlistMinimum`: AIMP 2's floor, AIMP 3.0's borders.
                    controls += playlistControls()
                    if let playlistMinimum { siteMinimum = CGSize(width: 0, height: playlistMinimum) }
                }
            }
            // The item's own limits and resize flags (Experience's 176x301 cover panel, bars the user
            // cannot size); a site's minimum above wins.
            func flag(_ text: String?) -> Bool? { text.map { $0 != "0" } }
            var layout = Self.layout(dock: dock, level: level, margins: AIMPSkinImage.Margins(source.margins),
                                     sizeMinimal: siteMinimum ?? AIMPNode.size(source.minSize), sizeMaximal: AIMPNode.size(source.maxSize),
                                     autoSize: flag(source.autoSize) ?? true, shown: shown,
                                     fixedWidth: flag(source.resizesByWidth) == false, fixedHeight: flag(source.resizesByHeight) == false)
            // An item with no picture is as big as what docks in it, and no smaller than its `MinSize`.
            let content = layout.floored(texture.flatMap { picture($0)?.frameSize } ?? Self.aggregate(items))
            if texture == nil, siteMinimum == nil, content.width > 0 || content.height > 0 {
                layout.sizeMinimal = CGSize(width: Int(content.width), height: Int(content.height))
            }
            // A picture item that does not size itself (`AutoSize` 0) is as big as its picture, within
            // its `MaxSize`, though its `MinSize` says less: AIMP 5.40 draws Mac OS X Style's 440x280
            // `MainClient` whole (`MinSize` 440,250), its balance and volume row inside the frame.
            if flag(source.autoSize) == false, let least = AIMPNode.size(source.minSize), let picture = texture.flatMap({ picture($0)?.frameSize }) {
                let most = AIMPNode.size(source.maxSize)
                func grown(_ minimum: CGFloat, _ picture: CGFloat, _ maximum: CGFloat?) -> CGFloat {
                    max(minimum, min(picture, maximum.flatMap { $0 > 0 ? $0 : nil } ?? picture))
                }
                layout.sizeMinimal = CGSize(width: Int(grown(least.width, picture.width, most?.width)),
                                            height: Int(grown(least.height, picture.height, most?.height)))
            }
            // A container that clips its children keeps the controls placed in it within it, as
            // AIMP 5.40 does: Win7's equalizer sliders sit below its 246-px cover panel at 596x522
            // and show once the window grows the panel over them. Without it they outlive the item.
            let clips = source.clipsChildren == "1"
            controls += self.controls(in: name, size: content).map { spec in
                var spec = spec
                if clips { spec.confined = true }
                return spec
            }
            let own = layout.floored(texture.flatMap { picture($0)?.frameSize } ?? Self.aggregate(items))
            var shaped = Shaped(name: name, layout: layout, texture: texture, items: items, controls: controls, natural: layout.slot(own))
            // The deck's bottom edge under a docked playlist: its two frames are the main window's
            // own rounded bottom (0) and the strip running on into the playlist (1). AIMP's
            // conversion binds its `State` to the playlist site's `Visibility`, and AIMP 5.40 draws
            // Crysis 2 Nanosuite's in one piece with its playlist, its rounded edge when the
            // playlist key hides it (415x288). A one-frame `MainDock` keeps its only frame.
            if name.caseInsensitiveCompare("MainDock") == .orderedSame, framesReading.isEmpty, let site = playlistSite,
               let frames = texture.flatMap({ picture($0)?.frameCount }), frames >= 2 {
                shaped.stateSource = site
            }
            return shaped
        }

        /// What `items` take docked around each other, their clients over one another; a hidden one
        /// takes no room (the playlist frame's docked-away caption).
        static func aggregate(_ items: [Shaped]) -> CGSize {
            AIMPSkinAlignment.aggregate(items.filter(\.layout.savedShown).map { ($0.layout.dock, $0.natural) }, clients: .overlap)
        }

        /// An item's docking as AIMP 4 would declare it, nothing else said.
        static func layout(dock: AIMPSkinDock?, level: Int = 0, margins: AIMPSkinImage.Margins? = nil, sizeMinimal: CGSize? = nil,
                           sizeMaximal: CGSize? = nil, autoSize: Bool = true, shown: Bool = true,
                           fixedWidth: Bool = false, fixedHeight: Bool = false) -> AIMPSkinItem.Layout {
            AIMPSkinItem.Layout(isTabbedGroup: false, dock: dock, level: level, margins: margins, size: nil, sizeMinimal: sizeMinimal,
                                sizeMaximal: sizeMaximal, autoHide: false, autoHideThreshold: nil, autoSize: autoSize, isRow: true,
                                savedShown: shown, fixedWidth: fixedWidth, fixedHeight: fixedHeight, splitter: nil)
        }

        static func place(anchors: [Int], margins: [Int], size: CGSize) -> AIMPPlacement.Info {
            AIMPPlacement.Info(anchors: anchors, margins: margins, size: CGSize(width: Int(size.width), height: Int(size.height)))
        }

        /// The playlist tabs as AIMP 5.40 draws them: the lit tab (`TabCtrlTab`'s second frame of two)
        /// `TabsOffset` in from the row's left and top, its caption in `ActiveTab`'s font, `PlayingActiveTab`'s while playing, set in by
        /// `ActiveTabTextOffset`, centred when `TextAlignment` is 2 (Delphi's `taCenter`). Glass
        /// Elegant: a dark pill 25 px in, "Default" centred in orange-red.
        func tabs() -> [Spec] {
            guard let tab = picture(TabRow.picture) else { return [] }
            let row = tabRow, vertical = row.tabs.isVertical
            let keys = tabScrollKeys()
            // A column of them runs down the whole item, a row is one tab high.
            var spec = Spec(name: Self.playlistTab, placement: Self.place(anchors: [1, 1, 1, vertical ? 1 : 0],
                                                                      margins: [row.offsets.left + keys.leftRoom, row.offsets.top,
                                                                                row.offsets.right + keys.rightRoom, vertical ? row.offsets.bottom : 0],
                                                                      size: tab.frameSize))
            spec.type = .panel
            spec.confined = true
            spec.tabs = row.tabs
            return [spec] + keys.specs
        }

        private static let playlistTab = "PlaylistTab"

        /// The scroll keys, and the room they take at each end of the row.
        private struct TabKeys {
            var specs: [Spec] = []
            var leftRoom = 0
            var rightRoom = 0
        }

        /// The keys that scroll the tabs, and the room they take at each end of the row. AIMP 5.40 draws
        /// them in their disabled frame while every tab is in view (Black Lineage 3's dim ‹ ›, over the
        /// brown its `TabCtrl` picture keeps for them). None where the skin lacks either picture.
        private func tabScrollKeys() -> TabKeys {
            guard tabRow.scrollKeys != .none, let previous = picture(TabRow.previousKey)?.frameSize,
                  let next = picture(TabRow.nextKey)?.frameSize else { return TabKeys() }
            func key(_ name: String, _ pin: String, size: CGSize, anchors: [Int], right: Int) -> Spec {
                var spec = Spec(name: name, placement: Self.place(anchors: anchors, margins: [0, 0, right, 0], size: size))
                spec.picture = name
                spec.confined = true
                spec.bind(Self.playlistTab, pin, "Action")
                return spec
            }
            // Both keys at the right end (`.right`), or the previous one at the left end and the next at the right.
            let atRight = tabRow.scrollKeys == .right
            let previousWidth = Int(previous.width), nextWidth = Int(next.width)
            return TabKeys(
                specs: [key(TabRow.previousKey, "ScrollUp", size: previous, anchors: atRight ? [0, 1, 1, 0] : [1, 1, 0, 0],
                            right: atRight ? nextWidth : 0),
                        key(TabRow.nextKey, "ScrollDown", size: next, anchors: [0, 1, 1, 0], right: 0)],
                leftRoom: atRight ? 0 : previousWidth,
                rightRoom: atRight ? previousWidth + nextWidth : nextWidth)
        }
    }
}

extension AIMPSkinAIMP3.Shape {
    /// AIMP 2's and AIMP 3.0's tray control: AIMP 5.40's Mini Player (`TrayControl`, with no master, hidden until
    /// the deck is minimized), and the strip shown over it (`TrayControlFlow`) while the pointer is over them or
    /// `PinChildren` pins it, 2 px up, as its conversions of Azenis 2, EuphoriaLux v1.0 and Millenium v1.0 write them.
    /// None for a layout that takes no room.
    mutating func miniPlayer(_ player: [AIMPSkinAIMP3.Layout], strip: [AIMPSkinAIMP3.Layout]?) -> [(companion: AIMPSkin.Companion, root: AIMPSkinAIMP3.Shaped)] {
        func takesRoom(_ root: AIMPSkinAIMP3.Shaped) -> Bool { root.layout.sizeMinimal.map { $0.width > 0 && $0.height > 0 } ?? false }
        let form = AIMPFormRole.miniPlayerForm, stripForm = AIMPSkinAIMP3.miniPlayerStrip, gap = 2
        let window = self.form(player, sizingEdge: nil).root
        guard takesRoom(window) else { return [] }
        var player = AIMPSkin.Companion(name: form, title: AIMPFormRole.title(ofForm: form, role: .other), initiallyVisible: false,
                                        role: .other, master: nil)
        player.leastPages = .shown
        var made = [(companion: player, root: window)]
        if let bar = strip.map({ self.form($0, sizingEdge: nil).root }), takesRoom(bar) {
            // Visible as a form, as an `.acs5` skin's children are.
            made.append((AIMPSkin.Companion(name: stripForm, title: stripForm, initiallyVisible: true, role: .other, master: form,
                                            declaredPlacement: .init(side: .above, margins: .init(left: 0, top: -gap, right: 0, bottom: -gap))), bar))
        }
        return made
    }
}
