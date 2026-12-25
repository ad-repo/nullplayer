import CoreGraphics
import Foundation

extension AIMPSkinLayout {
    /// The click target `control` offers under `name`: one of `kind` over `rect`, as the one-element array a
    /// control's `targets` holds. The controls' own helpers all build theirs here.
    static func offer(_ control: AIMPSkinControl, _ name: String, _ kind: AIMPSkinTarget.Kind, rect: CGRect) -> [AIMPSkinTarget] {
        [AIMPSkinTarget(control: control.id, name: name, kind: kind, rect: rect)]
    }

    /// A form (or one item of it) laid out at `bounds`: the tree, whether its root is an item drawn
    /// with its own picture rather than the form itself, and what `AutoHide` hid.
    struct Tree {
        let root: Item
        let rootIsItem: Bool
        let autoHidden: Set<String>

        /// What a frame drawn from the tree offers the pointer and the window, read in the order the
        /// painter draws the controls: an item's rect, then its controls (each's targets, rect, hint
        /// and handlers, then those nested in it), then its items.
        var offers: Offers {
            var offers = Offers()
            offers.read(root, isItem: rootIsItem)
            return offers
        }
    }

    struct Offers {
        /// Topmost last, as drawn.
        var targets: [AIMPSkinTarget] = []
        var hints: [AIMPSkinFrame.Hint] = []
        var namedRects: [String: CGRect] = [:]
        var mouseHandlers: [AIMPSkinFrame.MouseHandlers] = []
        var gauges: [AIMPSkinControl.ID: AIMPSkinGauges.Gauge] = [:]
        var searchFont: AIMPSkinFont?
        /// The visualization displays' rects, as far as they draw (`AIMPSkinMainView+Effects`).
        var visualizations: [CGRect] = []

        fileprivate mutating func read(_ placed: Item, isItem: Bool) {
            if isItem, let name = placed.item.name { namedRects[name] = placed.visible ?? placed.rect }
            // A scroll view takes the wheel under all it holds; what it holds takes clicks only where
            // it is in sight.
            let visible = placed.item.name == nil ? nil : placed.visible
            // A dock site keeps what it holds inside it, as the painter clips it there.
            let clip = visible ?? (placed.item.isDockSite ? placed.rect : nil)
            if let visible, let name = placed.item.name {
                targets.append(AIMPSkinTarget(control: .init(value: Int.min + targets.count), name: name,
                                              kind: .viewScroll(view: name, maxTop: placed.maxTop, thumb: 0), rect: visible))
            }
            let first = targets.count, firstHint = hints.count, firstHandlers = mouseHandlers.count, firstVisualization = visualizations.count
            placed.controls.forEach { read($0) }
            placed.items.forEach { read($0, isItem: true) }
            guard let clip else { return }
            // Within a scroll view inside another, a target keeps the inner one's clip as well; so do
            // the tooltips and pointer handlers of what it holds.
            targets.replaceSubrange(first..., with: Self.clipped(Array(targets[first...]), to: clip))
            hints.replaceSubrange(firstHint..., with: hints[firstHint...].compactMap { hint in
                let shown = hint.rect.intersection(clip)
                return shown.isNull || shown.isEmpty ? nil : AIMPSkinFrame.Hint(rect: shown, text: hint.text, control: hint.control)
            })
            mouseHandlers.replaceSubrange(firstHandlers..., with: Self.clipped(Array(mouseHandlers[firstHandlers...]), to: clip))
            visualizations.replaceSubrange(firstVisualization..., with: visualizations[firstVisualization...].compactMap { rect in
                let shown = rect.intersection(clip)
                return shown.isNull || shown.isEmpty ? nil : shown
            })
        }

        /// `areas` (click targets, mouse handlers) heard only within `clip` too, over any clip each
        /// has; those it hides wholly go. Each keeps its `rect`, for its mask and its `X` and `Y`.
        private static func clipped<Area: AIMPSkinClippedArea>(_ areas: [Area], to clip: CGRect) -> [Area] {
            areas.compactMap { area in
                let shown = (area.visibleRect ?? area.rect).intersection(clip)
                guard !shown.isNull, !shown.isEmpty else { return nil }
                var area = area
                if shown != area.rect { area.visibleRect = shown }
                return area
            }
        }

        private mutating func read(_ placed: Control) {
            let control = placed.control, input = control.input
            // A control held in another takes clicks only where it draws, within what holds it
            // (`place`'s `cut`), as AIMP's child windows do.
            targets += placed.cut.map { Self.clipped(placed.targets, to: $0) } ?? placed.targets
            gauges.merge(placed.gauges) { $1 }
            if case .search(_, let font, _, _, _) = placed.look { searchFont = font }
            if case .visualization = placed.look {
                let shown = placed.cut.map { placed.rect.intersection($0) } ?? placed.rect
                if !shown.isNull, !shown.isEmpty { visualizations.append(shown) }
            }
            if let name = control.name {
                namedRects[name] = placed.rect
                // What a right-click does goes on the control's last target (`ContextMenu`). A control
                // with none (a visualization display whose `ContextMenu` is `prvVisual`'s) takes the
                // right-click as its bare face (`face`), a left press moving the window as before.
                if let index = targets.lastIndex(where: { $0.control == control.id }) {
                    if let click = control.rightClick {
                        targets[index].rightClick = click
                        // Each playlist tab opens the control's menu, and the row beside them (`playlistTabs`).
                        if case .playlistTab = targets[index].kind {
                            for other in targets.indices where targets[other].control == control.id { targets[other].rightClick = click }
                        }
                    }
                    if let wheel = input.wheel { targets[index].wheel = wheel }
                } else if input.rightClick != nil, !placed.disabled {
                    var face = AIMPSkinTarget(control: control.id, name: name, kind: .face, rect: placed.rect)
                    face.rightClick = control.rightClick
                    targets += placed.cut.map { Self.clipped([face], to: $0) } ?? [face]
                }
            }
            // Its tooltip shows only where it draws, within what holds it (`cut`), as its clicks do.
            let shown = placed.cut.map { placed.rect.intersection($0) } ?? placed.rect
            let note = AIMPSkinLayout.unavailableNote
            let hint = placed.unavailable ? placed.hint.map { $0.isEmpty ? note : $0 + " (\(note.lowercased()))" } ?? note : placed.hint
            if let hint, !hint.isEmpty, !shown.isNull, !shown.isEmpty { hints.append(.init(rect: shown, text: hint, control: control.id)) }
            // Its pointer handlers hear the pointer only where it draws too.
            if let name = control.name, input.onMouseEnter != nil || input.onMouseMove != nil || input.onMouseLeave != nil {
                let handlers = AIMPSkinFrame.MouseHandlers(name: name, rect: placed.rect, enter: input.onMouseEnter, move: input.onMouseMove,
                                                           leave: input.onMouseLeave)
                mouseHandlers += placed.cut.map { Self.clipped([handlers], to: $0) } ?? [handlers]
            }
            placed.controls.forEach { read($0) }
        }
    }
}

extension AIMPSkinFrame {
    /// `image`, drawn from `layout` at `scale` pixels per skin pixel, and what it offers.
    init(image: CGImage, layout: AIMPSkinLayout.Tree, scale: CGFloat = 1) {
        let offers = layout.offers
        self.init(image: image, targets: offers.targets, alpha: AIMPAlphaMask(image), hints: offers.hints, namedRects: offers.namedRects,
                  mouseHandlers: offers.mouseHandlers, gauges: offers.gauges, searchFont: offers.searchFont,
                  autoHidden: layout.autoHidden, visualizations: offers.visualizations, scale: scale)
    }
}

/// What a holder's clip cuts down to the part in sight (`AIMPSkinLayout`'s `clipped`).
protocol AIMPSkinClippedArea {
    var rect: CGRect { get }
    var visibleRect: CGRect? { get set }
}

extension AIMPSkinTarget: AIMPSkinClippedArea {}
extension AIMPSkinFrame.MouseHandlers: AIMPSkinClippedArea {}
