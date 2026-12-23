import XCTest
@testable import NullPlayer

/// A form's `Active` is whether its window is the key one (`AIMPSkinHostState.keyForm`), as Delphi's
/// `TForm.Active`: AIMP 5.40 opens Analogue with its main window active and its playlist in it
/// (ad-repo/nullplayer#1121). As the skin loads, no form is active yet.
@MainActor
final class AIMPSkinFormActiveTests: XCTestCase {
    /// The main form's and a companion's `Active`, in any case, read the key window; an item's
    /// `Active` is still its visibility.
    func testAFormsActiveIsWhetherItsWindowIsKey() throws {
        let skin = try Self.skin()
        let names = skin.index.names
        XCTAssertEqual(AIMPSkinSource(AIMPFormRole.mainForm, "Active", names: names), .formActive(AIMPFormRole.mainForm))
        XCTAssertEqual(AIMPSkinSource("TrayForm", "Active", names: names), .formActive("TrayForm"))
        XCTAssertEqual(AIMPSkinSource("TrayForm", "active", names: names), .formActive("TrayForm"), "the pin in either case")
        XCTAssertEqual(AIMPSkinSource("Panel", "Active", names: names), .item("Panel"), "an item is no form")

        func reads(keyForm: String?) -> [Double] {
            var host = AIMPSkinHostState(player: .probe)
            host.keyForm = keyForm
            let flow = AIMPSkinDataflow(skin: skin, host: host, state: AIMPSkinState())
            return [AIMPFormRole.mainForm, "TrayForm"].map { flow.value(AIMPSkinSource($0, "Active", names: names)) }
        }
        XCTAssertEqual(AIMPSkinHostState(player: .probe).keyForm, AIMPFormRole.mainForm, "with no window, the main form's, as AIMP opens")
        XCTAssertEqual(reads(keyForm: AIMPFormRole.mainForm), [1, 0])
        XCTAssertEqual(reads(keyForm: "TrayForm"), [0, 1])
        XCTAssertEqual(reads(keyForm: nil), [0, 0], "NullPlayer behind another app")
    }

    /// Analogue's placement scripts, bound to the main form's and the tray form's `Active`: as the
    /// skin loads neither form is active, so both run, the tray's last; then the main window opens
    /// active and its script runs again, taking the list back, in the load job. A companion coming
    /// to the front runs its own.
    func testAsTheSkinLoadsNoFormIsActiveThenTheMainFormIs() throws {
        let skin = try Self.skin()
        var loading = AIMPSkinHostState(player: .probe)
        loading.keyForm = nil
        let load = AIMPSkinScript.Engine(skin: skin, host: loading, state: AIMPSkinState())
        load.loaded()
        XCTAssertEqual(load.state.script.variables["where"], "tray", "both ran as the skin loaded, the tray's last")

        let host = AIMPSkinHostState(player: .probe)
        let loaded = AIMPSkinScript.perform([.load], skin: skin, host: host, state: AIMPSkinState()).state
        XCTAssertEqual(loaded.script.variables["where"], "main", "the main window opened active")
        let frame = AIMPSkinScript.perform([.frame], skin: skin, host: host, state: loaded).state
        XCTAssertEqual(frame.script.variables["where"], "main")

        var trayHost = host
        trayHost.keyForm = "TrayForm"
        let tray = AIMPSkinScript.perform([.frame], skin: skin, host: trayHost, state: frame).state
        XCTAssertEqual(tray.script.variables["where"], "tray", "the tray window brought to the front")
    }

    /// Loaded with no skin window the key one (the skin switched from the menu bar over another
    /// window, NullPlayer launched behind another app), the main window still opens active, as AIMP's
    /// does: Analogue's list is in it, and stays there as the frame after reads no window active.
    func testLoadedWithNoSkinWindowKeyTheMainFormStillOpensActive() throws {
        let skin = try Self.skin()
        var host = AIMPSkinHostState(player: .probe)
        host.keyForm = nil
        let loaded = AIMPSkinScript.perform([.load], skin: skin, host: host, state: AIMPSkinState()).state
        let frame = AIMPSkinScript.perform([.frame], skin: skin, host: host, state: loaded).state
        XCTAssertEqual(frame.script.variables["where"], "main")
    }

    /// The main window opening active is still the load: what the scripts it runs again ask of the
    /// player is dropped, as on the load's first run (no Play as the skin loads); the same script run
    /// later, as the main window goes behind another app, asks.
    func testTheMainWindowOpeningAsksNothingOfThePlayer() throws {
        let skin = try Self.skin()
        let host = AIMPSkinHostState(player: .probe)
        let load = AIMPSkinScript.perform([.load], skin: skin, host: host, state: AIMPSkinState())
        XCTAssertEqual(load.state.script.variables["where"], "main", "the main form's script ran as its window opened")
        XCTAssertTrue(load.outcomes.allSatisfy { $0.commands.isEmpty }, "asked \(load.outcomes.map(\.commands))")

        var away = host
        away.keyForm = nil
        let behind = AIMPSkinScript.perform([.frame], skin: skin, host: away, state: load.state)
        XCTAssertFalse(behind.outcomes.allSatisfy { $0.commands.isEmpty }, "the main window going behind another app asks")
    }

    /// The deck is first measured as if its window were key, wherever the key window is, so it is measured
    /// again with the one that is: loaded behind another app, it kept the active look's crop (#1161).
    func testTheDeckMeasuresAgainAfterItsFirstMeasure() throws {
        let view = AIMPSkinMainView()
        view.scheduler.timing = .probe(clock: nil)
        let runtime = AIMPSkinRuntime(skin: try Self.skin(), player: .probe)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        XCTAssertTrue(view.hasMeasured)
        XCTAssertTrue(view.contentDirty, "the next frame measures")
        view.render(clock: 0)
        XCTAssertFalse(view.contentDirty, "once")
    }

    /// A main form with an item `Panel`, a companion `TrayForm`, and two scripted counters each
    /// bound to one form's `Active` and writing where it put the list.
    private static func skin() throws -> AIMPSkin {
        func placing(_ name: String, on form: String) -> String {
            """
            <provider name="\(name)" class="ScriptableOperatorCounter"><properties><property name="Script" value="\(name)"/>
              <property name="Module" value="2"/>
              <property name="Bindings"><link Source="\(form)" SourcePin="Active" TargetPin="Position"/></property></properties></provider>
            """
        }
        // The main form's also asks the player to play, as a skin's script may.
        func program(_ value: String, plays: Bool = false) -> String {
            let play = #"<callstmt><dsgn><node text="FindObject"/><expr><string text="'acPlayerPlay'"/></expr><node text="Execute"/></dsgn></callstmt>"#
            return "<program><procedure><name text=\"Execute\"/><compoundstmt>"
                + AIMPSkinScriptTests.assign("Where", "<string text=\"'\(value)'\"/>") + (plays ? play : "")
                + "</compoundstmt></procedure></program>"
        }
        return try AIMPSkinScriptTests.skin(
            form: #"<layout><items><item name="Panel"/></items></layout>"#,
            entries: [("TrayForm.xml", #"<form name="TrayForm"/>"#)],
            scripts: ["PlaceOnMain": program("main", plays: true), "PlaceOnTray": program("tray")],
            schema: #"<forms><form name="TrayForm" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/></properties></form></forms>"#
                + "<providers>\(placing("PlaceOnMain", on: AIMPFormRole.mainForm))\(placing("PlaceOnTray", on: "TrayForm"))</providers>")
    }
}
