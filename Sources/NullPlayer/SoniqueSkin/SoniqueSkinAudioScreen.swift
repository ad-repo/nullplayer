import CoreGraphics
import Foundation

extension SoniqueSkinScene {
    /// Sonique's *audio enhancement* screen (screen 6), measured on k2, shockwave, metrobin, Trigun and
    /// BlueEyes (real Sonique, 2027-01-01): a title in a bracket, the equaliser's curve over one line per
    /// slider, its on/off box and a row for the presets. The title and the graph hang from the display's
    /// top-left, the box and the row stand on its bottom. Cut to the display like every screen.
    ///
    /// Two things differ from Sonique's. The graph is dragged, where Sonique's only shows the sliders'
    /// curve: 42 of 535 corpus skins have no slider to drag. And its *spline tension* and *save* are left
    /// out: NullPlayer's equaliser has neither.
    enum AudioScreen {
        typealias Rect = SoniqueSkinRegion.Rect

        enum Item: Hashable, CaseIterable { case enabled, presets, reset, presetName, previousPreset, nextPreset }

        // From the display's top-left.
        static let title = SoniqueSkinText(string: "audio enhancement:", x: 45, baseline: 11, size: 15, colour: .systemColor2,
                                           spacing: -1, font: "Tahoma-Bold")
        /// The lines run its whole height, the first on its left edge and the last on its right, `pitch`
        /// apart. Sonique puts its left at 25 (k2, BlueEyes) to 34 (shockwave, metrobin) by the display.
        static let graph = Rect(left: 25, top: 30, right: 25 + 19 * pitch, bottom: 130)
        static let pitch = 13
        /// How far outside the graph a press still takes the nearest line.
        static let graphReach = 6

        // From the display's bottom-left.
        static let box = Rect(left: 26, top: -69, right: 34, bottom: -61)
        static let enabledLabel = label("equalizer enabled", x: 37, baseline: -63)
        static let rowBaseline = -17
        /// Where Sonique's row reads *load save reset*.
        static let rowLabels = [label("presets", x: 32, baseline: rowBaseline), label("reset", x: 82, baseline: rowBaseline)]
        static let presetName = SoniqueSkinText(string: "", x: 122, baseline: -18, size: 9, colour: .systemColor1, spacing: 0.5)
        /// The tab the row sits in, and the preset's name's place on it.
        static let tab = Rect(left: 26, top: -31, right: 226, bottom: -13)
        static let tabRadius: CGFloat = 6, tabEdge = 3, tabLine = 2
        static let nameSlot = Rect(left: 118, top: -28, right: 195, bottom: -15)
        /// The arrows' heights and, per arrow, its point and its back.
        static let arrowTop = -26, arrowBottom = -18
        static let arrows = [(point: 201, back: 209), (point: 219, back: 211)]

        /// What each item's press hits, from the display's bottom-left.
        static let hits: [(item: Item, rect: Rect)] = [
            (.enabled, Rect(left: 23, top: -73, right: 132, bottom: -58)),
            (.presets, Rect(left: 29, top: -28, right: 77, bottom: -14)),
            (.reset, Rect(left: 79, top: -28, right: 114, bottom: -14)),
            (.presetName, nameSlot),
            (.previousPreset, Rect(left: 198, top: -28, right: 210, bottom: -14)),
            (.nextPreset, Rect(left: 210, top: -28, right: 223, bottom: -14)),
        ]

        private static func label(_ string: String, x: Int, baseline: Int) -> SoniqueSkinText {
            SoniqueSkinText(string: string, x: x, baseline: baseline, size: 9, colour: .systemColor3, spacing: 0.25)
        }
    }

    /// The display while the navigator shows the audio enhancement screen, nil otherwise.
    var audioScreenDisplay: SoniqueSkinRegion? {
        guard state.mode == .navigator, state.navScreen == .audio else { return nil }
        return skin.display
    }

    /// What each of the screen's items hits, in skin pixels; none off the screen.
    var audioScreenHits: [(item: AudioScreen.Item, rect: SoniqueSkinRegion.Rect)] {
        guard let display = audioScreenDisplay?.bounds else { return [] }
        return AudioScreen.hits.map { ($0.item, $0.rect.offset(display.left, display.bottom)) }
    }

    /// Where a menu opened by one of a screen's items hangs from: the item, in skin pixels.
    func screenItemRect(_ control: SoniqueSkinControl) -> SoniqueSkinRegion.Rect? {
        switch control {
        case .menu(let item): return menuEntries.first { $0.item == item }?.hit
        case .audio(let item): return audioScreenHits.first { $0.item == item }?.rect
        default: return nil
        }
    }

    /// The equaliser's graph in skin pixels, nil off the screen.
    var equalizerGraph: SoniqueSkinRegion.Rect? {
        audioScreenDisplay.map { AudioScreen.graph.offset($0.bounds.left, $0.bounds.top) }
    }

    /// The screen's item at a skin pixel, or the curve's point there. None outside the display, which the
    /// screen is cut to: some displays are narrower than it, or not a rectangle (BlueEyes), and the buttons
    /// and blank console there keep their clicks.
    func audioScreenControl(_ x: Int, _ y: Int) -> SoniqueSkinControl? {
        guard audioScreenDisplay?.contains(x, y) == true else { return nil }
        if let item = audioScreenHits.first(where: { $0.rect.contains(x, y) })?.item { return .audio(item) }
        return equalizerPoint(x, y).map(SoniqueSkinControl.eqPoint)
    }

    /// The slider whose line is nearest a press on the graph, or within `graphReach` of it.
    private func equalizerPoint(_ x: Int, _ y: Int) -> Int? {
        guard let graph = equalizerGraph else { return nil }
        let reach = AudioScreen.graphReach, pitch = AudioScreen.pitch
        guard (graph.left - reach...graph.right + reach).contains(x), (graph.top - reach...graph.bottom + reach).contains(y) else {
            return nil
        }
        return min(Self.eqSliders - 1, max(0, (x - graph.left + pitch / 2) / pitch))
    }

    /// The value, 0–1 and past either end, that puts an EQ control at `y`: a drawer slider's handle centred
    /// on it, or the graph's curve through it. Nil for a control that is neither.
    func equalizerValue(_ control: SoniqueSkinControl, atY y: Int) -> Double? {
        switch control {
        case .eqSlider(let index):
            let track = eqSliderTrack(index), handle = skin.settings.drawerSliders.handleHeight
            return 1 - Double(y - track.top - handle / 2) / Double(max(1, track.bottom - track.top - handle))
        case .eqPoint:
            return equalizerGraph.map { 1 - Double(y - $0.top) / Double($0.bottom - $0.top) }
        default:
            return nil
        }
    }

    /// The equaliser's curve over the graph: through every slider's value, level at each peak and dip, so
    /// it never passes the value it turns at (Sonique's touches the graph's edge at a full slider).
    func equalizerCurve(in graph: SoniqueSkinRegion.Rect) -> CGPath {
        let points = state.host.eq.enumerated().map { index, value in
            CGPoint(x: CGFloat(graph.left + index * AudioScreen.pitch) + 0.5,
                    y: CGFloat(graph.top) + 0.5 + CGFloat(graph.bottom - graph.top) * CGFloat(1 - min(1, max(0, value))))
        }
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        let steps = zip(points, points.dropFirst()).map { $1.y - $0.y }
        // A point's slope is the harmonic mean of the steps either side, or level where they turn.
        func slope(_ index: Int) -> CGFloat {
            guard index > 0, index < steps.count else { return steps.isEmpty ? 0 : steps[index == 0 ? 0 : steps.count - 1] }
            let before = steps[index - 1], after = steps[index]
            return before * after > 0 ? 2 * before * after / (before + after) : 0
        }
        for (index, end) in points.enumerated().dropFirst() {
            let start = points[index - 1], third = CGFloat(AudioScreen.pitch) / 3
            path.addCurve(to: end, control1: CGPoint(x: start.x + third, y: start.y + slope(index - 1) / 3),
                          control2: CGPoint(x: end.x - third, y: end.y - slope(index) / 3))
        }
        return path
    }
}
