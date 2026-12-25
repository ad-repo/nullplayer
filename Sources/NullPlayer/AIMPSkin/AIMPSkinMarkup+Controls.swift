import CoreGraphics
import Foundation

// The controls of a skin's XML forms, read into the model (`AIMPSkinControl` and what it holds).
// The model is built only here from markup: a reader of another format builds it with the types'
// own initialisers.

extension AIMPSkinControl {
    /// A control's XML node, kept for a script's restyle alone.
    struct Markup: Sendable {
        let node: AIMPNode
    }

    /// `controls`: the controls it holds, read (`AIMPSkinIndex` numbers them all).
    convenience init(_ node: AIMPNode, id: ID, index: AIMPSkinIndex, controls: [AIMPSkinControl]) {
        let props = node.properties
        let bindings = AIMPSkinBindings(node, names: index.names)
        let picture = props["Skin"]?.reference
        let handlers = Input.Handlers(props)
        let pictureEntry = picture.flatMap { index.resources[$0]?.entry }
        self.init(id: id, name: node["name"], className: node["class"],
                  styleKey: node["name"].flatMap { $0.isEmpty ? nil : $0 } ?? node["link"],
                  kind: AIMPControlClass(node, bindings: bindings, resources: index.resources, dialect: index.dialect),
                  bindings: bindings, savedShown: AIMPSkinItem.Layout(node, parentIsRow: true).savedShown,
                  placement: props["PlaceInfo"].map(AIMPPlacement.Info.init), controls: controls,
                  picture: picture,
                  maskFrame: skinValue("MaskFrame", props["Skin"], pictureEntry, \.maskFrame) { Int($0) }
                      .flatMap { $0 >= 0 ? $0 : nil },
                  hitTestMask: skinValue("HitTestMask", props["Skin"], pictureEntry, \.hitTestMask) { $0 }
                      .flatMap { Int($0) },
                  opacity: Double(props["BlendingModeOpacity"]?.reference ?? "").flatMap { $0 < 255 ? $0 : nil },
                  blend: Self.blendMode(props["BlendingMode"]?.reference),
                  flipX: props["FlipHorizontally"]?.reference == "True", flipY: props["FlipVertically"]?.reference == "True",
                  text: Text(node, bindings: bindings, index: index),
                  input: Input(className: node["class"], handlers: handlers, bindings: bindings, index: index),
                  tag: props["Tag"]?["value"], writtenMargins: AIMPNode.writtenNumbers(props["PlaceInfo"]?["margins"]),
                  markup: Markup(node: node))
    }

    /// This control with properties a script set over its own (`AIMPNode.overriding`), read again;
    /// the controls it holds stay as they are. One with no markup is as it is.
    func restyled(_ sets: [String: String], index: AIMPSkinIndex) -> AIMPSkinControl {
        guard let markup else { return self }
        return AIMPSkinControl(markup.node.overriding(sets), id: id, index: index, controls: controls)
    }
}

extension AIMPSkinControl.Input.Handlers {
    /// A control's (or a menu item's) `OnClick`, mouse handlers, `PopupMenu` and `Hint`.
    init(_ props: [String: AIMPNode]) {
        self.init(onClick: props["OnClick"]?.reference, onMouseDown: props["OnMouseDown"]?.reference,
                  onMouseUp: props["OnMouseUp"]?.reference, onMouseEnter: props["OnMouseEnter"]?.reference,
                  onMouseMove: props["OnMouseMove"]?.reference, onMouseLeave: props["OnMouseLeave"]?.reference,
                  popupMenu: props["PopupMenu"]?.reference, hint: props["Hint"]?.reference)
    }
}

extension AIMPSkinControl.Text {
    init(_ node: AIMPNode, bindings: AIMPSkinBindings, index: AIMPSkinIndex) {
        let props = node.properties
        let font = AIMPSkinFont(props["Font"] ?? props["Fonts"]?.named["Normal"], resources: index.resources)
        self.font = font
        // What a state's font leaves out is the normal one's (an empty `Disabled` draws as `Normal`).
        let states: [(KeyState, String)] = [(.hot, "Hot"), (.pressed, "Pressed"), (.disabled, "Disabled")]
        for (state, name) in states {
            if let node = props["Fonts"]?.named[name] { stateFonts[state] = AIMPSkinFont(node, resources: index.resources, fallback: font) }
        }
        let template = props["Template"]?.reference
        display = .resolve(caption: props["Caption"]?.reference, template: template, bindings: bindings, index: index)
        running = Self.running(template: template, bindings: bindings, index: index)
        alignment = AIMPSkinTextAlign(props["Alignment"]?.reference ?? props["TextAlign"]?.reference)
        // `.acs3`'s `TextAlign` other than left counts too: such a label is not the left-aligned
        // one AIMP sized to its text (`AIMPSkinLayout.autoSized`).
        declaresAlignment = props["Alignment"] != nil || AIMPSkinTextAlign(props["TextAlign"]?.reference).map { $0 != .left } == true
        isLeftJustified = AIMPSkinTextAlign(props["Alignment"]?.reference) == .left
        wraps = props["WordWrap"]?.reference == "True" || props["Layout"]?.reference == "MultiLine"
        centresLines = props["AlignmentVertical"]?.reference == "taVerticalCenter"
        // `AutoSize` is a set: `csWidth,csHeight` (FLAT DARK's track info) sizes both ways.
        let autoSize = Set((props["AutoSize"]?.reference ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        sizesHeight = autoSize.contains("csHeight")
        sizesWidth = autoSize.contains("csWidth")
        declaresAutoSize = props["AutoSize"] != nil
    }
}

extension AIMPSkinControl.Playlist {
    init(_ props: [String: AIMPNode], resources ids: [String: AIMPSkinResource], dialect: AIMPSkinDialect) {
        let resources = props["Resources"]?.named ?? [:]
        let color = { (flat: String, nested: String, state: String) in
            Self.color(resources, flat: flat, nested: nested, state: state, delphi: dialect.delphiColors)
        }
        picture = resources["Skin"]?.reference ?? resources["Background"]?.reference
        rowPicture = resources["ItemBackground"]?.reference
        background = color("BackgroundColor", "BackgroundColor", "")
        let fonts = Self.fonts { Self.font(resources, $0, line: $1, ids: ids) }
        headerFont = fonts.header
        headerPicture = resources["HeaderBackground"]?.reference
        expandButtons = resources["HeaderExpandButtons"]?.reference
        marks = (resources["ItemMarks"] ?? resources["SkinMarks"])?.reference
        switches = (resources["ItemSwitches"] ?? resources["SkinSwitches"])?.reference
        headerSwitches = resources["HeaderSwitches"]?.reference ?? switches
        itemIndents = AIMPSkinImage.Margins(resources["ItemIndents"]?.reference)
        headerIndents = AIMPSkinImage.Margins(resources["HeaderIndents"]?.reference)
        expandOnRight = resources["HeaderExpandButtonPosition"]?.reference == "ebpRight"
        let headerFills = resources["HeaderBackgroundColors"]?.named ?? [:]
        for focus in Focus.allCases {
            headerSelected[focus] = AIMPSkinColor(headerFills["Selected" + focus.rawValue]) ?? AIMPSkinColor(headerFills["Selected"])
        }
        var fills: [Row: AIMPSkinColor] = [:]
        fills[.playingSelected] = color("ItemHighlightColorSelectedPlaying", "ItemBackgroundColors", "PlayingSelected")
        fills[.playing] = color("ItemHighlightColorPlaying", "ItemBackgroundColors", "Playing")
        fills[.selected] = color("ItemHighlightColorSelected", "ItemBackgroundColors", "Selected")
        // A selected row's look by focus, only where declared, and only nested (`SelectedFocused`).
        looks = Self.looks(fills: fills, fonts: fonts.rows, details: fonts.details) { row, focus in
            let name = row.rawValue + focus.rawValue
            let font = { (line: String) in Self.declaredFont(resources, line: line, state: name, ids: ids) }
            return Look(fill: AIMPSkinColor(resources["ItemBackgroundColors"]?.named[name]),
                        font: font("ItemLine1"), detailFont: font("ItemLine2"))
        }
        // ARGB in `.acs3` too, as AIMP 5.40 reads it: 4X's -1208546 is orange; one with no alpha is
        // clear and draws none, as 0 (CYBERWAVE) and DS v1.1's 48383 do.
        focusRect = AIMPSkinColor(resources["FocusRectColor"])
        // `OverlayAlpha` sets how strong it is; with none, a Delphi colour has no alpha to give
        // (Technophilia's and Gilly's `OverlayColor` 16777215 alone: no overlay in AIMP 5.40).
        overlayAlpha = resources["OverlayAlpha"]?.reference.flatMap { Int($0) }
        overlay = overlayAlpha == 0 || overlayAlpha == nil && dialect.delphiColors ? nil : color("OverlayColor", "OverlayColor", "")
    }

    /// A row's font: `.acs3`'s flat `ItemLine1Font…`, else its state's (else the normal one's) in
    /// `ItemLine1Fonts`, in `.acs3`'s one value (W10, New.VK: `Segoe UI,6842472,13,0`) or declared,
    /// over the list's own default, Tahoma 13.
    /// The header's and second line's likewise (`line` `Header`, `ItemLine2`).
    private static func font(_ resources: [String: AIMPNode], _ row: Row, line: String,
                             ids: [String: AIMPSkinResource]) -> AIMPSkinFont? {
        if let flat = AIMPSkinFont(flat: resources[Self.flatFontKey(line, row)]?.reference) { return flat }
        return declaredFont(resources, line: line, state: row.rawValue, ids: ids)
            ?? declaredFont(resources, line: line, state: Row.normal.rawValue, ids: ids)
    }

    /// The font `ItemLine1Fonts` (or `line`'s) gives `state` itself, else nil. A state's `ID` is
    /// followed, so a theme's fonts reach the rows (M5's dark text in its light theme); one that
    /// gives a clear colour keeps white: read so, Sony Media Tower Reborn's rows drew nothing.
    private static func declaredFont(_ resources: [String: AIMPNode], line: String, state: String,
                                     ids: [String: AIMPSkinResource]) -> AIMPSkinFont? {
        guard let node = resources[line + "Fonts"]?.named[state] else { return nil }
        let white = AIMPSkinFont(name: "Tahoma", height: 13, bold: false, color: 0xFFFF_FFFF)
        var font = AIMPSkinFont(node, resources: ids, fallback: white)
        if font.color >> 24 == 0, font.colorID == nil { font.color = white.color }
        return font
    }

    /// `.acs3`'s flat Delphi colour (`delphi`), else `.acs4`'s and `.acs5`'s, flat or nested by
    /// state, ARGB: there a flat `0` is clear, the list over its parent's picture (Arc's light
    /// pane; W10's dark one under a clear white `16777215`), not black.
    private static func color(_ resources: [String: AIMPNode], flat: String, nested: String, state: String, delphi: Bool) -> AIMPSkinColor? {
        if let color = AIMPSkinColor(resources[flat], delphi: delphi) { return color }
        return AIMPSkinColor(resources[nested].flatMap { state.isEmpty ? $0 : $0.named[state] })
    }
}

extension AIMPSkinControl.Library {
    /// The list's colours as AIMP 5.40 draws them: its rows in `RowColor1` (and `RowColor2`, every
    /// other row, which the browser has no room for), filling the list even with no rows (FUi Dark's
    /// 43-px stripes), else `BackgroundColor` (`.acs5`); never `ColorContent` or `ColorText`, which
    /// AIMP 5.40 sets aside as it converts an `.acs4` (FUi's orange `LayoutContainer1` stays under
    /// its white rows). An `.acs4`'s flat values are Delphi colours (`delphiFlatColors`).
    init(_ props: [String: AIMPNode], dialect: AIMPSkinDialect) {
        func style(_ name: String) -> AIMPNode? {
            for group in ["StyleContent", "Style"] {
                if let node = props[group]?.named[name] { return node }
            }
            return nil
        }
        func source(_ name: String) -> AIMPSkinColor? { AIMPSkinColor(style(name), delphi: dialect.delphiFlatColors) }
        sources = Sources(fill: source("RowColor1") ?? source("BackgroundColor"), selected: source("RowColorSelected"),
                          selectedText: source("RowColorSelectedText"), rowText: source("RowColorText"))
        // Before any theme is read, a value the skin gives outright.
        self = resolved { color in
            guard case .argb(let argb)? = color, argb >> 24 != 0 else { return nil }
            return argb
        }
    }
}

extension AIMPSkinControl.Tabs {
    /// `IndentBetweenTabs` as written, held to a sane gap: a skin may write any number.
    static func spacing(_ value: String?) -> CGFloat {
        value.flatMap { Int($0) }.map { CGFloat(min(max($0, -1000), 1000)) } ?? 0
    }

    init(_ node: AIMPNode, bindings: AIMPSkinBindings, resources: [String: AIMPSkinResource]) {
        let props = node.properties
        let options = props["TabsOptions"]?.named ?? [:]
        source = bindings.links.first { ["prvPlaylistManager", "prvMusicLibraryManager"].contains($0.source ?? "") }?.source
        picture = props["SkinTab"]?.reference ?? props["TabSkin"]?.reference
        optionsPicture = options["Skin"]?.reference
        font = AIMPSkinFont(options["FontActive"] ?? options["Font"] ?? props["FontActive"] ?? props["Font"] ?? props["Fonts"]?.named["Active"],
                            resources: resources)
        activeFont = AIMPSkinFont(options["FontActive"] ?? options["Font"], resources: resources)
        playingFont = AIMPSkinFont(options["FontPlayingActive"] ?? options["Font"], resources: resources)
        isVertical = props["VerticalLayout"]?.reference == "True"
        offsets = AIMPSkinImage.Margins(options["TextOffsetsActive"]?.reference)
        alignment = options["TextAlignment"]?.reference.map { AIMPSkinTextAlign($0) ?? .left } ?? .center
        rowOffsets = AIMPSkinImage.Margins(props["TabsOffset"]?.reference)
        listsSources = bindings.links.contains { $0.source == "prvMusicLibraryManager" && $0.pin == "DataSources" }
        idleFont = options["Font"].map { AIMPSkinFont($0, resources: resources) }
        // A script turns it on with a number (A4 3.2's `Set('TabsOptions.AutoSize', 1)`).
        autoSizes = ["True", "1"].contains(options["AutoSize"]?.reference)
        maxWidth = options["AutoSizeMaxWidth"]?.reference.flatMap(Double.init).map { CGFloat($0) }
        idleOffsets = AIMPSkinImage.Margins(options["TextOffsets"]?.reference)
        spacing = Self.spacing(options["IndentBetweenTabs"]?.reference)
    }
}

extension AIMPSkinSearchHint {
    /// Nil where the skin declares no `HintTextColor`. A resource is resolved as it is drawn: AIMP
    /// 5.40 draws Bliss_AIO's "Quick search" in its `Skin.pfeSearch.HintTextColor`.
    init?(_ props: [String: AIMPNode]) {
        guard let color = AIMPSkinColor(props["HintTextColor"]) else { return nil }
        self.init(color: color, alignment: AIMPSkinTextAlign(props["TextAlign"]?.reference) ?? .left)
    }
}

extension AIMPControlClass {
    /// The key classes whose `CoverFrame` is drawn over them (`AIMPSkinLayout.Control.cover`).
    static let coveredClasses: Set<String> = ["Panel", "TextDisplay", "RunningLine", "Button"]

    /// A control's class, by its `link` to one of NullPlayer's lists, else by its `class`, a scroll
    /// bar or search box bound to a list being that list's.
    init(_ node: AIMPNode, bindings: AIMPSkinBindings, resources: [String: AIMPSkinResource], dialect: AIMPSkinDialect) {
        let props = node.properties
        func integer(_ name: String) -> Int? { Int(props[name]?.reference ?? "") }
        let name = node["class"] ?? ""
        // Read as `AIMPSkinControl.maskFrame` is: the `Skin`'s, else its resource's (Windows Media
        // Player 11's gloss, frame 2, over its cover). A negative one is none, for every class.
        let skinEntry = props["Skin"]?.reference.flatMap { resources[$0]?.entry }
        let coverFrame = skinValue("CoverFrame", props["Skin"], skinEntry, \.coverFrame) { $0 }
            .flatMap { Int($0) }.flatMap { $0 >= 0 ? $0 : nil }
        func keyed(_ role: Key.Role) -> Key {
            // A panel's `Color` fills it, and so does an extended text display's: FLAT DARK's track
            // info, a clear black box behind each line as AIMP 5.40 draws it.
            Key(role: role, fill: name == "Panel" || name == "TextDisplayEx" ? AIMPSkinColor(props["Color"]) : nil,
                fixedFrame: integer("Frame") ?? 0, framesPerState: integer("FramesPerState"),
                // A panel's 0 is none too: its cover is a frame past the one it rests on. A text
                // display's, running line's and button's lie over their text as a panel's does:
                // AIMP fades Golden Lady's, Matto's and Protos's running lines at their ends.
                coverFrame: Self.coveredClasses.contains(name) ? coverFrame.flatMap { $0 > 0 ? $0 : nil } : nil)
        }
        func key(_ role: Key.Role) -> AIMPControlClass { .key(keyed(role)) }
        func slider(seek: Bool) -> AIMPControlClass {
            .slider(Slider(isSeek: seek, isVertical: name == "SliderVertical" || props["Orientation"]?.reference == "oVertical",
                           thumb: props["SkinThumb"]?.reference,
                           // A slider's own `Waveform` colours where it gives them (DEFIX Hi-End's seek
                           // slider: the played part in `Skin.Color.Spect.1`, the rest `Spectdark`).
                           progressColor: AIMPSkinColor(props["Waveform"]?.named["ColorProgress"]) ?? AIMPSkinColor(props["ColorProgress"]),
                           color: AIMPSkinColor(props["Waveform"]?.named["Color"]) ?? AIMPSkinColor(props["Color"])))
        }
        let digits = Digits(places: integer("Digits"), indent: integer("IndentBetweenDigits") ?? 0)
        let spectrum = Spectrum(columns: integer("ColumnsCount") ?? 16, indent: CGFloat(integer("ColumnsIndent") ?? 1),
                                color: AIMPSkinColor(props["Color"], delphi: dialect.delphiFlatColors),
                                peakColumns: props["PeakColumns"]?.reference,
                                peakSegment: CGFloat(max(1, integer("PeakColumnsSegmentation") ?? 1)),
                                // `asoBottom` hangs the bars from the top: ZiX v3.6's reflection, a mirror in AIMP 5.40.
                                hangs: props["Orientation"]?.reference == "asoBottom",
                                // AIMP 4's `SpectrumDisplay` binds `PeakColor`, which its peak lines need; `DisablePeaks` turns them off.
                                peakColor: AIMPControlClass.Spectrum.peaksDisabled(props["DisablePeaks"]?.reference) ? nil
                                    : AIMPSkinColor(props["PeakColor"], delphi: dialect.delphiFlatColors),
                                peakLimits: props["PeakLimits"]?.reference,
                                source: .init(props["Source"]?.reference))
        switch node["link"] {
        case "PlaylistSearch"?: self = .search(.playlist, textAlign: AIMPSkinTextAlign(props["TextAlign"]?.reference)); return
        case AIMPSkinList.playlist.rawValue?: self = .playlist(.init(props, resources: resources, dialect: dialect)); return
        case AIMPSkinList.libraryTree.rawValue?: self = .libraryTree(.init(props, dialect: dialect)); return
        case AIMPSkinList.libraryTable.rawValue?: self = .libraryTable(.init(props, dialect: dialect)); return
        default: break
        }
        switch name {
        case "Button": self = key(.button)
        case "Switch": self = key(.switch)
        case "SearchEdit":
            // Its `Color` read as ARGB (AIMP 5.40 leaves Arc's and GOM Audio 7.10's `0` clear). The integer
            // `-1` is no colour, as an AIMP 3 box's: AIMP leaves granny V22's unfilled. Tested on the raw
            // integer, so a real white (`4294967295`) still fills.
            let list = bindings.links.first { $0.pin == "QuickSearch" }?.source.flatMap(AIMPSkinList.init(rawValue:))
            let noColour = props["Color"].flatMap(AIMPSkinColor.number) == -1
            self = list.map { .search($0, hint: AIMPSkinSearchHint(props), textAlign: AIMPSkinTextAlign(props["TextAlign"]?.reference),
                                      color: noColour ? nil : AIMPSkinColor(props["Color"])) } ?? key(.picture)
        case "TabControl":
            let tabs = AIMPSkinControl.Tabs(node, bindings: bindings, resources: resources)
            let group = bindings.links.first { $0.target == "Action" && $0.pin == "Pages" }?.source
            self = tabs.source.map { .tabControl(tabs, manager: $0) } ?? group.map { .pageTabs(tabs, group: $0) } ?? key(.picture)
        case "PlaylistTabs": self = .playlistTabs(AIMPSkinControl.Tabs(node, bindings: bindings, resources: resources))
        case "PlaylistBox":
            self = .playlistBox(font: AIMPSkinFont(flat: props["Font"]?.reference),
                                centred: AIMPSkinTextAlign(props["TextAlign"]?.reference) == .center)
        case "Gauge":
            let up = node.number("ReactionSpeedLevelUp") ?? 0, down = node.number("ReactionSpeedLevelDown") ?? 0
            self = .gauge(Gauge(kind: props["Kind"]?.reference, up: up, down: down))
        case "Animator": self = .animator(Animator(interval: node.number("AnimationInterval"), reversed: props["AnimationReversed"]?.reference == "True"))
        case "TimeDisplay": self = .time(digits)
        case "DigitsDisplay": self = .digits(digits)
        case "EqualizerDisplay":
            // `.acs3` writes its lines' colours as Delphi colours, opaque (`AIMPSkinDialect.delphiColors`):
            // read as ARGB, Sento Dark Elegance's gold curve, `8305618`, had no alpha and drew nothing.
            func line(_ name: String) -> UInt32? {
                guard case .argb(let argb)? = AIMPSkinColor(props[name], delphi: dialect.delphiColors) else { return nil }
                return AIMPSkinColor.visible(argb: argb)
            }
            self = .equalizer(preamp: line("ColorPreamp"), curve: line("ColorCurve"))
        case "CoverArtDisplay":
            let maskMode = skinValue("MaskMode", props["Skin"], skinEntry, \.maskMode) { $0 }
            self = .coverArt(Cover(coverFrame: coverFrame, blur: node.blurLevel, maskOnly: ["1", "tmmapplytocontent"].contains(maskMode?.trimmingCharacters(in: .whitespaces).lowercased() ?? "")))
        case "WaveFormDisplay": self = .waveForm(Trace(color: AIMPSkinColor.delphi(props["ColorContent"]), channel: props["Source"]?.reference))
        case "Rating": self = .rating(keyed(.picture), indent: integer("IndentBetweenFrames") ?? 0)
        case "SpectrogramDisplay":
            self = .spectrogram(Spectrogram(background: AIMPSkinColor(props["ColorBackground"]), content: AIMPSkinColor(props["ColorContent"])))
        case "PageSelector": self = .pageSelector(group: bindings.links.first { $0.target == "Action" && $0.pin == "Pages" }?.source)
        case "VisualDisplay": self = .visualization(spectrum, cover: coverFrame)
        case "SpectrumDisplay": self = .spectrum(spectrum)
        case "StateDisplay": self = .stateDisplay
        case "SliderMasked": self = .selector
        case "BlurredGlass": self = .glass(blur: node.blurLevel, tint: AIMPSkinColor(props["Color"]))
        case "WaveformDisplay": self = .waveform(background: AIMPSkinColor(props["ColorBackground"]), content: AIMPSkinColor(props["ColorContent"]))
        case "SeekBar": self = slider(seek: true)
        case "RunningLine": self = key(.runningLine)
        case let other where other.hasPrefix("ScrollBar"):
            if let view = bindings.links.first(where: { $0.pin == "ScrollBarVert" })?.source {
                self = .viewScrollBar(view: view, thumb: props["SkinThumb"]?.reference)
            } else {
                self = bindings.links.contains(where: { $0.source == AIMPSkinList.playlist.rawValue })
                    ? .playlistScrollBar(thumb: props["SkinThumb"]?.reference) : key(.picture)
            }
        case let other where other.hasPrefix("TextDisplay"): self = key(.textDisplay)
        case let other where other.hasPrefix("Slider"): self = slider(seek: false)
        default: self = key(.picture)
        }
    }
}

extension AIMPSkinFont {
    /// A font property, read one way wherever a skin gives one: a `Schema.xml` font (`TASEFont`) by
    /// `ID`, `.acs3`'s one value (`Tahoma,13952279,12,2`), or declared inline (`Name`, `Height`,
    /// `Style`, `Color`), each over the last; what none says is `fallback`'s.
    init(_ property: AIMPNode?, resources: [String: AIMPSkinResource], fallback: AIMPSkinFont = .standard) {
        var font = fallback
        // A `TASEFont` is a whole font: what it leaves out is AIMP's for a resource (12 px), and its
        // colour is ARGB, clear included (Lumin's tab caption font).
        if let id = property?.named["ID"]?["value"], let chain = AIMPSkin.resource(id, in: resources)?.chain, !chain.isEmpty {
            font = AIMPSkinFont(resource: chain)
            font.resource = Resource(id: id, name: font.name, height: font.height, bold: font.bold, color: font.color)
        }
        if let whole = AIMPSkinFont(flat: property?.reference) { font = whole }
        self = property.map { AIMPSkinFont(declared: Declaration($0), over: font, clearIsDelphi: true) } ?? font
        // A state that keeps its base's resource keeps the settings the base declared over it; one naming
        // another resource declares only its own.
        if let property, resource != nil {
            let inheritsDeclared = resource?.id == fallback.resource?.id ? fallback.resource?.declared ?? [] : []
            resource?.declared = Declaration(property).declaredSettings.union(inheritsDeclared)
        }
        // A face named empty (`.acs3`'s `,0,12,0`) is AIMP's default.
        if name.isEmpty { name = Self.standard.name }
    }
}

extension AIMPPlacement.Info {
    init(_ property: AIMPNode) {
        anchors = AIMPNode.numbers(property["anchors"] ?? "1,1,0,0")
        margins = AIMPNode.numbers(property["margins"] ?? "0,0,0,0")
        size = AIMPNode.size(property["Size"] ?? "0,0")
    }
}

private extension AIMPNode {
    /// `BlurLevel`, held to AIMP's 0–100: the blur's sigma grows with it, and a glass blurs every frame.
    var blurLevel: Double? { number("BlurLevel").map { min(max($0, 0), 100) } }
}

/// A control's `Skin` value under `key`, else the one its resource `entry` gives (`field`): the mask,
/// hit-test mask, cover and mask mode read so. `parse` reads each source; one it refuses falls through
/// to the other.
private func skinValue<T>(_ key: String, _ skin: AIMPNode?, _ entry: AIMPSkinResource.Entry?,
                          _ field: KeyPath<AIMPSkinResource.Entry, String?>, _ parse: (String) -> T?) -> T? {
    skin?[key].flatMap(parse) ?? entry?[keyPath: field].flatMap(parse)
}
