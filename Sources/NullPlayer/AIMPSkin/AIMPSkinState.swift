import Foundation

/// The state a skin keeps for itself, apart from the player's, in three parts by how often it moves:
/// what keys, scripts and bindings set (`script`), what moves every frame (`animation`), and where
/// the skin's own lists stand (`lists`). It starts empty: every group on its first page, every
/// counter at its default.
///
/// What is set on one of the skin's objects (a control, an item, a form or a provider: anything a
/// script's `FindObject` finds) is one typed record, by the object's name: `script[name]` is an
/// `Object`, `animation[name]` a `Motion`.
struct AIMPSkinState: Equatable, Sendable {
    var script = Script()
    var animation = Animation()
    var lists = Lists()

    /// Whether going from `old` to this can change which parts of a form show: anything but the
    /// animation (a page turned, an item shown, a quick search typed). The window measures its
    /// content again only then. A list scrolled or its selection changed moves no part: what a
    /// binding reads of the lists (`Playlist.Scrolling`) follows the search and the rows in view, not
    /// the top row or the selection, and measuring on every scroll step recomputed the window's
    /// outline, glass and shadow each time (Gilly Matt&Glossy's playlist scrolled at a few frames a
    /// second).
    func layoutMoved(from old: AIMPSkinState) -> Bool { script != old.script || lists.shapesLayout != old.lists.shapesLayout }

    /// What keys, bindings and scripts set: each object's `Object`, and what belongs to no one object.
    struct Script: Equatable, Sendable {
        var objects = Records<Object>()
        /// Resource aliases a script repointed (`Skin.BodyFace_` → `Skin.BodyFace_7`).
        var resourceLinks: [String: String] = [:]
        /// What the visualization screen shows (`acVisualNext` / `acVisualPrev` step it).
        var visualMode = AIMPVisualMode.off
        /// What scripts stored with `ConfigSet`.
        var config: [String: String] = [:]
        /// The skin's variables a script has written (`AIMPSkinIndex.variables`), by lowercased name.
        var variables: [String: String] = [:]

        subscript(name: String) -> Object {
            get { objects[name] }
            set { objects[name] = newValue }
        }

        /// Items AIMP hid as the last layout found their parent smaller than their
        /// `AutoHideParentSizeThreshold` (or too small to hold them): bindings read them hidden
        /// (Soot's size triggers).
        var autoHidden: Set<String> {
            get { objects.names { $0.autoHidden } }
            set {
                for name in autoHidden.subtracting(newValue) { self[name].autoHidden = false }
                for name in newValue { self[name].autoHidden = true }
            }
        }

        /// Items and controls a script moved into another item (`Parent :=`), with the item each is in now.
        var parents: [String: String] { objects.values { $0.parent } }

        /// The sizes, margins, alignment and auto-hide threshold a script set on items, by name
        /// (`AIMPSkinItem.Layout.isLayoutPath`): what a fixed window is measured again by
        /// (`AIMPSkinRenderer.scriptedNatural`), and what refits it when it changes.
        var layouts: [String: [String: String]] {
            objects.values { object in
                let set = object.properties.filter { AIMPSkinItem.Layout.isLayoutPath($0.key) }
                return set.isEmpty ? nil : set
            }
        }
    }

    /// What keys, bindings and scripts set on one object. Nil (empty) is what the skin wrote.
    struct Object: AIMPSkinStateRecord {
        /// The page a tabbed group was turned to (Vega MP-120's tape-type keys step it), over its
        /// `ActivePage` binding (`AIMPSkinState.turn`).
        var activePage: Int?
        /// What turns it otherwise as last seen while it was turned: its `ActivePage` binding's page,
        /// else its pages shown by their own bindings (`AIMPSkinState.Held.page`, `handBack`).
        var pageGate: Int?
        /// A counter's position.
        var counter: Int?
        /// Shown or hidden (`FindObject(name).Set('Visible', …)`, a key bound to `Visible`).
        var visible: Bool?
        /// Hidden by `AutoHide` (`Script.autoHidden`).
        var autoHidden = false
        /// How far a scroll view is scrolled down, in skin pixels.
        var scrollTop: Double?
        /// Other properties a script set on a control or item, by dotted path (`Playlist.Set('Resources.BackgroundColor', …)`:
        /// Unsquareable's light theme), drawn over what the skin wrote (`AIMPNode.overriding`).
        var properties: [String: String] = [:]
        /// A text provider's `Expression` (Soot's `SetCustomLabels` labels its options so).
        var expression: String?
        /// A form docked or undocked (`AIMPSkinDockSites`).
        var docked: Bool?
        /// The item it was moved into (`Parent :=`).
        var parent: String?
        /// A timer switched on or off (`Set('Enabled', …)`) or retimed (`Set('Interval', …)`), and its
        /// `Accessibility` binding value as last seen, so a change hands the timer back to the binding.
        var timerEnabled: Bool?
        var timerInterval: Double?
        var timerGate: Double?
        /// Its `Visibility` bindings' value as last seen while a script had set it shown or hidden: a
        /// change hands it back to the bindings (`AIMPSkinState.handBack`).
        var visibleGate: Double?
        /// Margins it was moved to (`PlaceInfo.Margins.Left`…: 0 left, 1 top, 2 right, 3 bottom), and
        /// text a display was given (`Template`): the reel decks' position preview follows the pointer.
        var margins: [Int: Double] = [:]
        /// The size a control was given (`PlaceInfo.Size.Width`, `Height`: 0 width, 1 height): Soot's
        /// tree-pane footer grows to its toggles and info as they show.
        var sizes: [Int: Double] = [:]
        var text: String?
    }

    /// What moves every frame while the skin plays, each object's `Motion`. None of it moves a form's layout.
    struct Animation: Equatable, Sendable {
        var objects = Records<Motion>()

        subscript(name: String) -> Motion {
            get { objects[name] }
            set { objects[name] = newValue }
        }
    }

    /// Where one object's animation stands: a timer, an animator or lamp, the inputs a script last ran on.
    struct Motion: AIMPSkinStateRecord {
        /// When a `LogicalOperatorTimer` last fired, on the window's clock.
        var timerFired: Double?
        /// The inputs a script last ran on (`AIMPSkinScript.Engine.settle`, `AIMPSkinDataflow.inputs`).
        var scriptInputs: [AIMPSkinDataflow.Trigger]?
        /// The inputs a `CurrentValue`-bound counter's push was first seen on as the skin loaded, before any run of it:
        /// a baseline, not a run, so the first run still sets the counter up (`AIMPSkinScript.Engine.settle`).
        var setupBaseline: [AIMPSkinDataflow.Trigger]?
        /// An animator that keeps its own frame: one a script set (`Set('FrameIndex', 0)`: a speaker's
        /// visualization handler kicks its cone) or one that stops itself (`Accessibility` on its own
        /// `AnimationFrameIndex`), and when it last stepped; a `StateDisplay`'s `State` a script set.
        var frame: Int?
        var stepped: Double?
        /// Faded by a script (`Set('BlendingModeOpacity', 0–255)`: the color-music lamps).
        var opacity: Double?
    }

    /// One record per object name. An object with nothing set has none, so two states that set the
    /// same things are equal however they got there.
    struct Records<Record: AIMPSkinStateRecord>: Equatable, Sendable {
        private(set) var byName: [String: Record] = [:]

        subscript(name: String) -> Record {
            get { byName[name] ?? Record() }
            set { byName[name] = newValue == Record() ? nil : newValue }
        }

        /// The objects whose record says `test`.
        func names(_ test: (Record) -> Bool) -> Set<String> { Set(byName.filter { test($0.value) }.keys) }

        /// One part of each record, by name, where it is set.
        func values<Value>(_ part: (Record) -> Value?) -> [String: Value] { byName.compactMapValues(part) }
    }

    /// The playlist tab the row of them starts at, and the one lit when the user left it there, by ID, nil
    /// for the queue's own: another lit since ends it (`AIMPSkinRuntime.update(player:)`).
    struct PlaylistTabsPlace: Equatable, Sendable {
        let first: String?
        let lit: String?

        /// Which of `tabs` the row starts at; nil when that tab is gone.
        func top(in tabs: [AIMPSkinPlayerSnapshot.PlaylistTab]) -> Int? { tabs.firstIndex { $0.id == first } }
    }

    /// Where the skin's own playlist stands: scrolled, chosen, searched. Its library lists are
    /// NullPlayer's library browser, which keeps its own.
    struct Lists: Equatable, Sendable {
        /// The skin's own playlist: the track at the top of the view, the rows selected, and the row a
        /// Shift-click extends the selection from.
        var playlistTop = 0
        var playlistSelection: Set<Int> = []
        var playlistAnchor: Int?
        /// The row the keys move from: the last one clicked or reached by a key (`move`).
        var playlistFocus: Int?
        /// Where the user left the playlist tabs, by a scroll or a double click on one; nil shows the lit one.
        var playlistTabs: PlaylistTabsPlace?
        /// The skin playlist's quick search: only rows holding every word of it show.
        var playlistSearch = ""
        /// The list whose quick search the window is typing into (only "Playlist" takes one); its box
        /// then leaves the text to the field.
        var searchEditing: AIMPSkinList?

        /// What of the lists can change which parts of a form show (`layoutMoved`): the quick search
        /// (the rows it leaves decide whether the playlist scrolls) and the box being typed into.
        var shapesLayout: LayoutPart { LayoutPart(search: playlistSearch, editing: searchEditing) }
        struct LayoutPart: Equatable { let search: String; let editing: AIMPSkinList? }

        /// Whether the skin's playlist has the keyboard, as AIMP 5.40 lights a selected row
        /// (`…Focused`): its window is the key one and its quick search is not typed into.
        func playlistHasKeyboard(windowIsKey: Bool) -> Bool { windowIsKey && searchEditing == nil }

        /// The quick search of `list`; the library's lists keep none.
        func search(_ list: AIMPSkinList) -> String { list == .playlist ? playlistSearch : "" }

        /// Whether `list`'s quick search box is being typed into.
        func isEditing(_ list: AIMPSkinList) -> Bool { searchEditing == list }

        /// The search becomes `text`, leaving rows `shown` (`AIMPSkinHostState.playlistIndices`): a
        /// chosen row the search hides is no longer chosen; the chosen rows it shows stay chosen.
        mutating func setSearch(_ list: AIMPSkinList, _ text: String, shown: [Int]) {
            guard list == .playlist else { return }
            playlistSearch = text
            playlistTop = 0
            let kept = Set(shown)
            playlistSelection.formIntersection(kept)
            if let anchor = playlistAnchor, !kept.contains(anchor) { playlistAnchor = nil }
            if let focus = playlistFocus, !kept.contains(focus) { playlistFocus = nil }
        }

        /// A click on playlist row `row` (nil: none): it alone is selected; `extending` selects from
        /// the anchor to it, along `shown` (the rows a quick search leaves, in their order) when
        /// given, so a hidden row is not taken; `toggling` adds or takes it out. As NullPlayer's
        /// other playlists select.
        mutating func select(_ row: Int?, extending: Bool = false, toggling: Bool = false, shown: [Int]? = nil) {
            guard let row else {
                playlistSelection = []
                playlistAnchor = nil
                playlistFocus = nil
                return
            }
            playlistFocus = row
            if extending, let anchor = playlistAnchor {
                if let shown, let from = shown.firstIndex(of: anchor), let to = shown.firstIndex(of: row) {
                    playlistSelection = Set(shown[min(from, to)...max(from, to)])
                } else {
                    playlistSelection = Set(min(anchor, row)...max(anchor, row))
                }
                return
            }
            if toggling {
                if playlistSelection.remove(row) == nil { playlistSelection.insert(row) }
            } else {
                playlistSelection = [row]
            }
            playlistAnchor = row
        }

        /// Where a playlist key takes the selection: `by` rows down (negative: up; Page Down and Page
        /// Up are a page of rows), or to the first or last row.
        enum Move: Equatable, Sendable {
            case by(Int)
            case first
            case last
        }

        /// A playlist key (`AIMPSkinMainView.playlistMove`): the selection moves along `shown` (the
        /// rows the quick search leaves, in their order) from the focused row, or with none from the
        /// selection's edge that way; `extending` (Shift) selects from the anchor to where it lands.
        /// With nothing selected a step lands on the top row in view. The list then scrolls the
        /// least that shows the row, `visible` whole rows fitting. As AIMP 5.40's playlist moves.
        mutating func move(_ move: Move, extending: Bool = false, shown: [Int], visible: Int) {
            guard !shown.isEmpty else { return }
            let last = shown.count - 1
            let target: Int
            switch move {
            case .first: target = 0
            case .last: target = last
            case .by(let step):
                let positions = playlistSelection.compactMap { shown.firstIndex(of: $0) }
                if let focus = playlistFocus, playlistSelection.contains(focus), let at = shown.firstIndex(of: focus) {
                    target = at + step
                } else if let edge = step < 0 ? positions.min() : positions.max() {
                    target = edge + step
                } else {
                    target = min(max(0, playlistTop), last)
                }
            }
            reveal(min(max(0, target), last), extending: extending, shown: shown, visible: visible)
        }

        /// Selects the row at `at` in `shown` and scrolls the least that shows it.
        mutating func reveal(_ at: Int, extending: Bool = false, shown: [Int], visible: Int) {
            select(shown[at], extending: extending, shown: shown)
            playlistTop = PlayingRowPlacement.edge.firstRow(showing: at, visibleRows: max(1, visible),
                                                            firstRow: playlistTop, rowCount: shown.count)
        }
    }
}

extension AIMPSkinState {
    /// The row spacing a skin's script gave its library table (`Style.RowContentOffsets.Top` and
    /// `Bottom` on `MLTable`: the Zigar-style decks' row-spacing key), each held to 0–64 pixels; nil
    /// unless the script set both.
    var libraryRowOffsets: (top: Double, bottom: Double)? {
        let properties = script[AIMPSkinList.libraryTable.rawValue].properties
        let offset = { (side: String) in properties["Style.RowContentOffsets.\(side)"].flatMap(Double.init).map { min(max($0, 0), 64) } }
        guard let top = offset("Top"), let bottom = offset("Bottom") else { return nil }
        return (top, bottom)
    }
}

/// One object's record in `AIMPSkinState`: empty as made, and empty when nothing is set.
protocol AIMPSkinStateRecord: Equatable, Sendable {
    init()
}

/// What AIMP's visualization screen (`VisualDisplay`; AIMP 2's `MultiDisplay`) shows. AIMP steps
/// through its built-in visualizations with `acVisualNext` / `acVisualPrev` (AIMP 2's VisPrev and
/// VisNext keys), and shows the skin's own picture when none runs. NullPlayer offers its spectrum, a
/// scope, analog VU meters (PeppyMeter's), its visual effects (`effects`: Cava, vis_classic, ProjectM
/// and the rest, `SkinEffectSelection.aimp`, drawn over the display by `SkinEffectsSurfaceView`) and
/// none, in that order; the choice is kept per skin (`AIMPSkinStore`).
enum AIMPVisualMode: String, CaseIterable, Sendable {
    case spectrum, scope, vu, effects, off

    /// The cycle VisNext and VisPrev walk: each mode, with each of the `effects` effects where `.effects` is,
    /// between the VU meters and off.
    static func cycle(effects: Int) -> [AIMPVisualStop] {
        allCases.flatMap { mode in mode == .effects ? (0..<effects).map(AIMPVisualStop.effect) : [.mode(mode)] }
    }

    /// The mode `steps` along the modes, wrapping, an effects screen one mode. What a script's step walks.
    func stepped(by steps: Int) -> AIMPVisualMode {
        let all = Self.allCases
        let at = all.firstIndex(of: self) ?? 0
        return all[((at + steps) % all.count + all.count) % all.count]
    }

    /// The stop `steps` along the cycle from `stop`, wrapping; `stop` itself when it is not in the cycle.
    static func stepped(from stop: AIMPVisualStop, by steps: Int, effects: Int) -> AIMPVisualStop {
        let stops = cycle(effects: effects)
        guard let at = stops.firstIndex(of: stop) else { return stop }
        return stops[((at + steps) % stops.count + stops.count) % stops.count]
    }
}

/// One stop of the visualization screen's cycle: a mode, or an effect by its place in the catalogue.
enum AIMPVisualStop: Equatable, Sendable {
    case mode(AIMPVisualMode)
    case effect(Int)
}
