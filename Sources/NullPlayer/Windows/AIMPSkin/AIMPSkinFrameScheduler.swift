import AppKit

/// How an AIMP window's frames are drawn, and by what clock. A window draws off the main thread, on
/// the AIMP queue every AIMP window and the skin's scripts share, one frame at a time: requests made
/// while one is drawing wait as one, the latest, which also measures if any of them asked to. The
/// probe draws each frame as it asks for it, so what it measures and clicks is that frame, at a
/// clock it moves itself.
@MainActor
final class AIMPSkinFrameScheduler {
    enum Timing: Equatable {
        /// Off the main thread, at the media clock.
        case window
        /// At once, at `clock` where the probe sets one (the deck), else at the skin's tick's (its
        /// other windows).
        case probe(clock: Double?)
    }

    var timing = Timing.window

    /// The probe's clock; nil for the media clock, or the tick's.
    var probeClock: Double? {
        guard case .probe(let clock) = timing else { return nil }
        return clock
    }

    /// Now, by this window's clock.
    var now: Double { probeClock ?? CACurrentMediaTime() }

    /// How a frame is presented: the one seam where a sizing drag splits off from settling.
    enum Presentation: Sendable {
        case settle
        case dragStep
    }

    /// What a frame is drawn from: everything is a value, so it can be drawn off the main thread.
    struct RenderInput: Sendable {
        let skin: AIMPSkin
        let size: CGSize
        let form: String?
        let host: AIMPSkinHostState
        let state: AIMPSkinState
        let interaction: AIMPSkinInteraction
        /// Whether the window is the key one, for its playlist's selected rows (`AIMPSkinPainter.listFocus`).
        var windowIsKey = false
        /// Device pixels per skin pixel to draw at (`AIMPSkinRenderer.frame`).
        var scale: CGFloat = 1
        /// Also measure what the frame draws (its layout moved).
        var measures: Bool
        /// `.settle` for a frame the window settles to; `.dragStep` for a sizing drag's step, drawn in
        /// place on the main thread (`AIMPSkinMainView.render`).
        var presentation = Presentation.settle
        /// Whose frame it is: the view's skin as it asked (`AIMPSkinMainView.Generation`), so a
        /// frame of a skin since replaced, even by one of the same name, is not shown.
        let generation: AIMPSkinMainView.Generation

        /// Measured with what the pointer reveals revealed too (two more draws): a settle, so the
        /// window holds still as the pointer's reveals come and go. A drag's step measures its own
        /// drawing alone, as the window moves anyway.
        var measuresRevealed: Bool { presentation == .settle }
    }

    struct RenderOutput: Sendable {
        let generation: AIMPSkinMainView.Generation
        let frame: AIMPSkinFrame?
        /// The canvas size it was drawn at (`RenderInput.size`): a window shows only a frame drawn at
        /// the size it is settled for (`AIMPSkinMainView.show`).
        let size: CGSize
        /// Whether the input asked for a measure and a frame was drawn to measure.
        let measured: Bool
        /// The drawn part of the canvas when `measured` (nil: nothing is drawn).
        let drawnBounds: CGRect?
        /// What the window reads back off the frame, read here rather than on the main thread
        /// (`Feedback`); nil with no frame.
        let feedback: Feedback?
        /// What the draw and the measure took, in seconds (`AIMP_RESIZE_TRACE`). Always taken: three
        /// clock reads against a draw of milliseconds.
        let cost: (draw: Double, measure: Double)
        /// The colour links the frame was drawn under (`RenderInput.state`): a style read waits for
        /// a frame under the links the skin has now.
        let links: [String: String]
    }

    /// What a drawn frame tells its window for the next one: the rects of the items a skin shows or
    /// hides by the pointer (`AIMPSkinIndex.hoverSources`, for `IsActive`), the playlist's viewport,
    /// and its library lists' area, the union of every list in the colours of the largest
    /// (AIMP Modern v3.63's narrow white tree beside its wide blue table: the browser over both is
    /// mostly where the table was).
    struct Feedback: Sendable {
        let hoverRects: [String: CGRect]
        /// The rects of the items that run a handler as their size changes (`AIMPSkinIndex.resizeHandlers`).
        let resizeRects: [String: CGRect]
        let playlistViewport: AIMPSkinPlaylistViewport?
        let libraryArea: (rect: CGRect, colours: AIMPSkinControl.Library)?

        init(_ frame: AIMPSkinFrame, index: AIMPSkinIndex) {
            hoverRects = frame.namedRects.filter { index.hoverSources.contains($0.key) }
            resizeRects = frame.namedRects.filter { index.resizeHandlers[$0.key] != nil }
            var playlist: AIMPSkinPlaylistViewport?
            var area: (rect: CGRect, colours: AIMPSkinControl.Library)?
            // The largest target so far: its area, and its rect (`.zero` until one is seen, so the
            // sample below never reads a null rect; an area is only set once a target is).
            var largest: (area: CGFloat, rect: CGRect) = (-1, .zero)
            var listsArea: CGFloat = 0
            for target in frame.targets {
                switch target.kind {
                case .playlist(let shown) where playlist == nil: playlist = shown.viewport
                case .libraryArea(let colours):
                    let size = target.rect.width * target.rect.height
                    listsArea += size
                    let chosen = size > largest.area ? colours : area?.colours ?? colours
                    if size > largest.area { largest = (size, target.rect) }
                    area = (area.map { $0.rect.union(target.rect) } ?? target.rect, chosen)
                default: break
                }
            }
            // Lists apart, the union would cover what lies between them (Soot's wide deck: its tree
            // down the left, its table top right, its playlist under the table): the largest alone.
            if let union = area?.rect, union.width * union.height > listsArea * Self.listsApart {
                area = area.map { (largest.rect, $0.colours) }
            }
            playlistViewport = playlist
            libraryArea = area.map { Self.opaqueLibraryArea($0, frame: frame, sampleAt: largest.rect) }
        }

        /// How much more than the lists themselves their union may cover and still be one area: a
        /// narrow tree beside its table, with a gap or a header between, stays one.
        static let listsApart: CGFloat = 1.25

        /// A fill the skin names but leaves clear or translucent shows the pane behind the lists; the
        /// browser, which covers the union and the skin's keys inside it, wears the colour the frame
        /// shows at `sampleAt` (the largest list), when that is opaque. Otherwise `area` as it is.
        private static func opaqueLibraryArea(_ area: (rect: CGRect, colours: AIMPSkinControl.Library), frame: AIMPSkinFrame,
                                              sampleAt: CGRect) -> (rect: CGRect, colours: AIMPSkinControl.Library) {
            guard area.colours.sources.fill != nil, area.colours.fill.map({ $0 >> 24 < 0xFF }) ?? true,
                  let drawn = frame.colour(at: CGPoint(x: sampleAt.midX, y: sampleAt.midY)), drawn >> 24 == 0xFF
            else { return area }
            return (area.rect, area.colours.filled(as: drawn))
        }
    }

    /// The AIMP queue: every AIMP window's frames are drawn here, one at a time, and the skin's
    /// scripts run here too (`AIMPSkinScriptScheduler`), so a frame never draws while a tick's
    /// scripts are halfway through and the two never compete for a second thread. A thread with a
    /// deep stack (`AIMPSkinWorker`).
    static let queue = AIMPSkinWorker(name: "com.nullplayer.aimp", qos: .userInteractive)
    private var drawing = false
    /// What was asked while a frame drew: the latest input, measuring if any asked to, and where its
    /// frame goes.
    private var pending: (input: RenderInput, show: @MainActor (RenderOutput) -> Void)?

    /// Draws `input` and hands the frame to `show` on the main thread. Asked while a frame is drawing,
    /// it waits; the latest of those waiting draws next, and measures if any of them asked to.
    func draw(_ input: RenderInput, show: @escaping @MainActor (RenderOutput) -> Void) {
        guard timing == .window else { return show(Self.draw(input)) }
        guard !drawing else {
            var latest = input
            latest.measures = input.measures || pending?.input.measures == true
            pending = (latest, show)
            return
        }
        drawing = true
        Self.queue.async { [weak self] in
            let output = Self.draw(input)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // Still drawing while the frame is shown: a frame its showing asks for (a form's
                    // first measured content refitting it) waits as the latest, in place of an older
                    // one waiting, rather than drawing ahead of it and being covered by it.
                    show(output)
                    self.drawing = false
                    guard let next = self.pending else { return }
                    self.pending = nil
                    self.draw(next.input, show: next.show)
                }
            }
        }
    }

    /// Measures what a form's refit needs (`AIMPSkinSizing.measure`) on the AIMP queue, in order with
    /// the frames, and hands it to `done` on the main thread; the probe measures at once.
    func measure(_ refit: AIMPSkinSizing.Refit, done: @escaping @MainActor (AIMPSkinSizing.Measure) -> Void) {
        guard timing == .window else { return done(AIMPSkinSizing.measure(refit)) }
        Self.queue.async {
            let measure = AIMPSkinSizing.measure(refit)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { done(measure) }
            }
        }
    }

    nonisolated static func draw(_ input: RenderInput) -> RenderOutput {
        let start = CACurrentMediaTime()
        let frame = AIMPSkinRenderer.frame(input.skin, size: input.size, form: input.form, host: input.host,
                                           state: input.state, interaction: input.interaction, windowIsKey: input.windowIsKey, scale: input.scale)
        let drawn = CACurrentMediaTime()
        let feedback = frame.map { Feedback($0, index: input.skin.index) }
        var measured = false
        var drawnBounds: CGRect?
        if input.measures, let frame {
            measured = true
            drawnBounds = measuredBounds(of: frame, input: input, feedback: feedback)
        }
        return RenderOutput(generation: input.generation, frame: frame, size: input.size, measured: measured,
                            drawnBounds: drawnBounds, feedback: feedback, cost: (drawn - start, CACurrentMediaTime() - drawn),
                            links: input.state.script.resourceLinks)
    }

    /// The drawn part of `frame`'s canvas. A settle also takes what the pointer reveals: the frame
    /// drawn with everything a pointer reveals revealed, so the window holds still as it comes and
    /// goes; with the pointer outside the window too, so a panel shown only while the pointer is away
    /// (an `IsActive` gate's inverse) counts wherever the pointer is now. The window's hover rects
    /// with this frame's laid over them: a source this frame first draws (a page turned) counts, as on
    /// its first measured frame. A drag's step takes its own drawing alone.
    nonisolated private static func measuredBounds(of frame: AIMPSkinFrame, input: RenderInput, feedback: Feedback?) -> CGRect? {
        let hoverRects = input.host.feedback.hoverRects.merging(feedback?.hoverRects ?? [:]) { _, current in current }
        func revealed(_ pointer: AIMPSkinFrameFeedback.Pointer) -> AIMPSkinFrame? {
            var host = input.host
            host.feedback.pointer = pointer
            host.feedback.hoverRects = hoverRects
            return AIMPSkinRenderer.frame(input.skin, size: input.size, form: input.form, host: host, state: input.state,
                                          interaction: input.interaction, windowIsKey: input.windowIsKey, scale: input.scale)
        }
        var bounds = [frame.drawnBounds]
        if input.measuresRevealed, !hoverRects.isEmpty {
            bounds += [revealed(.anywhere)?.drawnBounds, revealed(.outside)?.drawnBounds]
        }
        return bounds.compactMap { $0 }.reduce(nil) { acc, next in acc.map { $0.union(next) } ?? next }
    }
}
