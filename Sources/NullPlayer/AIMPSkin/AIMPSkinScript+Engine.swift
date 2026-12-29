import Foundation

extension AIMPSkinScript {
    /// One job's script work (a tick's, the load's, an event's): the skin, what the player shows, the skin's state as
    /// the scripts leave it, and what they asked of the player, in order. Every script the tick or
    /// event runs, nested ones included (a counter a script moves, a handler it executes), runs on
    /// this one engine and its budget: there is nothing to merge back.
    ///
    /// A run that stops (an unsupported call, the budget spent) leaves nothing behind: what it set
    /// and asked for is undone, and its caller goes on (`atomically`).
    ///
    /// Of no actor: an engine lives on the thread that made it, for one job (`perform(_:)`), and
    /// reads only the values it was given. The window runs it on the AIMP queue, off the main
    /// thread (`AIMPSkinScriptScheduler`); the main actor gets back what it changed and asked for.
    final class Engine {
        let skin: AIMPSkin
        /// What the scripts read of the player and the windows; its player takes what they set of
        /// it at once (`ask`).
        private(set) var host: AIMPSkinHostState {
            didSet {
                cachedFlow = nil
                laidOut = [:]
            }
        }
        /// Set by the scripts as they run (`AIMPSkinScript.Run` and its host bridge).
        var state: AIMPSkinState {
            didSet {
                cachedFlow = nil
                laidOut = [:]
            }
        }
        private(set) var actions: [AIMPSkinCommand] = []
        private(set) var budget: Budget
        /// Whether the skin is loading (`loaded`): every script run on a moved input only sets the
        /// skin up, as a first run does (`runIfMoved`).
        private(set) var settingUp = false
        /// Whether the counter script running is one bound to nothing and not fired by a key (`settle`'s run of
        /// it as the skin loads, or on the later tick the load's budget put it off to; `commandCounters` are
        /// left out). Set for every such run, whatever it drives: AIMP runs such a script only as it is fired,
        /// so a page it shows does not turn its group (`showTurnsGroup`). M5's and Mareala4's `SizeAnim1`,
        /// stepped by a timer, turned their Mini Players to another page than AIMP 5.40 opens them on.
        private(set) var runningKeysScriptAtLoad = false
        /// Scripted counters whose scripts are running: one that sets itself only moves.
        private var runningCounters: Set<String> = []
        /// What the scripts wrote to AIMP's EQ bands, in dB, by the NullPlayer band each lands on:
        /// AIMP bands that share one are averaged (`AIMPSkinCommand.equalizerBand`).
        private var eqWrites: [Int: [Int: Double]] = [:]

        init(skin: AIMPSkin, host: AIMPSkinHostState, state: AIMPSkinState, budget: Budget = Budget()) {
            self.skin = skin
            self.host = host
            self.state = state
            self.budget = budget
        }

        /// The dataflow over the state as it stands, so a value a script set reads back as set:
        /// one, with its memo, until the state next changes.
        var flow: AIMPSkinDataflow {
            if let cachedFlow { return cachedFlow }
            let made = AIMPSkinDataflow(skin: skin, host: host, state: state)
            cachedFlow = made
            return made
        }
        private var cachedFlow: AIMPSkinDataflow?
        /// Each form's items and controls as `actualSize` laid them out, by form (the main form's ""),
        /// until the state next changes.
        private var laidOut: [String: [String: CGRect]] = [:]

        /// `name`'s size as AIMP lays it out, which a script reads as `ActualWidth` and `ActualHeight`:
        /// its form laid out at its window's size (`host.places`, else the size it opens at on the
        /// state as it stands). A control that shows nowhere is placed by its `PlaceInfo` alone, and
        /// one sized to its text (`AutoSize`) is as big as its text whether shown or not: Soot's
        /// settings timer reads its hidden caption templates (six captions a line each) to size its
        /// two rows, and AIMP 5.40 shows them 230 px apart. Nil for a name no form holds.
        func actualSize(of name: String) -> CGSize? {
            let index = skin.index
            guard let element = index.byName[name] else { return nil }
            // The item it sits in (a control's), then the form that holds that item.
            var holder = name
            for _ in 0..<64 {
                guard case .control? = index.byName[holder], let parent = index.parentOf[holder] else { break }
                holder = parent
            }
            let forms: [String?] = [nil] + skin.companions.map(\.name)
            guard let formName = forms.first(where: { index.form($0)?.item(named: holder) != nil }) else {
                return actualPlacement(element, in: nil)
            }
            let key = formName ?? ""
            if laidOut[key] == nil {
                let place = host.places[formName ?? AIMPFormRole.mainForm]?.size
                let size = place ?? AIMPSkinRenderer.naturalSize(skin, form: formName, state: state)
                laidOut[key] = size.flatMap { AIMPSkinLayout(flow: flow, form: formName).tree(size: $0, form: formName)?.offers.namedRects } ?? [:]
            }
            let rects = laidOut[key] ?? [:]
            if let rect = rects[name] { return CGSize(width: abs(rect.width), height: abs(rect.height)) }
            return actualPlacement(element, in: holder == name ? nil : rects[holder])
        }

        /// A control that shows nowhere, placed by its `PlaceInfo` in `parent` (none: from its own
        /// size), sized to its text as `AIMPSkinLayout.autoSized` sizes one shown. Nil for an item.
        private func actualPlacement(_ element: AIMPSkinIndex.Element, in parent: CGRect?) -> CGSize? {
            guard case .control(let control) = element, let placement = control.placement else { return nil }
            let set = control.name.map { state.script[$0] }
            let written = placement.rect(in: parent ?? .zero, moved: set?.margins ?? [:], sized: set?.sizes ?? [:])
            let rect = AIMPSkinLayout(flow: flow).autoSized(written, control, margins: flow.image(control.picture)?.contentMargins)
            return CGSize(width: abs(rect.width), height: abs(rect.height))
        }

        /// A script by name: compiled as the skin loaded (`AIMPSkinScript.Library`).
        func program(_ name: String) -> Program? { skin.scripts.programs[name.lowercased()] }

        // MARK: - What a tick or an event runs

        /// Runs, once, as the skin is shown: first the scripts bound to an input, on where it stands
        /// (`settle`); then each script named after a form, as AIMP runs it when it makes the form
        /// (GX-77 4K's `AIMPMainForm` hides its position preview and zeroes its counters), the main
        /// form's first; then the main form's `OnLoaded` handler (Nakamichi BX's switches its seek
        /// timers off; left running, they wound forward ten times a second); then the bound scripts
        /// whose input those moved. Every bound script run here only sets the skin up (`settingUp`).
        ///
        /// What a form's script sets holds over what a bound script set, as in AIMP 5.40: Sharp
        /// GF-777's `FunctionScript` puts its antenna rod on frame 25, which would fold it, and
        /// `AIMPMainForm` puts it back on frame 0, where AIMP draws nothing (ad-repo/nullplayer#928).
        ///
        /// The first settle runs on a budget of its own: what it leaves unrun runs on a later tick,
        /// while the form scripts and `OnLoaded` run only here, on the job's budget.
        ///
        /// The load job runs it with no form active (`AIMPSkinScript.perform`), as AIMP makes the forms
        /// before it shows one.
        func loaded() {
            settingUp = true
            defer { settingUp = false }
            onOwnBudget { settle() }
            for form in [AIMPFormRole.mainForm] + skin.companions.map(\.name) where program(form) != nil {
                handle(form, sender: form)
            }
            if let onLoaded = skin.index.onLoaded {
                handle(onLoaded, sender: AIMPFormRole.mainForm)
            }
            settle()
        }

        /// The settle as AIMP opens the main window active, right after the load (`AIMPSkinScript.load`):
        /// still part of the load, so what its scripts ask of the player is dropped, as the load's is;
        /// what they lay out is kept (Analogue's playlist back in the main window, #1121).
        func opened() {
            droppingRequests { settle() }
        }

        /// One frame, as the window runs it: due timers fire, visualization handlers run and
        /// animators step, then the scripts whose input moved.
        func frame() {
            fireTimers()
            visualize()
            settle()
        }

        /// Fires every `LogicalOperatorTimer` whose `Interval` has passed since it last fired, on
        /// `host.feedback.clock`, while its `Accessibility` binding is on (or it has none): each `Action`
        /// link sets its source counter to the link's `Expression` of its position (one on, with none),
        /// running the counter's script (Pioneer CT-F1000's tape counter turns this way).
        func fireTimers() {
            for (name, timer) in skin.index.timers {
                // A timer's `Accessibility` binding pushes its value whenever it changes, taking the
                // timer back from a script that switched it off: Sony TC-RX80 switches its REW/FF
                // timers off when it loads, and its REW/FF keys' counter turns them on through the
                // binding alone.
                if let gate = timer.bindings["Accessibility"] {
                    let value = flow.value(of: gate)
                    if let last = state.script[name].timerGate, last != value { state.script[name].timerEnabled = nil }
                    state.script[name].timerGate = value
                }
                // Nakamichi BX switches its seek timers off when it loads and on while winding.
                if state.script[name].timerEnabled == false { continue }
                // On Windows' 15.6 ms timer ticks, as the skin's author saw it.
                let interval = AIMPSkinFormat.tickedInterval(state.script[name].timerInterval ?? timer.interval ?? AIMPSkinIndex.Provider.defaultInterval)
                let last = state.animation[name].timerFired ?? -.infinity
                guard host.feedback.clock - last >= interval else { continue }
                // Every link reads the counters as the timer fired; a tick its gate holds back does
                // not fire, so the interval still runs from the last one that did.
                let flow = self.flow
                if let gate = timer.bindings["Accessibility"], flow.value(of: gate) == 0 { continue }
                state.animation[name].timerFired = host.feedback.clock
                for link in timer.bindings.all("Action") {
                    guard let source = link.source else { continue }
                    // A timer on an action repeats it (Technics' REW/FF held down seek every 100 ms).
                    // The skin's own counter of an action's name (`acMode`) is its counter, as on a press.
                    if skin.index.providers[source]?.kind.isCounter != true, let action = AIMPAction(source) {
                        actions.append(.action(action))
                        continue
                    }
                    // A counter's `Position` linked with no `Expression` steps by one, as a key bound so does
                    // (`AIMPSkinControl+Input`): Flo 4K's slip timer steps its counter to 30 and its
                    // script takes two back to retract (`Dec(State, 2)`); set to where it stood, the
                    // slip never moved.
                    let steps = link.expression == nil && (link.pin ?? "Position").lowercased() == "position" && skin.index.providers[source]?.kind.isCounter == true
                    let stepped = flow.value(of: link) + (steps ? 1 : 0)
                    setCounter(source, to: flow.wrapped(AIMPSkinFormat.integer(stepped), counter: source))
                }
            }
        }

        /// Runs each `ScriptableVisualizationHandler` on the spectrum, as AIMP does every visual
        /// frame, then steps the animators that keep their own frame: a speaker's handler kicks a
        /// cone back to frame 0 on a beat, and the cone plays to where its own gate stops it. A
        /// handler only animates: what it asks of the player is dropped.
        func visualize() {
            if host.player.playState == .playing, !host.feedback.spectra.mix.isEmpty {
                droppingRequests {
                    for (_, provider) in skin.index.visualizationHandlers {
                        guard let script = provider.script, let program = program(script) else { continue }
                        do {
                            try atomically { _ = try run(program) }
                        } catch {
                            if AIMPSkinTrace.items || AIMPSkinTrace.visualize { print("  VISUAL_FAIL \(script) \(error)") }
                        }
                    }
                }
            }
            stepAnimators()
        }

        /// Runs every script whose bound input changed, until nothing changes (a few passes at most).
        /// The first run of each, and every run as the skin loads, only sets its state up: what it
        /// asks of the player is dropped (the GX-F90's EQ scripts would otherwise rewrite the EQ).
        func settle() {
            handBackOverrides()
            for _ in 0..<4 {
                // A pass reads every input as it began.
                let flow = self.flow
                let providers = skin.index.providersInOrder
                var changed = false
                for (name, provider) in providers where provider.kind == .counter(scripted: true) {
                    guard let script = provider.script else { continue }
                    let moved: Moved
                    if let link = provider.bindings["Position"] {
                        // A push reading the counter's own position (`CurrentValue`) does not run as the skin loads: nothing
                        // has moved yet, so its input is only recorded as the baseline (the dataflow's `.counter` read holds
                        // the default). A change to it later (a form's script moved the source) runs as usual. The baseline
                        // is not a run, so that run, and the first one after the load, is still a setup run (`runIfMoved`).
                        let inputs = flow.inputs(of: link)
                        if settingUp, link.readsCurrentValue, state.script[name].counter == nil, state.animation[name].scriptInputs == nil {
                            let baseline = state.animation[name].setupBaseline ?? inputs
                            state.animation[name].setupBaseline = baseline
                            if baseline == inputs { continue }
                        }
                        moved = runIfMoved(name, inputs: inputs) { _ in
                            guard let program = program(script) else { return false }
                            // Read as the pass stands, not as it began: an earlier script may have moved this counter since.
                            return stopsOnLimit { try runCounter(name, program, at: self.flow.value(of: link, owner: name)) }
                        }
                    } else {
                        // One bound to nothing runs once as the skin loads, on where it stands, so what
                        // it sets up holds from the start (M5's layout script docks its library and
                        // playlist): run only on a click, its windows stood empty until the layout was
                        // changed. A command a key fires runs on the press alone
                        // (`AIMPSkinIndex.commandCounters`).
                        guard state.animation[name].scriptInputs == nil, !skin.index.commandCounters.contains(name) else { continue }
                        let position = Double(state.script[name].counter ?? provider.positionDefault)
                        runningKeysScriptAtLoad = true
                        moved = runIfMoved(name, inputs: [.value(position)]) { _ in
                            guard let program = program(script) else { return false }
                            return stopsOnLimit { try runCounter(name, program, at: position) }
                        }
                        runningKeysScriptAtLoad = false
                    }
                    if moved == .spent { break }
                    if moved == .ran { changed = true }
                }
                // Event handlers bound to a value run when it moves: `prvPlayerState`'s `OnTrackStarted`
                // and `OnTrackFinished` (a count the host keeps), or a provider (Mayak-232's
                // `SetSliderTrigger`, the volume and balance: its knobs follow them).
                for (name, provider) in providers where provider.kind == .eventHandler {
                    guard let link = provider.bindings["Handler"] else { continue }
                    let moved = runIfMoved(name, inputs: flow.inputs(of: link)) { firstRun in
                        // As the skin loads, a value trigger sets it up from where things stand; of the
                        // events (`On…`, and a provider's `Action`: the user moved it), only a track start
                        // has happened, if something is playing (SL-1200 drops its arm and wipes the
                        // cover art in; Soot's volume ring waits for the volume to move).
                        if firstRun, let event = link.pin, event.hasPrefix("On") || event == "Action",
                           event != "OnTrackStarted" || host.player.playState != .playing { return false }
                        return handle(name, sender: name)
                    }
                    if moved == .spent { break }
                    if moved == .ran { changed = true }
                }
                if !changed { break }
            }
        }

        /// What `runIfMoved` did with a script: its input had not moved; the budget is spent, so
        /// the input stays unseen and the script runs on a later tick; or it ran.
        private enum Moved { case still, spent, ran }

        /// Runs `run` for script `name` when its `inputs` moved since it last ran, recording them
        /// first. Its first run, and any run as the skin loads (`settingUp`), only sets things up:
        /// what it asks of the player is dropped. `run` gets whether this is such a run, and answers
        /// whether a limit stopped it, in which case the input is put back unseen, to run again on a
        /// later tick; stopped as the skin loads, it is put back as never run, so that run still
        /// only sets things up.
        private func runIfMoved(_ name: String, inputs: [AIMPSkinDataflow.Trigger], _ run: (_ firstRun: Bool) -> Bool) -> Moved {
            let previous = state.animation[name].scriptInputs
            // A push the load only took a baseline for has seen that baseline: it waits for its source to move.
            guard (previous ?? state.animation[name].setupBaseline) != inputs else { return .still }
            // Not reached before the load's budget ran out, a script that already ran once (an input a
            // form's script moved) runs on a later tick as an ordinary run, its requests kept.
            guard !budget.isSpent else { return .spent }
            let firstRun = previous == nil || settingUp
            state.animation[name].scriptInputs = inputs
            droppingRequests(if: firstRun) {
                if run(firstRun) { state.animation[name].scriptInputs = settingUp ? nil : previous }
            }
            return .ran
        }

        /// `body` on a fresh budget, then back on the job's.
        private func onOwnBudget(_ body: () -> Void) {
            let job = budget
            budget = Budget()
            defer { budget = job }
            body()
        }

        /// What a script, key or click set over bindings goes back to them once their reading changes
        /// (`AIMPSkinState+Overrides`): a `Visible`, then a turned page, read after the items it may
        /// watch were handed back.
        private func handBackOverrides() {
            state.handBack(.visible, flow: flow)
            state.handBack(.page, flow: flow)
        }

        /// Sets counter `name` to `value`. A `ScriptableOperatorCounter` runs its script with `State`
        /// the new value (Pioneer's play key sets `RemoteControllScript` to 1, and the script
        /// plays), and `State` after the run is the counter's position. Stopped by a limit (the step
        /// budget, the text length), the counter stays where it was, so its script runs on the next move.
        func setCounter(_ name: String, to value: Int) {
            _ = stopsOnLimit { try movingCounter(name, to: value) }
        }

        /// As `setCounter`, for a script that moves a counter: stopped by a limit, the counter is put
        /// back and the limit passed on, so the script that moved it is undone too and both run again
        /// on a later tick (rather than the outer one standing, its input seen, and the move lost).
        /// Any other failure stays the counter script's.
        func movingCounter(_ name: String, to value: Int) throws {
            try atomically {
                let turned = flow.value(name, "Position") != Double(value)
                state.script[name].counter = value
                // The windows it shows and hides follow it as it turns (`AIMPSkinIndex.windowCounters`).
                if turned { followWindows(of: name, at: value) }
                guard let provider = skin.index.providers[name], provider.kind == .counter(scripted: true),
                      let script = provider.script, let program = program(script) else { return }
                do {
                    try runCounter(name, program, at: Double(value))
                } catch let spent as Budget.Spent {
                    // Stopped by a limit: the counter is put back with all it did (`atomically`).
                    throw spent
                } catch {
                    // A script error in the counter's script ends that script where it was raised, as
                    // `setCounter` always has; it is not the moving script's to stop on.
                }
                // Its script may leave it elsewhere (`State := 0` after a move to 1): its windows
                // follow where it ends, not where it was moved to.
                if let after = state.script[name].counter, after != value { followWindows(of: name, at: after) }
            }
        }

        /// The windows counter `name` shows and hides as it stands at `value` (`AIMPSkinIndex.windowCounters`).
        private func followWindows(of name: String, at value: Int) {
            for each in skin.index.windowCounters[name] ?? [] {
                state.override(.visible, of: each.form, to: each.link.shaped(Double(value)) != 0, flow: flow)
            }
        }

        /// Runs the event handler `handler` (a `ScriptableEventHandler` provider, or a script by
        /// name) for `sender`, with a mouse event's `arguments`. True when a limit stopped it (and
        /// what it did was undone).
        @discardableResult
        func handle(_ handler: String, sender: String, arguments: [String: Double] = [:]) -> Bool {
            guard let program = program(skin.index.providers[handler]?.script ?? handler) else { return false }
            return stopsOnLimit { try atomically { _ = try run(program, sender: sender, arguments: arguments) } }
        }

        /// Whether `body` stopped on the request's budget (its steps or its text work), so it runs
        /// again on a later one. A per-run cap (the call depth, a text's length) stops it the same
        /// way every time: like any other failure (a script error), it is not retried, which would
        /// re-run it every pass of every tick and spend the budget the other scripts run on.
        private func stopsOnLimit(_ body: () throws -> Void) -> Bool {
            do { try body(); return false } catch is Budget.Spent { return budget.isSpent } catch { return false }
        }

        // MARK: - Running

        /// Counter `name`'s script on `position`, guarded against the counter's own moves while it
        /// runs; its `State` after is the counter's position. `Self` is the counter (Soot's tints read
        /// `Self.Get('Module')`).
        private func runCounter(_ name: String, _ program: Program, at position: Double) throws {
            guard !runningCounters.contains(name) else { return }
            runningCounters.insert(name)
            defer { runningCounters.remove(name) }
            // One call deeper on the budget, its block too: counters whose blocks move each other
            // stop at the depth limit rather than running the stack out.
            let after = try budget.nested { try atomically { try run(program, sender: name, statePosition: position) } }
            state.script[name].counter = AIMPSkinFormat.integer(after)
        }

        /// `program` once: its block, then `Execute` with the event's parameters (`State` at
        /// `statePosition`, `Sender`, `Arguments`). Returns `State` after the run. A nested run (a
        /// handler a script executes) is one call deeper on the budget.
        @discardableResult
        func run(_ program: Program, sender: String = "", arguments: [String: Double] = [:],
                 statePosition: Double = 0) throws -> Double {
            try Run(engine: self, program: program, sender: sender, arguments: arguments).execute(statePosition: statePosition)
        }

        /// `body`, what it asks of the player dropped when `drop` holds (a run that only sets the
        /// skin up, as it loads, or a visualization handler, which only animates).
        private func droppingRequests(if drop: Bool = true, _ body: () -> Void) {
            let asked = (actions, eqWrites, host)
            body()
            if drop { (actions, eqWrites, host) = asked }
        }

        /// `body`, all or nothing: when it throws, what it set and asked for is undone.
        private func atomically<T>(_ body: () throws -> T) throws -> T {
            let saved = (state, actions, eqWrites, host)
            do {
                return try body()
            } catch {
                (state, actions, eqWrites, host) = saved
                throw error
            }
        }

        // MARK: - What the scripts ask of the player

        func ask(_ command: AIMPSkinCommand) {
            actions.append(command)
            host.player.readBack(command)
        }

        /// AIMP's EQ band `aimp`, 0–1, on NullPlayer band `band`: the band is asked for once, at the
        /// mean of the AIMP bands written to it.
        func setEqualizer(band: Int, aimp: Int, to value: Double) throws {
            // A ten-band EQ has no band between two of AIMP's, so a script's write to one held by a
            // control of the skin is that control's (-Flo-4K's sliders on AIMP's bands 0, 3, 5…19 and
            // its script filling 1, 2, 4…18: averaged in, each slider's band sank on every run).
            if skin.index.isBandHeldByControl(band, writtenAs: aimp, player: flow.host.player) { return }
            eqWrites[band, default: [:]][aimp] = value
            let values = eqWrites[band]?.values.map { $0 } ?? []
            try replace(.equalizerBand(band), with: values.reduce(0, +) / Double(values.count))
        }

        /// Asks for `provider` at `value` in place of what was asked of it before. The queue is scanned
        /// for what it replaces, charged a byte an action, as text is: a loop writing a value past a long
        /// queue of other asks would otherwise scan it quadratically, uncharged.
        func replace(_ provider: AIMPSkinProvider, with value: Double) throws {
            try budget.charge(actions.count)
            actions.removeAll { if case .set(provider, _) = $0 { true } else { false } }
            actions.append(.set(provider, value))
        }

        // MARK: - Animators

        /// Animators that gate on their own frame, or that a script set, step on their interval
        /// (backwards while reversed) while their gate is open (a cone runs from 0 until `Value < 3` closes it).
        private func stepAnimators() {
            let flow = self.flow
            for animator in skin.index.animatorList {
                guard let name = animator.name else { continue }
                let bindings = animator.bindings
                guard state.animation[name].frame != nil || bindings.links.contains(where: { $0.source == name }) else { continue }
                // One bound to a counter is on the counter's position, and its steps move the counter
                // (Technics SL-1200's tonearm: `Frames_Counter` drops it in, then a script sets it).
                let counter = bindings.all("AnimationFrameIndex").first { $0.expression == nil }
                    .flatMap(\.source).flatMap { skin.index.counterModule($0) != nil ? $0 : nil }
                let frame = counter.map { AIMPSkinFormat.integer(flow.value($0, "Position")) } ?? state.animation[name].frame ?? 0
                state.animation[name].frame = frame
                // A frame a script set outside a frame (a click's handler, which has no clock) waits
                // its interval from this frame (`HostBridge`'s `FrameIndex`), not from clock 0.
                if state.animation[name].stepped == .infinity { state.animation[name].stepped = host.feedback.clock }
                // A gate on its own frame reads the frame it is on now.
                if let gate = bindings["Accessibility"] {
                    let open = gate.source == name ? gate.shaped(Double(frame)) : flow.value(of: gate)
                    if open == 0 { continue }
                }
                let frames = max(1, skin.image(animator.picture, links: state.script.resourceLinks)?.frameCount ?? 1)
                // Its interval and direction as the clock's frame reads them, a binding first.
                let pace = flow.animatorPace(animator)
                guard let asked = pace.interval,
                      host.feedback.clock - (state.animation[name].stepped ?? 0) >= AIMPSkinFormat.tickedInterval(max(1, asked)) else { continue }
                state.animation[name].stepped = host.feedback.clock
                // Reduced first, so a script's `Int.max` or negative frame wraps rather than traps; back one
                // while reversed.
                let next = ((frame % frames + frames) % frames + (pace.reversed ? frames - 1 : 1)) % frames
                state.animation[name].frame = next
                if let counter { state.script[counter].counter = next }
            }
        }
    }
}
