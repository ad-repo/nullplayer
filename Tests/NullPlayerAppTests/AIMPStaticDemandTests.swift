import XCTest
@testable import NullPlayer

/// The static feature index of the AIMP corpus: what each skin asks of the player, read without
/// running it, one row per (skin, kind, feature) with whether NullPlayer answers it. Opt-in through
/// `AIMP_FEATURES_OUT`, so a plain `swift test` does not load the corpus a second time; run it through
/// `scripts/aimp_feature_index.sh` (`skills/aimp-skin-guide/reference/harness.md` § *Corpus
/// measurement*). `implemented` calls the engine where it has the answer (`AIMPAction.isHandled`,
/// `AIMPSkinPopup`, `AIMPSkinTemplate.knows`, a link's resolved `AIMPSkinSource`); the rest are this
/// index's own rules, each naming the app code it follows (which displays draw themselves, what a
/// moved control answers, which forms open), checked against the corpus and the oracle in
/// `harness.md` § *Harness checks*, not by the compiler. Static demand is an upper bound: a feature
/// a skin names may never be reached.
final class AIMPStaticDemandTests: XCTestCase {
    struct Row: Hashable {
        let kind: String
        let feature: String
        let implemented: String
    }

    func testWritesTheCorpusFeatureIndex() throws {
        guard let out = ProcessInfo.processInfo.environment["AIMP_FEATURES_OUT"] else {
            throw XCTSkip("Set AIMP_FEATURES_OUT to write the AIMP static feature index.")
        }
        // ponytail: one process loads the corpus in turn (~3 min for 797 skins, 9 GB); shard it
        // with wal_run_shards if the corpus grows past a quarter-hour run.
        var lines = ["skin\tsha256\tload_ms\tkind\tfeature\timplemented\tcount"]
        for url in try AIMPCorpusLoadTests.installedSkins() {
            let digest = try AIMPCorpusLoadTests.sha256(of: url)
            let started = Date()
            var counts: [Row: Int] = [:]
            do {
                let skin = try AIMPSkinLoader.load(contentsOf: url)
                counts[Row(kind: "load", feature: "ok", implemented: "yes"), default: 0] += 1
                Self.features(of: skin) { counts[$0, default: 0] += 1 }
            } catch {
                counts[Row(kind: "load", feature: "failed", implemented: "no"), default: 0] += 1
            }
            let ms = Int(Date().timeIntervalSince(started) * 1_000)
            let clean = { (text: String) in text.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }
            for (row, count) in counts.sorted(by: { ($0.key.kind, $0.key.feature) < ($1.key.kind, $1.key.feature) }) {
                lines.append([url.lastPathComponent, digest, String(ms), row.kind, row.feature, row.implemented, String(count)]
                    .map(clean).joined(separator: "\t"))
            }
        }
        try (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }

    /// `ac…` and `prv…` names, AIMP's actions and providers: the prefix, then a capital.
    static func isPlayerName(_ name: String, _ prefix: String) -> Bool {
        name.hasPrefix(prefix) && name.dropFirst(prefix.count).first?.isUppercase == true
    }

    private static func drawsItself(_ kind: AIMPControlClass) -> Bool {
        switch kind {
        case .spectrum, .visualization, .waveForm, .waveform, .equalizer, .coverArt, .spectrogram: true
        default: false
        }
    }

    /// Each feature use in `skin`, once per control, link, provider or script call that names it.
    static func features(of skin: AIMPSkin, _ emit: @escaping (Row) -> Void) {
        let index = skin.index
        func yes(_ holds: Bool) -> String { holds ? "yes" : "no" }

        func action(_ name: String) { emit(Row(kind: "action", feature: name, implemented: yes(AIMPAction(name)?.isHandled ?? false))) }
        // A provider pin is answered when it resolves to something the dataflow models (anything else
        // reads 0), or a control moves it or shows it (`moves`, `FileInfo`), and is not one of the
        // sound effects NullPlayer lacks.
        func provider(_ source: String, _ pin: String?, read: AIMPSkinSource, moved: Bool = false) {
            var answered = moved || pin == "FileInfo"
            if case .value = read {} else { answered = true }
            if AIMPSkinProvider(source).isSoundEffect { answered = false }
            emit(Row(kind: "provider", feature: pin.map { "\(source).\($0)" } ?? source, implemented: yes(answered)))
        }
        func link(_ link: AIMPSkinLink) {
            guard let source = link.source else { return }
            if isPlayerName(source, "ac") { action(source) }
            else if isPlayerName(source, "prv") { provider(source, link.pin, read: link.read) }
            else if isPlayerName(source, "pm") { menu(source, index.menuNames.contains(source) ? .custom(source) : AIMPSkinPopup(source)) }
        }
        func template(_ text: String?) {
            for name in AIMPSkinTemplate.fieldNames(in: text ?? "") where !name.isEmpty {
                emit(Row(kind: "field", feature: name, implemented: yes(AIMPSkinTemplate.knows(name))))
            }
        }
        func menu(_ name: String?, _ popup: AIMPSkinPopup?) {
            let implemented: String
            switch popup {
            case .custom?: implemented = "yes"  // the skin builds it (`CustomContextMenu`)
            case .unavailable?: implemented = "no"
            case nil: implemented = "player-menu"  // NullPlayer's own player menu opens in its place
            case _?: implemented = "yes"
            }
            emit(Row(kind: "menu", feature: name ?? popup.map { "\($0)" } ?? "(unnamed)", implemented: implemented))
        }

        func walk(_ control: AIMPSkinControl) {
            for each in control.bindings.links {
                // A knob's, slider's or EQ band's `Action` link is the provider it moves.
                if each.target == "Action", let moves = control.input.moves, let source = each.source, isPlayerName(source, "prv") {
                    // A named provider it does not model (`.named`) moves nothing.
                    let moved: Bool = switch moves {
                    case .provider(let moved?): if case .named = moved { false } else { true }
                    case .provider(nil): false
                    case .equalizerBand: true
                    }
                    provider(source, each.pin, read: each.read, moved: moved)
                } else if each.target == "Waveform", each.source == "prvPlayingFileInfo" {
                    // A seek bar drawing the track's waveform (`AIMPSkinLayout+Controls`).
                    provider("prvPlayingFileInfo", each.pin, read: each.read, moved: true)
                } else if each.target == "DisplayValue", drawsItself(control.kind), let source = each.source, isPlayerName(source, "prv") {
                    // A display NullPlayer draws from its own player (a spectrum, the EQ curve, the
                    // cover): what its `DisplayValue` link names is answered by the control.
                    provider(source, each.pin, read: each.read, moved: true)
                } else {
                    link(each)
                }
            }
            control.gates.forEach(link)
            // A `PopupMenu` handler's menu; one a binding names is its link's (`link`). A format with no
            // markup (AIMP 3.0, AIMP 2) keeps only the menu it resolved to.
            let named = control.markup.map { AIMPSkinControl.Input.Handlers($0.node.properties).popupMenu } ?? nil
            if named != nil || control.markup == nil {
                for kind in [control.input.press, control.input.rightClick] {
                    if case .menu(let popup)? = kind { menu(named, popup) }
                }
            }
            // A key that acts but says nothing when hovered: AIMP's own hint is the action's title.
            if case .action(let action)? = control.input.press, control.input.hint == nil {
                emit(Row(kind: "hint", feature: "\(action)", implemented: "no"))
            }
            switch control.text.display {
            case .template(let text), .file(let text), .concatenation(_, let text): template(text)
            case .number(_, let text): template(text)
            case .caption, .none: break
            }
            // A running line with no template of its own shows AIMP's, which the skin does not ask for.
            if control.text.running != AIMPSkinControl.Text.defaultRunning { template(control.text.running) }
            control.controls.forEach(walk)
        }
        func walk(_ item: AIMPSkinItem) {
            item.bindings.links.forEach(link)
            item.gates.forEach(link)
            item.controls.forEach(walk)
            item.items.forEach(walk)
        }
        for form in [index.form(nil)] + skin.companions.map({ index.form($0.name) }) {
            form.map(walk)
        }
        // Each form document, opened or not (the tray mini player, the quick file info card, a
        // lyrics window): one row for the window, not one for each control in a window never shown.
        // AIMP 2 skins and AIMP 3.0's `.acs3` (a `main.ini`) have their own readers, which build the
        // windows from their documents (`mainlayout`, `MainFrame`): no form rows for them.
        // The archive names its entries in lower case.
        let opened = Set(([AIMPFormRole.mainForm] + skin.companions.map(\.name)).map { $0.lowercased() })
        let formsAreMarkup = skin.archive.format != .acsp && skin.archive.entries["main.ini"] == nil
        for entry in skin.archive.entries.keys where formsAreMarkup && entry.hasSuffix(".xml") {
            let name = String(entry.dropLast(4))
            guard name != "schema", !name.contains(".") else { continue }
            emit(Row(kind: "form", feature: name, implemented: yes(opened.contains(name))))
        }
        // The skin's own menus' items, which do what the same binding on a key does.
        func walk(_ item: AIMPSkinCustomMenu.Item) {
            switch item.press {
            case .action(let named)?: action("\(named)")
            case .menu(let popup)?: menu(nil, popup)
            default: break
            }
            item.state.map(link)
            item.items.forEach(walk)
        }
        index.customMenus.values.forEach { $0.items.forEach(walk) }
        for provider in index.providers.values {
            provider.bindings.links.forEach(link)
            if provider.kind == .concatenator { template(provider.template ?? AIMPSkinIndex.Provider.defaultTemplate) }
        }
        // A skin's scripts share their globals (Soot's `g_ScalingMain`) and `Schema.xml`'s variables
        // (its `gc_Shadows`), so a bare name any of them declares is a variable in all.
        let declared = ScriptWalk.constants.union(index.variables.keys.map { $0.lowercased() })
        let variables = skin.scripts.programs.values.reduce(into: declared) { $0.formUnion(ScriptWalk.variables(of: $1)) }
        for program in skin.scripts.programs.values {
            ScriptWalk(skin: skin, program: program, variables: variables, action: action, provider: { provider($0, $1, read: $2) }, emit: emit).run()
        }
    }
}

/// The calls a compiled script makes into the player: host calls, and the names it hands them
/// (`FindObject('acPlayerPlay')`, `BindingsGetDataAsInteger('prvVolume', 'Position')`,
/// `.ExecuteAction('acPlayerStop')`), and the members it calls on what they return.
private struct ScriptWalk {
    typealias Script = AIMPSkinScript
    let skin: AIMPSkin
    let program: Script.Program
    let variables: Set<String>
    let action: (String) -> Void
    let provider: (String, String?, AIMPSkinSource) -> Void
    let emit: (AIMPStaticDemandTests.Row) -> Void

    /// FastScript's constants, which compile as names.
    static let constants: Set<String> = ["true", "false", "nil"]

    /// Every name `program` declares, assigns or loops over: a bare one of these is a variable, not
    /// a call (scopes are dynamic, so any routine's counts).
    static func variables(of program: Script.Program) -> Set<String> {
        var names: Set<String> = [program.stateName]
        func declare(_ declaration: Script.Declaration) {
            switch declaration {
            case .variables(let list, _, _): names.formUnion(list.map { $0.lowercased() })
            case .constant(let name, _): names.insert(name.lowercased())
            }
        }
        func statement(_ s: Script.Statement) {
            switch s {
            case .block(let body), .repeatLoop(let body, _), .whileLoop(_, let body), .with(_, let body): body.forEach(statement)
            case .assign(let name, _), .assignElement(let name, _, _): names.insert(name.lowercased())
            case .loop(let variable, _, _, _, let body): names.insert(variable.lowercased()); body.forEach(statement)
            case .attempt(let body, let except, let finally): (body + (except ?? []) + (finally ?? [])).forEach(statement)
            case .select(_, let branches, let otherwise): branches.flatMap(\.body).forEach(statement); otherwise.map(statement)
            case .conditional(_, let then, let otherwise): then.map(statement); otherwise.map(statement)
            case .declare(let declaration): declare(declaration)
            case .assignProperty, .call, .exit: break
            }
        }
        program.declarations.forEach(declare)
        program.block.map(statement)
        for routine in program.routines {
            names.formUnion(routine.parameters.map { $0.name.lowercased() })
            routine.declarations.forEach(declare)
            routine.body.map(statement)
        }
        return names
    }

    func run() {
        func expression(_ e: Script.Expression, inWith: Bool) {
            switch e {
            case .number, .string: break
            case .set(let members): members.forEach { member($0, inWith: inWith) }
            case .designator(let d): designator(d, inWith: inWith)
            case .unary(_, let operand): expression(operand, inWith: inWith)
            case .binary(_, let a, let b): expression(a, inWith: inWith); expression(b, inWith: inWith)
            }
        }
        func member(_ m: Script.SetMember, inWith: Bool) {
            switch m {
            case .value(let e): expression(e, inWith: inWith)
            case .range(let a, let b): expression(a, inWith: inWith); expression(b, inWith: inWith)
            }
        }
        func literal(_ argument: Script.Expression?) -> String? {
            if case .string(let text)? = argument { return text }
            return nil
        }
        func named(_ name: String) {
            if AIMPStaticDemandTests.isPlayerName(name, "ac") { action(name) } else if AIMPStaticDemandTests.isPlayerName(name, "prv") {
                // Read as a knob bound to its `Position` would be.
                provider(name, nil, AIMPSkinSource(name, "Position", names: skin.index.names))
            }
        }
        func scriptMember(_ name: String, known: Bool) {
            emit(.init(kind: "script-member", feature: name.lowercased(), implemented: known ? "yes" : "no"))
        }
        func designator(_ d: Script.Designator, inWith: Bool) {
            let call = d.head
            call.arguments.forEach { expression($0.value, inWith: inWith) }
            let first = literal(call.arguments.first?.value)
            switch call.target {
            case .host(let host):
                emit(.init(kind: "host-call", feature: call.key, implemented: "yes"))
                switch host {
                case .findObject: first.map(named)
                case .dataAsText, .dataAsText3, .dataAsNumber:
                    if let source = first, AIMPStaticDemandTests.isPlayerName(source, "prv") {
                        let pin = call.arguments.count > 1 ? literal(call.arguments[1].value) : nil
                        provider(source, pin, AIMPSkinSource(source, pin ?? "", names: skin.index.names))
                    }
                default: break
                }
            case .unresolved where call.arguments.isEmpty && variables.contains(call.key):
                break  // a variable
            case .unresolved where inWith:
                // A method of the `with` object, as `Run.call` takes it.
                scriptMember(call.name, known: !Self.isOther(Script.Member(call.name)))
            case .unresolved:
                emit(.init(kind: "host-call", feature: call.key, implemented: "no"))
            case .routine, .builtin: break
            }
            for selector in d.selectors {
                switch selector {
                case .member(let m, let arguments, let subscripts):
                    (arguments + (subscripts ?? [])).forEach { expression($0, inWith: inWith) }
                    scriptMember(Self.name(m), known: !Self.isOther(m))
                    if m == .executeAction, let name = literal(arguments.first), AIMPStaticDemandTests.isPlayerName(name, "ac") { action(name) }
                case .index(let e): expression(e, inWith: inWith)
                }
            }
        }
        func statement(_ s: Script.Statement, inWith: Bool) {
            switch s {
            case .block(let body), .repeatLoop(let body, _): body.forEach { statement($0, inWith: inWith) }
            case .assign(_, let e): expression(e, inWith: inWith)
            case .assignElement(_, let i, let e): expression(i, inWith: inWith); expression(e, inWith: inWith)
            case .assignProperty(let d, _, let e): designator(d, inWith: inWith); expression(e, inWith: inWith)
            case .call(let d): designator(d, inWith: inWith)
            case .attempt(let body, let except, let finally):
                (body + (except ?? []) + (finally ?? [])).forEach { statement($0, inWith: inWith) }
            case .select(let e, let branches, let otherwise):
                expression(e, inWith: inWith)
                branches.flatMap(\.body).forEach { statement($0, inWith: inWith) }
                otherwise.map { statement($0, inWith: inWith) }
            case .conditional(let e, let then, let otherwise):
                expression(e, inWith: inWith)
                then.map { statement($0, inWith: inWith) }
                otherwise.map { statement($0, inWith: inWith) }
            case .loop(_, let from, let to, _, let body):
                expression(from, inWith: inWith); expression(to, inWith: inWith)
                body.forEach { statement($0, inWith: inWith) }
            case .whileLoop(let e, let body): expression(e, inWith: inWith); body.forEach { statement($0, inWith: inWith) }
            case .with(let d, let body): designator(d, inWith: inWith); body.forEach { statement($0, inWith: true) }
            case .declare(.variables(_, let initial?, _)), .declare(.constant(_, let initial)): expression(initial, inWith: inWith)
            case .declare, .exit: break
            }
        }
        program.block.map { statement($0, inWith: false) }
        for routine in program.routines { routine.body.map { statement($0, inWith: false) } }
    }

    static func isOther(_ m: Script.Member) -> Bool {
        if case .other = m { return true }
        return false
    }

    static func name(_ m: Script.Member) -> String {
        if case .other(let name) = m { return name }
        return "\(m)"
    }
}
