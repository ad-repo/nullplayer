import CoreGraphics

/// An AIMP control's `class`, read once with what that class alone reads (`reference/layout.md` §
/// Controls). Classes are matched by name, some by prefix (`ScrollBar…`, `TextDisplay…`,
/// `Slider…`); a control bound to one of NullPlayer's lists is that list's whatever its class. One
/// the renderer has no drawing of its own for is a key: its picture's frame by state, a panel's
/// fill, a caption (`Key`).
enum AIMPControlClass: Sendable {
    case key(Key)
    /// `Slider`, `SliderHorizontal`, `SliderVertical`…, and `SeekBar`.
    case slider(Slider)
    /// `SliderMasked`: a filmstrip of positions (a knob's turn, a selector's positions).
    case selector
    /// `DigitsDisplay`, and `TimeDisplay`'s 13-frame strip.
    case digits(Digits)
    case time(Digits)
    /// `Gauge`: a bar or a filmstrip showing its `DisplayValue` (`Gauge`).
    case gauge(Gauge)
    case animator(Animator)
    /// `StateDisplay`: the frame its `State` names (Teac V-8BL 4K's counter drums).
    case stateDisplay
    case spectrum(Spectrum)
    /// `VisualDisplay`: AIMP's visualization screen, where NullPlayer draws the spectrum under the
    /// picture's `CoverFrame` (RealPlayer 11's gloss).
    case visualization(Spectrum, cover: Int?)
    case waveForm(Trace)
    /// `EqualizerDisplay`'s `ColorPreamp` and `ColorCurve`, ARGB, when not clear.
    case equalizer(preamp: UInt32?, curve: UInt32?)
    case coverArt(Cover)
    /// `BlurredGlass`: what is drawn under it, blurred by `BlurLevel`, inside its mask frame, tinted
    /// by its `Color`.
    case glass(blur: Double?, tint: AIMPSkinColor?)
    /// `WaveformDisplay`: the playing track's waveform, played part lit, a seek bar (M5's wave and
    /// half-wave progress bars).
    case waveform(background: AIMPSkinColor?, content: AIMPSkinColor?)
    /// `Rating`: five stars of its picture, `indent` px between them (`IndentBetweenFrames`, negative
    /// to overlap), fewer if they do not fit (`AIMPSkinPainter.ratingCells`); with no picture, a key's (`Key`).
    case rating(Key, indent: Int)
    /// `PageSelector`: a cell of its picture for each page of the tabbed group its `Action` names
    /// (`Pages`), the shown one lit; a click on a cell shows that page (M5's, Red Bias's, A4's and
    /// Soot's info-page dots).
    case pageSelector(group: String?)
    /// `SpectrogramDisplay`: the spectrum over the last seconds (`AIMPSkinSpectrogram`).
    case spectrogram(Spectrogram)
    /// NullPlayer's lists placed in the skin's frame, in the skin's colours and fonts: the playlist
    /// (`<control link="Playlist">`), the library's group tree and table (`"MLGroupingTree"`, `"MLTable"`).
    case playlist(AIMPSkinControl.Playlist)
    case libraryTree(AIMPSkinControl.Library)
    case libraryTable(AIMPSkinControl.Library)
    /// A scroll bar bound to the playlist, its `SkinThumb`, and an AIMP 3.0 bar's arrow keys.
    case playlistScrollBar(thumb: String?, arrows: ScrollArrowNames? = nil)
    /// A scroll bar bound to a scroll view's `ScrollBarVert` (M5's skin settings).
    case viewScrollBar(view: String, thumb: String?)
    /// A list's quick search box (a `SearchEdit` bound to a list's `QuickSearch`; `.acs3`'s
    /// `<control link="PlaylistSearch">`, and AIMP 3.0's `[QuickSearch]` box).
    /// `textAlign` is the box's `TextAlign` (nil reads from the left): only a left-aligned box moves its text past its margin.
    /// `color` is its `Color`, filled only where its picture is empty (Equinox's, Koyna RN's, and an AIMP 3 box's).
    case search(AIMPSkinList, hint: AIMPSkinSearchHint? = nil, textAlign: AIMPSkinTextAlign? = nil, color: AIMPSkinColor? = nil)
    /// AIMP 4's `TabControl` over a playlist or library manager (over anything else it is a key),
    /// and `PlaylistTabs`.
    case tabControl(AIMPSkinControl.Tabs, manager: String)
    /// A `TabControl` whose `Action` is a tabbed group's `Pages`: a tab per page, captioned by its
    /// `DisplayName`, the shown one lit; a click on a tab shows its page (Bliss_AIO's main tabs).
    case pageTabs(AIMPSkinControl.Tabs, group: String)
    case playlistTabs(AIMPSkinControl.Tabs)
    /// `PlaylistBox`, the playlist chooser: `.acs3`'s one-value `Font`, and `TextAlign` centred.
    case playlistBox(font: AIMPSkinFont?, centred: Bool)

    /// A `Gauge` (AIMP 3.0's `ClassLevelGauge` and Mini Player meters too): how it shows its
    /// `DisplayValue` (0–100), and the reaction speeds the window eases it at.
    struct Gauge: Sendable {
        /// The edge a bar is lit from: the left (`gkHorizontal`, 0, the default), the right
        /// (`gkHorizontalI`, 1) or the bottom (`gkVertical`, 2).
        enum Edge: Sendable, Equatable { case left, right, bottom }

        /// Its `Kind` (AIMP 3.0's `Style`; AIMP's conversions write the number). A bar draws frame 0
        /// whole and reveals frame 1, its lit twin, up to the value, never squeezed (a one-frame
        /// picture is the lit bar alone). `gkSequence` (3) is a filmstrip, a frame per position (VU
        /// needles). AIMP 5.40 playing music: A simple series' two horizontal meters, 220V AIO's
        /// vertical pair.
        enum Look: Sendable, Equatable {
            case bar(Edge)
            case sequence

            init(kind: String?) {
                switch kind {
                case "gkHorizontalI", "1": self = .bar(.right)
                case "gkVertical", "2": self = .bar(.bottom)
                case "gkSequence", "3": self = .sequence
                default: self = .bar(.left)
                }
            }
        }

        let look: Look
        /// `ReactionSpeedLevelUp`/`Down` when both are above zero; else nil, and the gauge shows its
        /// value as it is.
        let reaction: (up: Double, down: Double)?

        init(kind: String?, up: Double, down: Double) {
            look = Look(kind: kind)
            reaction = up > 0 && down > 0 ? (up, down) : nil
        }
    }

    /// What a control the renderer draws as its picture is: a key with hot, pressed and disabled
    /// frames (`Button`; `Switch` with a run of them per state), a display of text, or any other.
    struct Key: Sendable {
        enum Role: Sendable, Equatable { case button, `switch`, textDisplay, runningLine, picture }
        let role: Role
        /// A `Panel`'s `Color`, which fills it under its picture (Unsquareable's light theme).
        let fill: AIMPSkinColor?
        /// `Frame`: a fixed picture (an AIMP 3.0 skin's lit playlist tab); `FramesPerState`, as declared.
        let fixedFrame: Int
        let framesPerState: Int?
        /// A `Panel`'s `CoverFrame`, drawn over it and the controls it holds where it is not the
        /// frame shown (`AIMPSkinLayout.Control.cover`): the Onkyo M-504's VU dial, its markings
        /// clear over the backlight panel under it (AIMP 5.40). An AIMP 3.0 running line's is its
        /// second frame, over its text.
        let coverFrame: Int?

        /// Keys have normal, hot, pressed and disabled frames.
        var isKey: Bool { role == .button || role == .switch }
        /// Draws its caption or bound text over its picture.
        var showsText: Bool { role == .button || role == .textDisplay || role == .runningLine }
    }

    struct Slider: Sendable {
        let isSeek: Bool
        /// Turned upright: `SliderVertical`, or `Orientation` oVertical (Kenwood KX-4520's EQ).
        let isVertical: Bool
        /// `SkinThumb`.
        let thumb: String?
        /// A seek bar's `ColorProgress` and `Color`, which it draws a track's waveform in (M5).
        let progressColor: AIMPSkinColor?
        let color: AIMPSkinColor?
    }

    /// `Digits` and `IndentBetweenDigits` of a digit strip.
    struct Digits: Sendable {
        let places: Int?
        let indent: Int

        /// `indent` held to ±4,096 px, as the spectrum's is: past a screen's width no gap means more,
        /// and the painter's column arithmetic must stay inside `Int`.
        init(places: Int?, indent: Int) {
            self.places = places
            self.indent = min(max(indent, -4_096), 4_096)
        }
    }

    /// An animator's `AnimationInterval` and `AnimationReversed`, as written.
    struct Animator: Sendable {
        let interval: Double?
        let reversed: Bool
    }

    /// A spectrum's `ColumnsCount` and `ColumnsIndent`, its bars' `Color`, and the lit display it
    /// reveals (`PeakColumns`, in `PeakColumnsSegmentation`-px steps). `hangs`: the bars hang from
    /// the top, the lit picture as it is stored (an AIMP 3 `Orientation=1` spectrum). `peakColor`: each
    /// column's peak line is drawn over its bar in it; nil draws none (the parser decides the default).
    /// `peakLimits`: a `PeakLimits` picture, the peak marker drawn in place of the line (7themes, A133).
    struct Spectrum: Sendable {
        let columns: Int
        let indent: CGFloat
        let color: AIMPSkinColor?
        let peakColumns: String?
        let peakSegment: CGFloat
        let hangs: Bool
        let peakColor: AIMPSkinColor?
        let peakLimits: String?
        let source: Source
        /// The picture lit in place of `peakColumns` where that one draws nothing (`lit`).
        let blankFallback: String?

        /// The picture the bars reveal: `peakColumns`, unless it draws nothing and `blankFallback` names
        /// one. aero_style's `SkinHitTestMask=1` `Spectrum` is all key colour, and AIMP draws its bars
        /// from `SpectrumPeaks` (its catalogue screenshot). Asked as the bars are drawn, so the picture
        /// decodes then, not as the skin loads.
        func lit(_ image: (String?) -> AIMPSkinImage?) -> AIMPSkinImage? {
            guard let own = image(peakColumns), own.firstFrameDrawsNothing, let fallback = image(blankFallback) else { return image(peakColumns) }
            return fallback
        }

        /// The bands a spectrum draws: the mono mix, or one channel alone (`SpectrumDisplay`'s `Source`:
        /// 7themes puts `ssLeft` on one display and `ssRight` on the other). Anything else is the mix.
        enum Source: Sendable, Equatable {
            case mix, left, right

            init(_ value: String?) {
                switch value {
                case "ssLeft": self = .left
                case "ssRight": self = .right
                default: self = .mix
                }
            }
        }

        /// Whether a skin's `DisablePeaks` turns the peak lines off: AIMP's text keys write `1`, its XML layouts
        /// `True` (Albedo, AimpPotPlayer v3.00: no peak line in AIMP 5.40's capture, A133).
        /// `1` as an integer, as it always parsed (`01` too; ` 1` is not), and `true` in any case.
        static func peaksDisabled(_ value: String?) -> Bool {
            Int(value ?? "") == 1 || value?.lowercased() == "true"
        }

        /// `columns` held to 1…4,096 and `indent` to 0…4,096 px: past 4,096 columns no screen shows
        /// another bar, and each is drawn every frame.
        init(columns: Int, indent: CGFloat, color: AIMPSkinColor?, peakColumns: String?, peakSegment: CGFloat, hangs: Bool = false,
             peakColor: AIMPSkinColor? = nil, peakLimits: String? = nil, source: Source = .mix, blankFallback: String? = nil) {
            self.columns = min(max(1, columns), 4_096)
            self.indent = min(max(0, indent), 4_096)
            (self.color, self.peakColumns, self.peakSegment) = (color, peakColumns, peakSegment)
            self.hangs = hangs
            self.peakColor = peakColor
            self.peakLimits = peakLimits
            self.source = source
            self.blankFallback = blankFallback
        }
    }

    /// An oscilloscope's trace colour (`ColorContent`, a Delphi colour) and channel (`Source`).
    struct Trace: Sendable {
        let color: UInt32?
        let channel: String?
    }

    struct Spectrogram: Sendable {
        let background: AIMPSkinColor?
        let content: AIMPSkinColor?
    }

    /// A cover display's `CoverFrame` laid over it (RealPlayer 11's gloss) and `BlurLevel` (Soot's
    /// backdrop); its mask is the control's `maskFrame` (SL-1200's round label).
    struct Cover: Sendable {
        var coverFrame: Int?
        let blur: Double?
        /// `MaskMode` 1 (`tmmApplyToContent`): the mask frame only shapes the artwork, and frame 0
        /// (the "no cover" picture) is not drawn over it: Web Player's CD case and GOM Audio's
        /// placeholder are gone once a cover shows in AIMP 5.40. 0 (`tmmApplyToAll`, the default)
        /// draws frame 0 over it (SL-1200's label ring).
        var maskOnly = false

        /// A cover naming neither its cover nor its mask frame, read as AIMP 5.40's own `.acs5`
        /// conversion of an `.acs3` skin writes it (`CoverFrame` 2, `MaskFrame` 3, `MaskMode` 1), for
        /// the frames the picture has: a frame past its last would draw that last one.
        func aimp3Defaults(frames: Int, mask: Int?) -> (cover: Self, mask: Int?) {
            guard coverFrame == nil, mask == nil else { return (self, mask) }
            var cover = self
            if frames > 2 { cover.coverFrame = 2 }
            guard frames > 3 else { return (cover, nil) }
            cover.maskOnly = true
            return (cover, 3)
        }
    }

    /// Whether it draws the playlists as tabs.
    var drawsPlaylistTabs: Bool {
        switch self {
        case .playlistTabs, .tabControl(_, manager: "prvPlaylistManager"): true
        default: false
        }
    }

    /// A key, or a control drawn as one.
    var key: Key? {
        switch self {
        case .key(let key), .rating(let key, _): return key
        default: return nil
        }
    }
}

extension AIMPControlClass {
    /// An AIMP 3.0 playlist scroll bar's arrow keys, by picture name: `top` is drawn at the bar's top,
    /// `foot` at its foot, the track between. AIMP 5.40 draws aero_style's `PlaylistScroll_down` (its ▲)
    /// at the top and `PlaylistScroll_up` (▼) at the foot, and Light WMP12 Aero's pictures are named
    /// the same way round, so `top` is the `_down` picture.
    struct ScrollArrowNames: Equatable, Sendable {
        let top: String
        let foot: String

        static let aimp3 = ScrollArrowNames(top: "PlaylistScroll_down", foot: "PlaylistScroll_up")
        /// The pictures' names as `AIMPSkin` files them (lowercased).
        var pictures: [String] { [top.lowercased(), foot.lowercased()] }
        /// The states an arrow picture holds where its skin does not say: four side by side (normal,
        /// hot, pressed, disabled). aero_style's 70x17 `PlaylistScroll_up`, its section empty, shows one
        /// 17-px arrow in AIMP 5.40; the `ASEIMG32` arrows of the Aero skins beside it store four frames
        /// across, and AIMP 2's Eternal v1.0 draws the first of its 36-px strip's four.
        static let frames = 4
    }
}
