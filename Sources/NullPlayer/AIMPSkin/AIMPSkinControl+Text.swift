import Foundation

extension AIMPSkinControl {
    /// What a key's caption or a display shows, and in what font, read once.
    struct Text: Sendable {
        /// Its `Font`, else its `Fonts`' `Normal`.
        let font: AIMPSkinFont
        /// Its `Fonts`' `Hot`, `Pressed` and `Disabled`, each read over `font`: a key's caption is drawn
        /// in the font of the state it is in (`captionFont(_:)`).
        var stateFonts: [KeyState: AIMPSkinFont] = [:]
        let display: Display
        /// A `RunningLine` with nothing bound to it scrolls the playing track, by its `Template`;
        /// nil when a `DisplayValue` binding says what it shows.
        let running: String?
        /// `Alignment`, else `TextAlign`, and whether `Alignment` says `taLeftJustify`.
        let alignment: AIMPSkinTextAlign?
        let isLeftJustified: Bool
        /// `WordWrap`, or a `MultiLine` layout: it breaks into lines down from its top.
        let wraps: Bool
        /// `AlignmentVertical` `taVerticalCenter`: its lines sit about the middle of its box.
        var centresLines = false
        /// `AutoSize` `csHeight`: as tall as its lines; `csWidth`: as wide as its text.
        let sizesHeight: Bool
        var sizesWidth = false

        /// Which of a key's looks shows: at rest, under the pointer, held, or turned off by its
        /// `Accessibility`.
        enum KeyState: Sendable { case normal, hot, pressed, disabled }

        /// The font a key's caption is drawn in, in `state`.
        func captionFont(_ state: KeyState) -> AIMPSkinFont { stateFonts[state] ?? font }

        /// Where a display's text comes from.
        enum Display: Sendable {
            case none
            /// Its `Caption` (`@Lng:` strings filled in).
            case caption(String)
            /// Bound to nothing: its own `Template` (window titles, RealPlayer 11's skin-info lines).
            case template(String)
            /// A `FileInfo` binding: its `Template`, else the link's `TextFormat` (`%Title`).
            case file(String)
            /// A text provider (Sony Media Tower's file type, volume): its template over its inputs.
            case concatenation(inputs: [AIMPSkinLink], template: String)
            /// A number (the clock, the position): through a template, else as AIMP writes it.
            case number(AIMPSkinLink, template: String?)

            /// What a control shows, whichever format wrote it: its `Caption`; else a `FileInfo`
            /// binding through its `Template` (else the link's `TextFormat`); else a text provider
            /// bound to `DisplayValue`, else the bound number through a template; else its own
            /// `Template`. `@Lng:` strings inside any are filled in (`Akai GX-635D - @Lng:10;`, Red
            /// Bias's `@Lng:15; %PlayCount`: "Played: 3").
            /// A `\n` written in one (a backslash and an n) breaks the line: Soot's settings window
            /// measures its rows by hidden displays of six captions a line, `@Lng:61;\n@Lng:145;…`
            /// (written 114 px tall, six lines), whose widest line AIMP 5.40 sizes its rows by. The
            /// only skin of the 788 installed that writes one (2026-12-14).
            static func resolve(caption: String?, template: String?, bindings: AIMPSkinBindings, index: AIMPSkinIndex) -> Display {
                func expanded(_ text: String) -> String {
                    AIMPSkinLanguage.expanded(text, strings: index.strings).replacingOccurrences(of: "\\n", with: "\n")
                }
                if let caption { return .caption(expanded(caption)) }
                if let file = bindings.links.first(where: { $0.pin == "FileInfo" && $0.target == "DisplayValue" }) {
                    // With neither, nothing: AIMP 5.40 leaves Pandemic AIO Simple's header, Tristania's
                    // running line and ZiX v3.6's dash clear of the title.
                    guard let format = template ?? file.textFormat else { return .none }
                    return .file(expanded(format))
                }
                if let link = bindings["DisplayValue"] {
                    if let source = link.source, let provider = index.providers[source], provider.kind == .concatenator {
                        // No `Expression`: its first input's text.
                        return .concatenation(inputs: provider.bindings.links, template: expanded(provider.template ?? AIMPSkinIndex.Provider.defaultTemplate))
                    }
                    // A template over the bound number (`%time(MS;:;)`).
                    return .number(link, template: (template ?? link.textFormat).map(expanded))
                }
                return template.map { .template(expanded($0)) } ?? .none
            }
        }

        /// What a `RunningLine` with nothing bound to its `DisplayValue` scrolls: its `Template`,
        /// else the playing track (`running`) as AIMP 5.40's own running-line template has it.
        static func running(template: String?, bindings: AIMPSkinBindings, index: AIMPSkinIndex) -> String? {
            guard bindings["DisplayValue"] == nil else { return nil }
            return template.map { AIMPSkinLanguage.expanded($0, strings: index.strings) } ?? defaultRunning
        }

        /// AIMP 5.40's running-line template (`FmtRunStr`, Options > Displaying Data), which Web
        /// Player's title line shows: ".:: 2:38 :: Sample Artist - Sample Track 1 :: MP3 :: 22 kHz,
        /// 32 kbps, 614.13 KB ::.". NullPlayer plays no chapters: `%Chapter` is empty.
        static let defaultRunning = ".:: %Duration :: %Artist - %Case(%Chapter,%Title) :: %FileFormat :: %SampleRate, %BitRate, %FileSize ::."
    }

    /// The playlist's `Resources`, in `.acs3`'s flat form (`ItemLine1FontPlaying`) or `.acs4`/`.acs5`'s
    /// nested one (`ItemLine1Fonts/Playing`).
    struct Playlist: Sendable {
        enum Row: String, Sendable, CaseIterable {
            case normal = "Normal", playing = "Playing", selected = "Selected", playingSelected = "PlayingSelected"

            /// The rows a selection lights: the ones with a look of their own by focus.
            static let selectedRows: [Row] = [.selected, .playingSelected]

            /// Its name in a flat key, `.acs3`'s and AIMP 3's form: none for the normal row, and
            /// `SelectedPlaying` for the playing and selected one, in the order of
            /// `ItemHighlightColorSelectedPlaying` (4X's orange title). The nested form
            /// (`ItemLine1Fonts`) names it by `rawValue`, `PlayingSelected`.
            var flatSuffix: String {
                switch self {
                case .normal: ""
                case .playingSelected: "SelectedPlaying"
                case .playing, .selected: rawValue
                }
            }
        }

        /// Its own background picture (GX-77's paper sheet), else its background colour.
        let picture: String?
        /// Its colours as the skin gives them, a value or a colour resource the painter reads through
        /// the theme's aliases (Sony Media Tower Reborn's white list, `Skin.FFFFFFFF`).
        let background: AIMPSkinColor?
        /// `ItemBackground`: a picture under every row (Sony Media Tower Reborn's white rows, its
        /// list's own colour black).
        let rowPicture: String?
        /// Each row's look by where the keyboard is (`looks(fills:fonts:details:byFocus:)`).
        let looks: Looks
        /// A row's fill (the normal row has none of its own), its first line's font, and its
        /// second's, the track's format and size (`ItemLine2Fonts`).
        struct Look: Equatable, Sendable {
            var fill: AIMPSkinColor?
            var font: AIMPSkinFont?
            var detailFont: AIMPSkinFont?
        }
        /// The dotted rectangle round the focused row (`FocusRectColor`, AIMP 3's `FocusColor`); a
        /// clear one, as a `FocusRectColor` of 0 (CYBERWAVE), draws none.
        var focusRect: AIMPSkinColor?
        /// A group's header (`HeaderFonts`), its picture under it (`HeaderBackground`) and its
        /// expand button (`HeaderExpandButtons`: collapsed, expanded).
        let headerFont: AIMPSkinFont
        let headerPicture: String?
        let expandButtons: String?
        /// A track's rating marks (`ItemMarks`, earlier `SkinMarks`: unrated, rated), the switch beside
        /// each row (`ItemSwitches`, earlier `SkinSwitches`) and beside each header (`HeaderSwitches`).
        let marks: String?
        let switches: String?
        let headerSwitches: String?
        /// A colour laid over its background picture, under the rows, at `OverlayAlpha` (Aurorae's
        /// near-black 0x101010 at 250 over its grey `BK` and faint wallpaper, as AIMP 5.40 draws
        /// it); nil with none or at alpha 0. Only with a picture: AIMP 5.40 tints no bare colour
        /// (Euphoria AIO's and Dekor Blue's white at 200 over no wallpaper are not drawn).
        var overlay: AIMPSkinColor?
        /// `OverlayAlpha`, 0–255, laid on `overlay` as drawn (a colour resource's too); nil keeps the
        /// colour's own alpha.
        var overlayAlpha: Int?
        /// `ItemIndents` and `HeaderIndents` (l, t, r, b): where a row's and a header's switch and
        /// text start in from the list's left, and its time and totals end in from its right (Soot's
        /// 22 and 15, as AIMP 5.40 draws them). Nil: AIMP's own few pixels.
        var itemIndents: AIMPSkinImage.Margins?
        var headerIndents: AIMPSkinImage.Margins?
        /// `HeaderExpandButtonPosition` `ebpRight`: the expand button takes no room before the switch.
        var expandOnRight = false
        /// A header's fill while every row of its group is selected (`HeaderBackgroundColors`
        /// `Selected`, and by focus `SelectedFocused`, `SelectedInactive`): AIMP 5.40 lights 4X's
        /// "test" header orange and Soot's grey over its one selected track.
        var headerSelected: [Focus: AIMPSkinColor] = [:]

        /// A row's flat font key, as `.acs3` and AIMP 3 name it (`ItemLine1Font`, `ItemLine1FontPlaying`,
        /// `ItemLine1FontSelected`, `ItemLine1FontSelectedPlaying`): the readers' and the AIMP 3
        /// conversion's one spelling.
        static func flatFontKey(_ line: String, _ row: Row) -> String {
            line + "Font" + row.flatSuffix
        }

        /// Where the keyboard is, as AIMP 5.40 lights a selected row: `focused` while the list has it
        /// (its window in front, the quick search not typed into), `inactive` otherwise. A row
        /// state's own name followed by it names its look (`PlayingSelectedFocused`).
        enum Focus: String, Sendable, CaseIterable {
            case focused = "Focused", inactive = "Inactive"

            init(hasKeyboard: Bool) { self = hasKeyboard ? .focused : .inactive }
        }

        /// A row's look while the keyboard is `focus`; the normal and playing rows look the same
        /// wherever it is.
        func look(_ row: Row, _ focus: Focus) -> Look { looks[row, focus] }

        /// Every row's look, both ways the keyboard can be: one for each, none left out.
        struct Looks: Equatable, Sendable {
            let focused: ByRow, inactive: ByRow
            subscript(row: Row, focus: Focus) -> Look { (focus == .focused ? focused : inactive)[row] }

            struct ByRow: Equatable, Sendable {
                let normal: Look, playing: Look, selected: Look, playingSelected: Look
                init(_ look: (Row) -> Look) {
                    (normal, playing, selected, playingSelected) = (look(.normal), look(.playing), look(.selected), look(.playingSelected))
                }
                subscript(row: Row) -> Look {
                    switch row {
                    case .normal: normal
                    case .playing: playing
                    case .selected: selected
                    case .playingSelected: playingSelected
                    }
                }
            }
        }

        /// Every row's look by focus, resolved once: a selected row's own `…Focused` or `…Inactive`
        /// look where the skin declares one (`byFocus`: `ItemBackgroundColors` `SelectedFocused`,
        /// `ItemLine1Fonts` `PlayingSelectedInactive`), and what it leaves out its plain state's
        /// (`fills`, `fonts`, `details`), not its normal row's.
        static func looks(fills: [Row: AIMPSkinColor], fonts: [Row: AIMPSkinFont], details: [Row: AIMPSkinFont],
                          byFocus: (Row, Focus) -> Look = { _, _ in Look() }) -> Looks {
            func byRow(_ focus: Focus) -> Looks.ByRow {
                .init { row in
                    let own = Row.selectedRows.contains(row) ? byFocus(row, focus) : Look()
                    return Look(fill: own.fill ?? fills[row], font: own.font ?? fonts[row], detailFont: own.detailFont ?? details[row])
                }
            }
            return Looks(focused: byRow(.focused), inactive: byRow(.inactive))
        }

        /// Each row's font, its second line's and the header's, from what the skin declares
        /// (`declared(row, line)`, `line` `ItemLine1`, `ItemLine2` or `Header`), whichever format
        /// wrote it. A row with none of its own takes the normal one's, over the list's own default,
        /// Tahoma 13; with none of its own, the second line is the first's font, smaller.
        static func fonts(_ declared: (_ row: Row, _ line: String) -> AIMPSkinFont?)
            -> (rows: [Row: AIMPSkinFont], details: [Row: AIMPSkinFont], header: AIMPSkinFont) {
            let normal = declared(.normal, "ItemLine1") ?? AIMPSkinFont(name: "Tahoma", height: 13, bold: false, color: 0xFFC0_C0C0)
            var small = normal
            small.height = max(9, normal.height - 2)
            let detail = declared(.normal, "ItemLine2") ?? small
            return (Dictionary(uniqueKeysWithValues: Row.allCases.map { ($0, declared($0, "ItemLine1") ?? normal) }),
                    Dictionary(uniqueKeysWithValues: Row.allCases.map { ($0, declared($0, "ItemLine2") ?? detail) }),
                    declared(.normal, "Header") ?? normal)
        }
    }

    /// The colours of the library's group tree and table (`Style` in `.acs4`, `StyleContent` in
    /// `.acs5`): the list's fill in `RowColor1` (else `BackgroundColor`), the chosen row in
    /// `RowColorSelected` with `RowColorSelectedText`, text in `RowColorText`. NullPlayer's library
    /// browser, hosted over the lists,
    /// wears them (`AIMPSkinLibraryHost`).
    struct Library: Equatable, Sendable {
        private(set) var fill: UInt32?
        private(set) var selected: UInt32?
        private(set) var selectedText: UInt32?
        private(set) var rowText: UInt32?
        /// The same four as the skin gives them, a value or a colour resource (M5's theme colours),
        /// for `resolved`.
        var sources: Sources
        struct Sources: Equatable, Sendable {
            let fill: AIMPSkinColor?, selected: AIMPSkinColor?, selectedText: AIMPSkinColor?, rowText: AIMPSkinColor?
        }

        /// The colours now, each read through `visible` (the theme's aliases; clear is none).
        func resolved(_ visible: (AIMPSkinColor?) -> UInt32?) -> Library {
            var library = self
            (library.fill, library.selected, library.selectedText, library.rowText) =
                (visible(sources.fill), visible(sources.selected), visible(sources.selectedText), visible(sources.rowText))
            return library
        }

        /// The same colours with the fill as the skin's frame shows it, `drawn`: a clear or translucent
        /// fill laid over the pane behind it (Bliss Dark SMod's tree, its rows `clNone`), which the
        /// browser over the lists must cover opaquely, the skin's keys under it hidden.
        func filled(as drawn: UInt32) -> Library {
            var library = self
            library.fill = drawn
            return library
        }
    }

    /// How a skin draws its tabs: AIMP 4's `TabControl` over `prvPlaylistManager` (the playlists), the
    /// library or a tabbed group's pages, and `PlaylistTabs`.
    struct Tabs: Sendable {
        /// The manager a `TabControl` is bound to; one bound to neither is a picture.
        var source: String?
        /// `SkinTab` (or `TabSkin`), and `TabsOptions`' `Skin`.
        var picture: String?
        var optionsPicture: String?
        /// A `TabControl`'s caption font; `PlaylistTabs`' lit tab's, and while playing.
        let font: AIMPSkinFont
        let activeFont: AIMPSkinFont
        let playingFont: AIMPSkinFont
        /// `VerticalLayout`: a column of tabs.
        let isVertical: Bool
        /// `TextOffsetsActive` (l, t, r, b), and the caption's `TextAlignment` (centred unless it says not).
        var offsets: AIMPSkinImage.Margins?
        let alignment: AIMPSkinTextAlign
        /// `TabsOffset` (l, t, r, b): the row of tabs set in from the control's edges, the first tab
        /// `left` in. FUi v2.1.2's library tabs start 170 px in, after the "Media Library" title over
        /// the same control (ad-repo/nullplayer#1055). Nil for an AIMP 3.0 skin, which places its
        /// tab itself (`AIMPSkinAIMP3`).
        var rowOffsets: AIMPSkinImage.Margins?
        /// Bound to the library's `DataSources`: its tabs are the sources, NullPlayer's library its
        /// local files (AIMP 5.40 names Soot's first tab "Local files").
        var listsSources = false
        /// `TabsOptions`' `Font`: an idle tab's caption, beside the lit one's `activeFont`.
        var idleFont: AIMPSkinFont?
        /// `TabsOptions`' `AutoSize`: a tab in a row grows for its caption (`tabWidth`), no wider than
        /// `AutoSizeMaxWidth`.
        var autoSizes = false
        var maxWidth: CGFloat?
        /// `TextOffsets`: an idle tab's caption set in, as `offsets` sets in the lit one's; nil for the same.
        var idleOffsets: AIMPSkinImage.Margins?
        /// `IndentBetweenTabs`: the gap between two tabs, an overlap where negative.
        var spacing: CGFloat = 0

        /// How far a playlist tab's caption is set in from its edges.
        func captionOffsets(lit: Bool) -> AIMPSkinImage.Margins? { lit ? offsets : idleOffsets ?? offsets }

        /// Where the row of tabs lies in `control`: set in by `rowOffsets`, which may reach above it
        /// (`2,-3,2,0`; the tabs are drawn within the control); nil when they leave no room.
        /// CYBERWAVE's column of tabs starts 65 px down (`17,65,0,0`), where AIMP 5.40's capture
        /// shows it.
        func row(in control: CGRect) -> CGRect? {
            guard let rowOffsets else { return control }
            let row = rowOffsets.inset(control)
            // The signed size: `CGRect.width` reads an inverted rect's as positive.
            return row.size.width > 0 && row.size.height > 0 ? row : nil
        }
    }
}

/// Where a line of text sits across its box: `Alignment` (`TextAlign` in `.acs3`) `taLeftJustify`,
/// `taCenter`, `taRightJustify`; nil for anything else, which reads from the left.
enum AIMPSkinTextAlign: Sendable {
    case left, center, right

    init?(_ value: String?) {
        switch value {
        case "taLeftJustify": self = .left
        case "taCenter": self = .center
        case "taRightJustify": self = .right
        default: return nil
        }
    }
}

/// A `SearchEdit`'s hint: the text AIMP shows in an empty box, in its `HintTextColor` and aligned as
/// its `TextAlign` says (nil reads from the left). The colour is as the skin writes it: a resource
/// (Bliss_AIO's `Skin.pfeSearch.HintTextColor`) is resolved where it is drawn.
struct AIMPSkinSearchHint: Equatable, Sendable {
    let color: AIMPSkinColor
    let alignment: AIMPSkinTextAlign
}

extension AIMPSkinControl {
    /// Whether the control shows the system clock: a link (or a provider it reads, through its
    /// inputs) reads `prvSystemTime`'s time or blink or a `%TC` template, or its display or running
    /// line template reads `%TC`, or a control nested in it does. A stopped skin wakes on each half
    /// second for one (`AIMPSkinRuntime.nextClockDue`).
    func showsClock(in index: AIMPSkinIndex) -> Bool {
        var visited: Set<String> = []
        let linked = bindings.links.contains { Self.linkReadsClock($0, in: index, visited: &visited) }
        let templated = Self.displayReadsClock(text.display) || (text.running.map(AIMPSkinTemplate.readsClock) ?? false)
        return linked || templated || controls.contains { $0.showsClock(in: index) }
    }

    /// A display's own template (a concatenation's or a number's included; their links are checked as
    /// the control's bindings).
    private static func displayReadsClock(_ display: Text.Display) -> Bool {
        switch display {
        case .none, .caption: return false
        case .template(let template), .file(let template), .concatenation(_, let template):
            return AIMPSkinTemplate.readsClock(template)
        case .number(_, let template):
            return template.map(AIMPSkinTemplate.readsClock) ?? false
        }
    }

    /// Whether a link's `TextFormat` reads the clock, or what it reads does.
    private static func linkReadsClock(_ link: AIMPSkinLink, in index: AIMPSkinIndex, visited: inout Set<String>) -> Bool {
        AIMPSkinTemplate.readsClock(link) || sourceReadsClock(link.read, in: index, visited: &visited)
    }

    /// Whether a pin reads the clock: `prvSystemTime`'s time or blink, or a provider that does
    /// (`providerReadsClock`).
    private static func sourceReadsClock(_ read: AIMPSkinSource, in index: AIMPSkinIndex, visited: inout Set<String>) -> Bool {
        switch read {
        case .player(.timeOfDay), .player(.clockFlash): return true
        case .concatenator(let name), .commutator(let name): return providerReadsClock(name, in: index, visited: &visited)
        default: return false
        }
    }

    /// Whether a provider's template or any of its inputs reads the clock. `visited` stops a cycle
    /// of providers reading one another.
    private static func providerReadsClock(_ name: String, in index: AIMPSkinIndex, visited: inout Set<String>) -> Bool {
        guard visited.insert(name).inserted, let provider = index.providers[name] else { return false }
        if let template = provider.template, AIMPSkinTemplate.readsClock(template) { return true }
        return provider.bindings.links.contains { linkReadsClock($0, in: index, visited: &visited) }
    }
}
