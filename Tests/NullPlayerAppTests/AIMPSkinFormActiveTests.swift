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
    /// skin loads neither form is active, so both run, the tray's last; on the next frame the main
    /// form is, and its script runs again, taking the list back. A companion coming to the front
    /// runs its own.
    func testAsTheSkinLoadsNoFormIsActiveAndTheMainFormIsOnTheFrameAfter() throws {
        let skin = try Self.skin()
        let load = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        load.loaded()
        XCTAssertEqual(load.state.script.variables["where"], "tray", "both ran as the skin loaded, the tray's last")
        XCTAssertEqual(load.host.keyForm, AIMPFormRole.mainForm, "the job's host as it was given, after the load")

        let frame = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: load.state)
        frame.settle()
        XCTAssertEqual(frame.state.script.variables["where"], "main", "the main form active on the next frame")

        var trayHost = AIMPSkinHostState(player: .probe)
        trayHost.keyForm = "TrayForm"
        let tray = AIMPSkinScript.Engine(skin: skin, host: trayHost, state: frame.state)
        tray.settle()
        XCTAssertEqual(tray.state.script.variables["where"], "tray", "the tray window brought to the front")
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
        func program(_ value: String) -> String {
            "<program><procedure><name text=\"Execute\"/><compoundstmt>"
                + AIMPSkinScriptTests.assign("Where", "<string text=\"'\(value)'\"/>") + "</compoundstmt></procedure></program>"
        }
        return try AIMPSkinScriptTests.skin(
            form: #"<layout><items><item name="Panel"/></items></layout>"#,
            entries: [("TrayForm.xml", #"<form name="TrayForm"/>"#)],
            scripts: ["PlaceOnMain": program("main"), "PlaceOnTray": program("tray")],
            schema: #"<forms><form name="TrayForm" master="AIMPMainForm"><properties><property name="InitialVisible" value="False"/></properties></form></forms>"#
                + "<providers>\(placing("PlaceOnMain", on: AIMPFormRole.mainForm))\(placing("PlaceOnTray", on: "TrayForm"))</providers>")
    }
}
