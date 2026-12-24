import CoreGraphics
import Foundation

extension AIMPSkinAIMP3 {
    /// Reads the `Shaped` form into the model: the names links resolve against, then every item
    /// and control, numbered as an AIMP 4 form's are (an item's items, then its own controls).
    struct Build {
        let shape: Shape
        let dialect: AIMPSkinDialect
        /// The `.lng` strings the captions read (`@Lng:N;`).
        var strings: [String: String] = [:]

        /// `companions`: the windows beside the main form, each with its own form (AIMP 2's equalizer).
        /// `locks`: the sides the main form's layout locks (`AllowResizeByWidth`/`Height` "0").
        func index(_ form: (root: Shaped, sizingEdge: String?), companions: [(companion: AIMPSkin.Companion, root: Shaped)] = [],
                   locks: (width: Bool, height: Bool) = (false, false)) -> AIMPSkinIndex {
            var names = AIMPSkinIndex.Names()
            var hidden = Set<String>()
            // The windows' names first, as an AIMP 4 index reads them: their keys show and hide them.
            for (companion, _) in companions {
                names.items.insert(companion.name)
                if !companion.initiallyVisible { hidden.insert(companion.name) }
            }
            func gather(_ item: Shaped) {
                // Its saved visibility is the first item's of the name, the one lookups find.
                if names.items.insert(item.name).inserted, !item.layout.savedShown { hidden.insert(item.name) }
                for spec in item.controls {
                    for expression in spec.links.compactMap(\.expression) { names.compile(expression) }
                }
                item.items.forEach(gather)
            }
            gather(form.root)
            companions.forEach { gather($0.root) }
            var sizing: [String: AIMPSkinIndex.Sizing] = [:]
            if let edge = form.sizingEdge.flatMap(Double.init).flatMap(AIMPSkinIndex.sizingEdge) {
                sizing[""] = .init(edge: CGFloat(edge), locksWidth: locks.width, locksHeight: locks.height)
            }
            var index = AIMPSkinIndex(names: names, companions: companions.map(\.companion), sizing: sizing, strings: strings,
                                      dialect: dialect, hidden: hidden)
            var made = Made(index: index)
            func window(_ root: Shaped) -> AIMPSkinItem {
                AIMPSkinItem(name: nil, className: nil, isItem: false, layout: Shape.layout(dock: nil),
                             bindings: AIMPSkinBindings(links: [], declared: false), items: [made.item(root)])
            }
            let main = window(form.root)
            let windows = companions.map { (name: $0.companion.name, form: window($0.root)) }
            index.hold(main: main, companions: windows, holders: [:])
            return index
        }
    }

    /// Items and controls read against `index`, each control numbered in turn.
    private struct Made {
        let index: AIMPSkinIndex
        var controls = 0

        mutating func item(_ shaped: Shaped) -> AIMPSkinItem {
            let items = shaped.items.map { item($0) }
            let controls = shaped.controls.map { control($0) }
            // A picture bound to a `State` is a `LayoutTexture`, as AIMP's conversion writes it; the
            // painter shows the frame its `State` reads, whatever an item's class (`Shaped.stateSource`).
            let links = shaped.stateSource.map {
                [AIMPSkinLink(source: $0, pin: "Visibility", target: "State", expression: nil, names: index.names)]
            } ?? []
            return AIMPSkinItem(name: shaped.name, className: links.isEmpty ? "LayoutContainer" : "LayoutTexture", layout: shaped.layout,
                                bindings: AIMPSkinBindings(links: links, declared: !links.isEmpty), texture: shaped.texture,
                                items: items, controls: controls)
        }

        mutating func control(_ spec: Spec) -> AIMPSkinControl {
            let id = AIMPSkinControl.ID(value: controls)
            controls += 1
            let names = index.names
            let bindings = AIMPSkinBindings(links: spec.links.map {
                AIMPSkinLink(source: $0.source, pin: $0.pin, target: $0.target, expression: $0.expression, names: names)
            }, declared: !spec.links.isEmpty)
            return AIMPSkinControl(id: id, name: spec.name, className: spec.type.rawValue, styleKey: spec.name,
                                   kind: kind(spec, bindings: bindings), bindings: bindings, placement: spec.placement,
                                   picture: spec.picture, text: text(spec, bindings: bindings),
                                   input: AIMPSkinControl.Input(className: spec.type.rawValue, handlers: .init(popupMenu: spec.popupMenu),
                                                                bindings: bindings, index: index),
                                   writtenMargins: spec.placement.margins.map(Double.init), confined: spec.confined)
        }

        private func kind(_ spec: Spec, bindings: AIMPSkinBindings) -> AIMPControlClass {
            func keyed(_ role: AIMPControlClass.Key.Role, coverFrame: Int? = nil) -> AIMPControlClass.Key {
                .init(role: role, fill: nil, fixedFrame: spec.frame ?? 0, framesPerState: spec.framesPerState, coverFrame: coverFrame)
            }
            func key(_ role: AIMPControlClass.Key.Role) -> AIMPControlClass { .key(keyed(role)) }
            func slider(seek: Bool) -> AIMPControlClass {
                .slider(.init(isSeek: seek, isVertical: spec.type == .sliderVertical, thumb: spec.thumb, progressColor: nil, color: nil))
            }
            let digits = AIMPControlClass.Digits(places: spec.digits.flatMap { Int($0) }, indent: spec.indent.flatMap { Int($0) } ?? 0)
            if spec.isPlaylist { return .playlist(playlist(spec.playlist ?? [:])) }
            if spec.isSearch { return .search(.playlist, color: spec.color.map(AIMPSkinColor.argb)) }
            if let tabs = spec.tabs { return .playlistTabs(tabs) }
            switch spec.type {
            case .button: return key(.button)
            case .toggle: return key(.switch)
            case .textDisplay: return key(.textDisplay)
            // A running line's second frame lies over its text: 220V AIO's `Infobar` fades the line
            // out before its green lamp and at its right end, as its catalogue screenshot from AIMP
            // shows (the layout keeps a cover only where the picture has that frame).
            case .runningLine: return .key(keyed(.runningLine, coverFrame: 1))
            case .timeDisplay: return .time(digits)
            case .digitsDisplay: return .digits(digits)
            case .seekBar: return slider(seek: true)
            case .slider, .sliderVertical: return slider(seek: false)
            case .sliderMasked: return .selector
            case .animator: return .animator(.init(interval: spec.interval.flatMap { Double($0) }, reversed: false))
            case .spectrum:
                return .spectrum(.init(columns: spec.columns.flatMap { Int($0) } ?? 16,
                                       indent: CGFloat(spec.columnsIndent.flatMap { Int($0) } ?? 1),
                                       color: spec.color.map(AIMPSkinColor.argb), peakColumns: spec.peakColumns, peakSegment: 1,
                                       hangs: spec.hangs, peakColor: spec.peakColor.map(AIMPSkinColor.argb),
                                       blankFallback: spec.blankFallback))
            case .coverArt: return .coverArt(.init(coverFrame: nil, blur: nil))
            case .visualDisplay:
                return .visualization(.init(columns: 16, indent: 1, color: nil, peakColumns: nil, peakSegment: 1), cover: nil)
            case .equalizer: return .equalizer(preamp: AIMPSkinColor.visible(argb: spec.preamp), curve: AIMPSkinColor.visible(argb: spec.curve))
            case .scrollBar: return .playlistScrollBar(thumb: spec.thumb, arrows: spec.arrows)
            case .panel: return key(.picture)
            case .rating: return .rating(keyed(.picture), indent: digits.indent)
            case .gauge: return .gauge(reaction: spec.reaction)
            }
        }

        /// What it shows, as an AIMP 4 control's `Caption`, `Template`, `Font` and `Alignment` read.
        private func text(_ spec: Spec, bindings: AIMPSkinBindings) -> AIMPSkinControl.Text {
            var font = AIMPSkinFont(flat: spec.font) ?? .standard
            if font.name.isEmpty { font.name = AIMPSkinFont.standard.name }
            let alignment = AIMPSkinTextAlign(spec.alignment)
            return AIMPSkinControl.Text(font: font,
                                        display: .resolve(caption: spec.caption, template: spec.template, bindings: bindings, index: index),
                                        running: AIMPSkinControl.Text.running(template: spec.template, bindings: bindings, index: index),
                                        alignment: alignment, declaresAlignment: spec.alignment != nil, isLeftJustified: alignment == .left,
                                        wraps: false, sizesHeight: false, declaresAutoSize: false)
        }

        /// The playlist's flat `Resources` (`Shape.playlistControls`): fonts as `name,BGR,height,style`,
        /// colours Delphi numbers.
        private func playlist(_ resources: [String: String]) -> AIMPSkinControl.Playlist {
            typealias Row = AIMPSkinControl.Playlist.Row
            func color(_ key: String) -> AIMPSkinColor? { resources[key].flatMap { Int64($0) }.map { .argb(AIMPSkinColor.argb(delphi: $0)) } }
            let fonts = AIMPSkinControl.Playlist.fonts { row, line in
                AIMPSkinFont(flat: resources[AIMPSkinControl.Playlist.flatFontKey(line, row)])
            }
            // A background that is no number names a colour resource, as an AIMP 4 list's would.
            let background = color("BackgroundColor") ?? resources["BackgroundColor"].flatMap { $0.isEmpty ? nil : .resource($0) }
            var fills: [Row: AIMPSkinColor] = [:]
            fills[.playingSelected] = color("ItemHighlightColorSelectedPlaying")
            fills[.playing] = color("ItemHighlightColorPlaying")
            fills[.selected] = color("ItemHighlightColorSelected")
            var playlist = AIMPSkinControl.Playlist(
                picture: resources["Skin"], background: background, rowPicture: nil,
                looks: AIMPSkinControl.Playlist.looks(fills: fills, fonts: fonts.rows, details: fonts.details),
                headerFont: fonts.header, headerPicture: nil,
                expandButtons: resources["HeaderExpandButtons"], marks: resources["ItemMarks"],
                switches: resources["ItemSwitches"], headerSwitches: resources["ItemSwitches"])
            // `[Playlist]`'s `FocusColor`, a Delphi colour like the rest (Aero Style's (128,128,255)).
            playlist.focusRect = color("FocusRectColor")
            // `OverlayAlpha` sets it; with none, `[Playlist]`'s Delphi colour gives no alpha: none.
            playlist.overlayAlpha = resources["OverlayAlpha"].flatMap { Int($0) }
            if let alpha = playlist.overlayAlpha, alpha > 0 { playlist.overlay = color("OverlayColor") }
            return playlist
        }
    }
}
