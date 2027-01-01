import CoreGraphics
import Foundation

/// What one frame's reading of a skin makes of a control: whether it shows, what its bindings read,
/// its text. The layout and the painter both read a frame through it (`AIMPSkinRenderer.frame`).
extension AIMPSkinDataflow {
    /// A picture, through the resource aliases a script repointed.
    func image(_ reference: String?) -> AIMPSkinImage? { skin.image(reference, links: state.script.resourceLinks) }

    /// The room a split view's splitter takes between each two of its clients: its picture's width
    /// along a row, its height down a column (Bliss Dark SMod's 1-px line between its library and
    /// playlist, which makes its deck 920 px wide in AIMP 5.40); 0 for any other item.
    func splitterGap(_ item: AIMPSkinItem) -> CGFloat {
        guard let picture = image(item.layout.splitter) else { return 0 }
        return item.layout.isRow ? picture.frameSize.width : picture.frameSize.height
    }

    /// A colour as ARGB, through the resource aliases a script repointed.
    func color(_ color: AIMPSkinColor?) -> UInt32? { skin.color(color, links: state.script.resourceLinks) }

    /// `color`, with a clear one read as none.
    func visibleColor(_ color: AIMPSkinColor?) -> UInt32? { self.color(color).flatMap { $0 >> 24 == 0 ? nil : $0 } }

    /// What a script set, else its `Visibility` bindings (all non-zero), else whether it starts
    /// shown (`AIMPSkinAlignment.startsShown`: a tabbed group's page is shown by being its active one).
    /// A binding outranks `InitialVisible` False: GX-F90's, Teac's and the Onkyos' amplifiers start
    /// hidden and show while their counter is on.
    func isShown(_ element: AIMPSkinElement) -> Bool {
        if let name = element.name, let set = state.script[name].visible { return set }
        // A mirrored page shows as its group's active one (the pages turn together), not as any page.
        if let name = element.name, skin.index.mirrors[name] != nil, !isOnActivePage(name) { return false }
        guard let open = gatesOpen(element.gates, of: element.name) else { return AIMPSkinAlignment.startsShown(element, in: skin.index) }
        return open || isShownPage(element.name)
    }

    /// A binding's value for `pin` (`DisplayValue`), nil when nothing is bound to `pin`.
    func boundValue(_ control: AIMPSkinControl, _ pin: String) -> Double? {
        control.bindings[pin].map { value(of: $0, owner: control.name) }
    }

    /// The value a control's `Action` moves (`prvVolume`, an equalizer band, a skin counter): an
    /// equalizer pin as the NullPlayer band at the same place along the scale. AIMP 4 has 18 bands,
    /// AIMP 5 has 20; a ten-band NullPlayer EQ moves them in pairs.
    func provider(_ control: AIMPSkinControl) -> AIMPSkinProvider? {
        switch control.input.moves {
        case .provider(let provider)?: return provider
        case .equalizerBand(let n)?: return host.player.eqBand(aimp: n, aimp5: skin.index.dialect.aimp5Equalizer).map { .equalizerBand($0) }
        case nil: return nil
        }
    }

    /// A control's tooltip: what its `Hint` binding names (an action, the playing track, a value),
    /// else its `Hint` text.
    func hint(_ control: AIMPSkinControl) -> String? {
        switch control.input.hint {
        case .text(let text)?: return text
        case .playingTrack?: return [host.player.artist, host.player.title].filter { !$0.isEmpty }.joined(separator: " – ")
        case .volume(let label)?: return "\(label): \(Int((host.player.volume * 100).rounded()))%"
        case .formVisible(let name, let item)?: return "\(name) - " + (isVisible(item) ? "hide" : "show")
        case .action(let tooltip)?:
            let on = tooltip.switchName.flatMap { AIMPSkinSource.PlayerPin($0, "State") }.map { host.value($0) != 0 } ?? false
            return tooltip.text(on: on)
        case nil: return nil
        }
    }

    /// What a display or key shows: a template a script set (Telos sets its title line's to
    /// `%Title`) reads as the skin's own does; else a running line's track, else `displayText`.
    func text(_ control: AIMPSkinControl) -> String {
        state.script[control.name ?? ""].text.map { AIMPSkinTemplate.format($0, host: host) }
            ?? (control.kind.key?.role == .runningLine ? runningText(control) : displayText(control))
    }

    /// A caption, or what a binding to the playing file, a number or a text provider shows.
    func displayText(_ control: AIMPSkinControl) -> String {
        switch control.text.display {
        case .none: return ""
        case .caption(let caption): return caption
        case .template(let template): return AIMPSkinTemplate.format(template, host: host)
        case .file(let template):
            let link = control.bindings.links.first { $0.pin == "FileInfo" && $0.target == "DisplayValue" }
            // Stopped, there is no playing file to describe: AIMP draws A4 Negative's
            // `%IF(%E,%E,URL) · %H · …` line not at all, not "URL · · ·", nor SplashX's `%E I %S`. One that
            // names no field is words, shown all the same (J.R Black on Black's list, `@Lng:75;`).
            if link?.source == "prvPlayingFileInfo", host.player.playState == .stopped,
               AIMPSkinTemplate.fieldNames(in: template).contains(where: { !$0.isCall && !$0.name.isEmpty }) { return "" }
            let text = AIMPSkinTemplate.format(template, host: host)
            guard let link else { return text }
            return Self.shapedFileText(text, through: link)
        case .concatenation(let inputs, let template):
            if let source = control.bindings["DisplayValue"]?.source, state.script[source].expression != nil {
                return concatenatorText(source)
            }
            return concatenation(inputs, template: template)
        case .number(let link, let template):
            let value = value(of: link)
            if let template {
                // A lyrics display's `%v` is the whole text: it is not cut to a display's text limit.
                let lyrics: Bool = if case .lyrics = link.read { true } else { false }
                return AIMPSkinTemplate.format(template, host: host, variables: valueVariables(of: link, value: value), value: value,
                                               limit: lyrics ? .max : AIMPSkinTemplate.textLimit)
            }
            return hostText(of: value, read: link.read)
        }
    }

    /// The template variables a number display's `%v` reads: a lyrics display's `%v` is the lyrics
    /// (Chroma's `[B][color=5856D6]%v[/color][/B]`); any other's is its `value` as text (Soot's
    /// settings write a tint of 20 as `%v%`: AIMP 5.40 starts its label "2", cut short by its 22 px).
    func valueVariables(of link: AIMPSkinLink, value: Double) -> [String: String] {
        guard case .lyrics(let pin) = link.read else { return ["v": hostText(of: value, read: link.read)] }
        return ["v": host.player.lyricsText(for: pin)]
    }

    /// A file's formatted tags through `link`'s `Expression`, which reads the text as a number and
    /// gives what it makes of it: Sony Media Tower's `%IN` through `Value MOD 10000` shows 1, not
    /// "01" (AIMP 5.40). No expression, or text that is no number, stays as formatted.
    static func shapedFileText(_ text: String, through link: AIMPSkinLink) -> String {
        guard link.shape != nil, let number = Double(text.trimmingCharacters(in: .whitespaces)) else { return text }
        let shaped = link.shaped(number)
        return shaped.isFinite ? Int(exactly: shaped).map(String.init) ?? String(shaped) : text
    }

    /// A text provider's template over its inputs. An input that is another concatenator's
    /// `Result` is that one's text (Bliss AIO's state line: "Playing" and the bit rate, joined twice).
    func concatenation(_ inputs: [AIMPSkinLink], template: String, depth: Int = 0) -> String {
        var variables: [String: String] = [:]
        for input in inputs {
            guard let target = input.target else { continue }
            if case .concatenator(let name) = input.read {
                let text = concatenatorText(name, depth: depth + 1)
                // An empty text as a value is 0: Soot's channel pill hides on `%IFEqual(%Value1,0,0,1)`
                // over a stereo track's empty channel text, as AIMP 5.40 shows no pill for it.
                (variables[target], variables["Text" + target]) = (text.isEmpty ? "0" : text, text)
                continue
            }
            let number = value(of: input, depth: depth)
            variables[target] = Int(exactly: number).map { String($0) } ?? String(number)
            // A file's tags through the link's `Expression`, as a display bound to them shows them
            // (`shapedFileText`); every other input's text is of its shaped value already.
            variables["Text" + target] = input.pin == "FileInfo"
                ? Self.shapedFileText(AIMPSkinTemplate.format(input.textFormat ?? "%T", host: host), through: input)
                : hostText(of: number, read: input.read)
        }
        return AIMPSkinTemplate.format(template, host: host, variables: variables)
    }

    /// Concatenator `name`'s text: its `Expression`, as a script set it or the skin wrote it (no
    /// `Expression`: its first input's text).
    func concatenatorText(_ name: String, depth: Int = 0) -> String {
        guard depth < DepthLimit.concatenators, let provider = skin.index.providers[name] else { return "" }
        return memo.cached(\.texts, name, depth: depth) {
            let expression = state.script[name].expression ?? provider.template ?? AIMPSkinIndex.Provider.defaultTemplate
            return concatenation(provider.bindings.links, template: AIMPSkinLanguage.expanded(expression, strings: skin.strings), depth: depth)
        }
    }

    /// A `RunningLine` scrolls the playing track when nothing else is bound to it; AIMP's own
    /// template shows nothing while stopped (AIMP 5.40: Web Player's title line empty when stopped,
    /// a track loaded or none).
    func runningText(_ control: AIMPSkinControl) -> String {
        guard let running = control.text.running else { return displayText(control) }
        if running == AIMPSkinControl.Text.defaultRunning, host.player.playState == .stopped { return "" }
        return AIMPSkinTemplate.format(running, host: host)
    }

    /// A pin's value as AIMP writes it: the clock as hours and minutes, a track time as minutes and seconds,
    /// the playlist's length as days, hours, minutes and seconds and its size in MB; else the number
    /// (Technics' hue and saturation knobs read out their counters).
    static func text(of value: Double, read: AIMPSkinSource) -> String {
        formatted(value, read: read) ?? String(AIMPSkinFormat.integer(value.rounded()))
    }

    /// `text(of:read:)` as the host shows it: the EQ preset pin's name is the host's, which `formatted` does not hold.
    func hostText(of value: Double, read: AIMPSkinSource) -> String {
        hostFormatted(value, read: read) ?? String(AIMPSkinFormat.integer(value.rounded()))
    }

    /// `formatted(_:read:)`, with the player's EQ preset name for the preset pin.
    func hostFormatted(_ value: Double, read: AIMPSkinSource) -> String? {
        if case .player(.equalizerPreset) = read { return host.player.eqPreset }
        if case .playlistName = read { return host.player.playlistName }
        if case .lyrics(let pin) = read { return host.player.lyricsText(for: pin) }
        return Self.formatted(value, read: read)
    }

    /// A pin's value as AIMP writes it where that is not the plain number (`text(of:read:)`):
    /// the clock, a time, a length or size, a text; nil for a plain number.
    static func formatted(_ value: Double, read: AIMPSkinSource) -> String? {
        switch read {
        case .player(.timeOfDay):
            let seconds = AIMPSkinFormat.integer(value)
            return AIMPSkinFormat.joined([seconds / 3_600 % 24, seconds / 60 % 60])
        case .player(.elapsed), .player(.duration), .player(.remaining), .player(.sleepTimer):
            return AIMPSkinFormat.minutes(AIMPSkinFormat.integer(value))
        // The library table's too: AIMP 5.40 writes Soot's empty library "0 / 00:00:00:00 / 0 B".
        case .player(.playlistDuration), .table(.duration):
            return AIMPSkinFormat.days(AIMPSkinFormat.integer(value))
        case .player(.playlistSize), .table(.size): return AIMPSkinFormat.size(value)
        case .text(let text): return text
        case .searchBox: return nil
        case .page, .pointerOver, .animatorFrame, .formActive, .item, .docked, .value, .player, .playlistScrolls, .table(.count), .playlistName, .lyrics,
             .libraryScanning, .visualizationOn, .commutator, .concatenator, .counter, .equalizerBand:
            return nil
        }
    }

    /// An animator's frame: its `AnimationFrameIndex` binding when it has one; otherwise, while it
    /// runs (its `Accessibility` binding is non-zero, or with none, while playing), one frame per
    /// `AnimationInterval` ms of the clock, backwards while `AnimationReversed` is. A frame it keeps
    /// itself (`AIMPSkinScript.Engine.stepAnimators`) comes first, a leader's too: a follower draws
    /// the frame its leader draws (Sharp GF-777's left antenna rod mirrors its right one; read off
    /// the clock instead, it wound round three times while the right one folded once).
    func animatorFrame(_ control: AIMPSkinControl, frames: Int, depth: Int = 0) -> Int {
        let link = control.bindings["AnimationFrameIndex"]
        // On a counter's position: the counter holds its steps too (`AIMPSkinScript.Engine.stepAnimators`).
        if let link, link.expression == nil, let source = link.source, skin.index.counterModule(source) != nil {
            return min(max(AIMPSkinFormat.integer(value(source, "Position")), 0), frames - 1)
        }
        if let name = control.name, let frame = state.animation[name].frame { return min(max(frame, 0), frames - 1) }
        // Another animator's frame (Technics SL-1200's blurred disc turns with its hidden plain one).
        if let link, link.pin == "AnimationFrameIndex", let source = link.source,
           let leader = skin.index.animators[source], depth < DepthLimit.animatorLeaders {
            let leaderFrames = max(1, image(leader.picture)?.frameCount ?? 1)
            let frame = Double(animatorFrame(leader, frames: leaderFrames, depth: depth + 1))
            // The control's own `AnimationFrameIndex` is its `CurrentValue` here (no frame of its own yet: 0).
            let current = control.name.flatMap { currentValue(of: $0, pin: link.target) }
            return min(max(AIMPSkinFormat.integer(link.shaped(frame, current: current)), 0), frames - 1)
        }
        if let index = boundValue(control, "AnimationFrameIndex") { return min(max(AIMPSkinFormat.integer(index), 0), frames - 1) }
        let running = boundValue(control, "Accessibility").map { $0 != 0 } ?? (host.player.playState == .playing)
        // No interval is AIMP's default of none: the animator holds its first frame (RealPlayer 11's
        // VU meter glare, whose second frame is a white sheet).
        let pace = animatorPace(control)
        guard running, frames > 1, let asked = pace.interval else { return 0 }
        let step = Int(host.feedback.clock / AIMPSkinFormat.tickedInterval(max(1, asked))) % frames
        return pace.reversed ? frames - 1 - step : step
    }

    /// An animator's `AnimationInterval` in ms (nil: none, it holds its frame) and whether it runs
    /// backwards (`AnimationReversed`): each its binding when it has one, else its property. One
    /// reading for the clock's frame here and a frame the animator keeps (`AIMPSkinScript.Engine.stepAnimators`).
    func animatorPace(_ control: AIMPSkinControl) -> (interval: Double?, reversed: Bool) {
        (boundValue(control, "AnimationInterval") ?? control.animator?.interval,
         boundValue(control, "AnimationReversed").map { $0 != 0 } ?? (control.animator?.reversed ?? false))
    }
}
