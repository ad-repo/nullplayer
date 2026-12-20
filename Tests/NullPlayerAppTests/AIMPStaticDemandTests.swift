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
            // One read: the digest names the bytes the load reads, not a file replaced after hashing.
            let data = try? Data(contentsOf: url, options: .mappedIfSafe)
            let digest = data.map { AIMPCorpusLoadTests.sha256($0) } ?? "unreadable"
            let started = Date()
            var counts: [Row: Int] = [:]
            do {
                guard let data else { throw AIMPSkinFinding(.notAnArchive, "'\(url.lastPathComponent)' cannot be read.") }
                guard data.count <= AIMPSkinPolicy.fileBytes else {
                    throw AIMPSkinFinding(.fileTooLarge, "\(data.count) bytes, more than \(AIMPSkinPolicy.fileBytes).")
                }
                let skin = try AIMPSkinLoader.load(data: data)
                counts[Row(kind: "load", feature: "ok", implemented: "yes"), default: 0] += 1
                Self.features(of: skin) { counts[$0, default: 0] += 1 }
            } catch {
                counts[Row(kind: "load", feature: "failed", implemented: "no"), default: 0] += 1
            }
            let ms = Int(Date().timeIntervalSince(started) * 1_000)
            let clean = { (text: String) in text.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }
            // The archive's name is escaped (`\\`, `\t`, `\n`) so a name with a tab stays one field;
            // scripts/aimp_feature_index.sh decodes it.
            let name = url.lastPathComponent.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\n", with: "\\n")
            for (row, count) in counts.sorted(by: { ($0.key.kind, $0.key.feature) < ($1.key.kind, $1.key.feature) }) {
                lines.append(([name] + [digest, String(ms), row.kind, row.feature, row.implemented, String(count)].map(clean))
                    .joined(separator: "\t"))
            }
        }
        try (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }

    /// A key on a player pin counts as answered only where its control presses it: a read-only display
    /// of the same pin (`DisplayValue`) reads 0 here, so it stays unanswered.
    @MainActor func testAPlayerKeyIsCreditedOnlyWhereTheControlPressesIt() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls>
            <control class="Button" name="Curve"><properties>
              <property name="Bindings"><link Source="prvEqualizer" SourcePin="Curve" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="20,20"/></properties></control>
            <control class="TextDisplayEx" name="CurveText"><properties>
              <property name="Bindings"><link Source="prvEqualizer" SourcePin="Curve" TargetPin="DisplayValue"/></property>
              <property name="PlaceInfo" margins="0,30,0,0" Size="100,20"/></properties></control>
          </controls>
        </item></items></layout>
        """)
        var rows: [Row] = []
        Self.features(of: skin) { rows.append($0) }
        let curve = rows.filter { $0.kind == "provider" && $0.feature == "prvEqualizer.Curve" }
        XCTAssertTrue(curve.contains(Row(kind: "provider", feature: "prvEqualizer.Curve", implemented: "yes")),
                      "the button's key opens the equalizer")
        XCTAssertTrue(curve.contains(Row(kind: "provider", feature: "prvEqualizer.Curve", implemented: "no")),
                      "the display reads the pin, which is not modelled")
    }

    /// A form the skin opens no window for is answered where NullPlayer's own window serves it (a
    /// library form, by its lists: NullPlayer's library window; a lyrics form: its Lyrics window), and
    /// not where none does (quick file info).
    func testAFormNullPlayersWindowServesIsAnswered() throws {
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item></items></layout>"#
        let library = #"<layout><items><item name="Lists"/></items><controls><control name="Table" link="MLTable"/></controls></layout>"#
        let lyrics = #"<layout><items><item name="Words"/></items></layout>"#
        let card = #"<layout><items><item name="Card"/></items></layout>"#
        let schema = #"<schema><forms><form name="MusicLibraryFrame" master="AIMPMainForm"/><form name="LyricsForm" master="AIMPMainForm"/><form name="QFIForm" master="AIMPMainForm"/></forms></schema>"#
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema),
                                                                       ("MusicLibraryFrame.xml", library), ("LyricsForm.xml", lyrics),
                                                                       ("QFIForm.xml", card)]))
        var rows: [Row] = []
        Self.features(of: skin) { rows.append($0) }
        XCTAssertEqual(Set(rows.filter { $0.kind == "form" }),
                       [Row(kind: "form", feature: "aimpmainform", implemented: "yes"),
                        Row(kind: "form", feature: "musiclibraryframe", implemented: "yes"),
                        Row(kind: "form", feature: "lyricsform", implemented: "yes"),
                        Row(kind: "form", feature: "qfiform", implemented: "no")])
    }

    /// A script's `FindObject('prvEqualizer')` is the script bridge's equalizer object, answered; a
    /// provider NullPlayer lacks (`prvScrobbler`), found the same way, is not.
    @MainActor func testAScriptsEqualizerObjectIsCredited() throws {
        let skin = try AIMPSkinScriptTests.skin(scripts: ["Tone": """
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPSkinScriptTests.set("prvEqualizer", "BandValue1", "6"))
          \(AIMPSkinScriptTests.set("prvScrobbler", "Position", "6"))
        </compoundstmt></procedure></program>
        """])
        var rows: [Row] = []
        Self.features(of: skin) { rows.append($0) }
        XCTAssertEqual(rows.filter { $0.kind == "provider" }.sorted { $0.feature < $1.feature },
                       [Row(kind: "provider", feature: "prvEqualizer", implemented: "yes"),
                        Row(kind: "provider", feature: "prvScrobbler", implemented: "no")])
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
        // reads 0), or a control moves it or shows it (`moves`, `FileInfo`), or a key on it does
        // something (`keyed`).
        func provider(_ source: String, _ pin: String?, read: AIMPSkinSource, moved: Bool = false, keyed: Bool = false) {
            var answered = moved || pin == "FileInfo"
            if case .value = read {} else { answered = true }
            // A key on one of the player's pins the maintainer gave a function, where the control's input
            // uses it (`Input.playerKey`): a read-only link or a script's read of the pin does not.
            if keyed { answered = true }
            emit(Row(kind: "provider", feature: pin.map { "\(source).\($0)" } ?? source, implemented: yes(answered)))
        }
        func link(_ link: AIMPSkinLink, keyed: Bool = false) {
            guard let source = link.source else { return }
            if isPlayerName(source, "ac") { action(source) }
            else if isPlayerName(source, "prv") { provider(source, link.pin, read: link.read, keyed: keyed) }
            else if isPlayerName(source, "pm") { menu(source, index.menuNames.contains(source) ? .custom(source) : AIMPSkinPopup(source)) }
        }
        // A call is named with its `()`, so `%Time` (a field) and `%time(…)` (a call) are two rows.
        func template(_ text: String?) {
            for field in AIMPSkinTemplate.fieldNames(in: text ?? "") where !field.name.isEmpty {
                emit(Row(kind: "field", feature: field.isCall ? "\(field.name)()" : field.name, implemented: yes(AIMPSkinTemplate.knows(field))))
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
            // A knob's, slider's or EQ band's `Action` link is the provider it moves, and only the first
            // `Action` link is: `Input` reads its movement from that one (`bindings["Action"]`).
            let movesLink = control.bindings.links.firstIndex { $0.target == "Action" }
            // A link whose player key the control's press or right click runs (`Input.playerKey`).
            let keys = [control.input.press, control.input.rightClick]
            func keyed(_ each: AIMPSkinLink) -> Bool {
                guard let source = each.source, let key = AIMPSkinControl.Input.playerKey(source, each.pin) else { return false }
                return keys.contains(key)
            }
            for (position, each) in control.bindings.links.enumerated() {
                if each.target == "Action", let source = each.source, isPlayerName(source, "prv") {
                    provider(source, each.pin, read: each.read, moved: position == movesLink && Self.moves(control.input.moves),
                             keyed: keyed(each))
                } else if each.target == "Waveform", each.source == "prvPlayingFileInfo" {
                    // A seek bar drawing the track's waveform (`AIMPSkinLayout+Controls`).
                    provider("prvPlayingFileInfo", each.pin, read: each.read, moved: true)
                } else if each.target == "DisplayValue", drawsItself(control.kind), let source = each.source, isPlayerName(source, "prv") {
                    // A display NullPlayer draws from its own player (a spectrum, the EQ curve, the
                    // cover): what its `DisplayValue` link names is answered by the control.
                    provider(source, each.pin, read: each.read, moved: true)
                } else {
                    link(each, keyed: keyed(each))
                }
            }
            control.gates.forEach { link($0) }
            // A `PopupMenu` handler's menu; one a binding names is its link's (`link`). A format with no
            // markup (AIMP 3.0, AIMP 2) keeps only the menu it resolved to.
            let named = control.markup.map { AIMPSkinControl.Input.Handlers($0.node.properties).popupMenu } ?? nil
            var opened = false
            if named != nil || control.markup == nil {
                for kind in [control.input.press, control.input.rightClick] {
                    if case .menu(let popup)? = kind { menu(named, popup); opened = true }
                }
            }
            // A named `PopupMenu` the input does not open (a `ContextMenu` action takes the right click)
            // is still a menu the skin names, and NullPlayer does not open it.
            if let named, !opened { emit(Row(kind: "menu", feature: named, implemented: "no")) }
            // A key that acts but says nothing when hovered: AIMP's own hint is the action's title.
            if case .action(let action)? = control.input.press, control.input.hint == nil {
                emit(Row(kind: "hint", feature: "\(action)", implemented: "no"))
            }
            switch control.text.display {
            case .template(let text), .file(let text): template(text)
            case .concatenation(_, let text):
                // Without a template of its own a concatenator shows its first input (`%TextValue1`), a default
                // no skin wrote: only an authored template counts.
                if control.bindings["DisplayValue"]?.source.flatMap({ index.providers[$0]?.template }) != nil { template(text) }
            case .number(_, let text): template(text)
            case .caption, .none: break
            }
            // A running line with no template of its own shows AIMP's, which the skin does not ask for.
            if control.text.running != AIMPSkinControl.Text.defaultRunning { template(control.text.running) }
            control.controls.forEach(walk)
        }
        func walk(_ item: AIMPSkinItem) {
            item.bindings.links.forEach { link($0) }
            item.gates.forEach { link($0) }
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
        // The archive names its entries in lower case. A form the skin opens no window for is still
        // answered where one of NullPlayer's own windows serves it: its library window for a form
        // holding the library's lists (`AIMPSkinLoader.role(of:)`), and the windows `AIMPFormRole.windowStand`
        // names, read by the form's name as `Schema.xml` spells it (roles are read case-sensitively).
        let opened = Set(([AIMPFormRole.mainForm] + skin.companions.map(\.name)).map { $0.lowercased() })
        let formsAreMarkup = skin.archive.format != .acsp && skin.archive.entries["main.ini"] == nil
        let documents = AIMPSkinDocuments(skin.archive)
        let spelt = Dictionary((documents.node("Schema.xml")?.child("forms")?.children("form") ?? []).compactMap { $0["name"] }
            .map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        func served(_ name: String) -> Bool {
            if let form = documents.node(name + ".xml"), AIMPSkinLoader.role(of: form) == .library { return true }
            return AIMPFormRole(spelt[name] ?? name).windowStand != nil
        }
        for entry in skin.archive.entries.keys where formsAreMarkup && entry.hasSuffix(".xml") {
            let name = String(entry.dropLast(4))
            guard name != "schema", !name.contains(".") else { continue }
            emit(Row(kind: "form", feature: name, implemented: yes(opened.contains(name) || served(name))))
        }
        // The skin's own menus' items, which do what the same binding on a key does.
        func walk(_ item: AIMPSkinCustomMenu.Item) {
            switch item.press {
            case .action(let named)?: action("\(named)")
            case .menu(let popup)?: menu(nil, popup)
            default: break
            }
            item.state.map { link($0) }
            item.items.forEach(walk)
        }
        index.customMenus.values.forEach { $0.items.forEach(walk) }
        for provider in index.providers.values {
            provider.bindings.links.forEach { link($0) }
            // A concatenator's default template (`%TextValue1`, `AIMPSkinIndex.Provider.defaultTemplate`) is no skin's.
            if provider.kind == .concatenator, let text = provider.template { template(text) }
        }
        // A skin's scripts share their globals (Soot's `g_ScalingMain`) and `Schema.xml`'s variables
        // (its `gc_Shadows`), so a bare name any of them declares is a variable in all.
        let shared = skin.scripts.programs.values.reduce(into: ScriptWalk.constants.union(index.variables.keys.map { $0.lowercased() })) {
            $0.formUnion(ScriptWalk.variables(of: $1))
        }
        for program in skin.scripts.programs.values {
            ScriptWalk.run(skin: skin, program: program, shared: shared, action: action, provider: { provider($0, $1, read: $2) },
                           template: { template($0) }, emit: emit)
        }
    }

    /// Whether a knob's `moves` moves a provider NullPlayer models: a named one it does not (`.named`) moves nothing.
    static func moves(_ moves: AIMPSkinControl.Input.Moves?) -> Bool {
        switch moves {
        case .provider(let moved?)?: if case .named = moved { false } else { true }
        case .provider(nil)?, nil: false
        case .equalizerBand?: true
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
    /// The bare names this scope can read as variables: the shared ones, and its own and its callers'
    /// (scopes are dynamic: a routine reads its caller's locals), so a call is one only when none binds it.
    let variables: Set<String>
    let action: (String) -> Void
    let provider: (String, String?, AIMPSkinSource) -> Void
    let template: (String) -> Void
    /// A routine this scope calls, by its index in `program.routines`.
    let called: (Int) -> Void
    let emit: (AIMPStaticDemandTests.Row) -> Void

    /// FastScript's constants, which compile as names.
    static let constants: Set<String> = ["true", "false", "nil"]

    /// Every name a scope declares, assigns or loops over, its declarations and body: a bare one of these
    /// is a variable, not a call.
    private static func variables(declared: [Script.Declaration], body: Script.Statement?) -> Set<String> {
        var names: Set<String> = []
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
        declared.forEach(declare)
        body.map(statement)
        return names
    }

    /// The names a program declares at its level, its `Execute` state name included.
    static func variables(of program: Script.Program) -> Set<String> {
        variables(declared: program.declarations, body: program.block).union([program.stateName])
    }

    /// The names a routine declares or reads as its own: its parameters, declarations and body.
    static func variables(of routine: Script.Routine) -> Set<String> {
        variables(declared: routine.declarations, body: routine.body)
            .union(routine.parameters.map { $0.name.lowercased() })
    }

    /// Walks the program's block and each routine. A routine sees the shared names, its own, and those of
    /// every routine that can call it (transitively): a name none of them binds is an unresolved call.
    static func run(skin: AIMPSkin, program: Script.Program, shared: Set<String>, action: @escaping (String) -> Void,
                    provider: @escaping (String, String?, AIMPSkinSource) -> Void, template: @escaping (String) -> Void,
                    emit: @escaping (AIMPStaticDemandTests.Row) -> Void) {
        // The routines each routine calls, from a pass that emits nothing.
        var callees: [Set<Int>] = []
        for routine in program.routines.indices {
            var found: Set<Int> = []
            ScriptWalk(skin: skin, program: program, variables: [], action: { _ in }, provider: { _, _, _ in },
                       template: { _ in }, called: { found.insert($0) }, emit: { _ in }).run(routine)
            callees.append(found)
        }
        func visible(_ routine: Int?) -> Set<String> {
            guard let routine else { return shared }
            var names = shared, pending = [routine], seen: Set<Int> = []
            while let current = pending.popLast() {
                guard seen.insert(current).inserted else { continue }
                names.formUnion(variables(of: program.routines[current]))
                pending += program.routines.indices.filter { callees[$0].contains(current) }
            }
            return names
        }
        for scope in [nil] + program.routines.indices.map(Optional.some) {
            ScriptWalk(skin: skin, program: program, variables: visible(scope), action: action, provider: provider,
                       template: template, called: { _ in }, emit: emit).run(scope)
        }
    }

    /// Whether a member the census reads as answered: a `with`-less `CopyToClipboard` is a no-op the bridge
    /// drops (`AIMPSkinScript+HostBridge`), and batching changes nothing NullPlayer draws.
    static func answered(_ member: Script.Member) -> Bool {
        !isOther(member) && member != .copyToClipboard
    }

    /// One scope: its declarations' initializers and its body, the routine's or the program's block.
    private func run(_ scope: Int?) {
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
                // The equalizer's object is the script bridge's (`BandValue<n>`, `PreampValue`); any
                // other is read as a knob bound to its `Position` would be.
                if case .equalizer = Script.HostObject(name, in: skin).kind {
                    emit(.init(kind: "provider", feature: name, implemented: "yes"))
                } else {
                    provider(name, nil, AIMPSkinSource(name, "Position", names: skin.index.names))
                }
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
                        // A FileInfo text's format is the fourth argument, a template (`%Chapter`) the host formats;
                        // a format held in a variable is not known here, and is left out.
                        if host == .dataAsText3, pin == "FileInfo", call.arguments.count > 3, let format = literal(call.arguments[3].value) {
                            template(format)
                        }
                    }
                default: break
                }
            case .unresolved where call.arguments.isEmpty && variables.contains(call.key):
                break  // a variable
            case .unresolved where inWith:
                // A method of the `with` object, as `Run.call` takes it.
                let member = Script.Member(call.name)
                scriptMember(call.name, known: Self.answered(member))
            case .unresolved:
                emit(.init(kind: "host-call", feature: call.key, implemented: "no"))
            case .routine(let index): called(index)
            case .builtin: break
            }
            for selector in d.selectors {
                switch selector {
                case .member(let m, let arguments, let subscripts):
                    (arguments + (subscripts ?? [])).forEach { expression($0, inWith: inWith) }
                    scriptMember(Self.name(m), known: Self.answered(m))
                    if m == .executeAction, let name = literal(arguments.first), AIMPStaticDemandTests.isPlayerName(name, "ac") { action(name) }
                case .index(let e): expression(e, inWith: inWith)
                }
            }
        }
        func declaration(_ d: Script.Declaration, inWith: Bool) {
            switch d {
            case .variables(_, let initial?, _): expression(initial, inWith: inWith)
            case .variables(_, nil, _): break
            case .constant(_, let value): expression(value, inWith: inWith)
            }
        }
        func statement(_ s: Script.Statement, inWith: Bool) {
            switch s {
            case .block(let body): body.forEach { statement($0, inWith: inWith) }
            case .repeatLoop(let body, let condition):
                // The `until` condition runs after each pass, so it is walked as the body is.
                body.forEach { statement($0, inWith: inWith) }
                expression(condition, inWith: inWith)
            case .assign(_, let e): expression(e, inWith: inWith)
            case .assignElement(_, let i, let e): expression(i, inWith: inWith); expression(e, inWith: inWith)
            case .assignProperty(let d, _, let e): designator(d, inWith: inWith); expression(e, inWith: inWith)
            case .call(let d): designator(d, inWith: inWith)
            case .attempt(let body, let except, let finally):
                (body + (except ?? []) + (finally ?? [])).forEach { statement($0, inWith: inWith) }
            case .select(let e, let branches, let otherwise):
                expression(e, inWith: inWith)
                // A branch's labels are expressions the runtime evaluates when it reaches the branch.
                for branch in branches {
                    branch.labels.forEach { member($0, inWith: inWith) }
                    branch.body.forEach { statement($0, inWith: inWith) }
                }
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
            case .declare(let d): declaration(d, inWith: inWith)
            case .exit: break
            }
        }
        // Declarations' initializers run in their scope, as statements do.
        let declarations = scope.map { program.routines[$0].declarations } ?? program.declarations
        let body = scope.map { program.routines[$0].body } ?? program.block
        declarations.forEach { declaration($0, inWith: false) }
        body.map { statement($0, inWith: false) }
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
