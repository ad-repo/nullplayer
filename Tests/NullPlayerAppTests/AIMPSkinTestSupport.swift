import AppKit
import XCTest
@testable import NullPlayer

/// A main view's delegate that asks nothing and answers nothing, with the playlist commands it must
/// have. A test subclasses it and overrides the one callback it records.
@MainActor
class SilentSkinViewDelegate: AIMPSkinMainViewDelegate {
    let playlistCommands = AIMPSkinPlaylistMenuTarget()
    var playlistManagerTogglesPlaylist: Bool { false }
    func skinView(_ view: AIMPSkinMainView, didMoveLibraryArea rect: NSRect?, colours: AIMPSkinControl.Library?) {}
    func skinMenuItems() -> [NSMenuItem] { [] }
    func menu(for popup: AIMPSkinPopup, clickedRow: Int?, at point: NSPoint?, from view: AIMPSkinMainView) -> NSMenu? { nil }
    func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView, fromDockingFrame oldDocking: NSRect?, shown oldShown: CGRect) {}
    func skinViewDidChangeContent(_ view: AIMPSkinMainView) {}
    func skinView(_ view: AIMPSkinMainView, pointerIsInside inside: Bool) {}
}

/// Runs the main run loop until `test` holds, failing if it has not held within `timeout` seconds.
@MainActor
func runMainLoop(until test: () -> Bool, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
    let deadline = Date().addingTimeInterval(timeout)
    while !test(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    XCTAssertTrue(test(), "the condition held in time", file: file, line: line)
}

/// The first control named `name` in `item`'s tree: its own controls depth first, then its items'.
func layoutControl(named name: String, in item: AIMPSkinLayout.Item) -> AIMPSkinLayout.Control? {
    func inControls(_ controls: [AIMPSkinLayout.Control]) -> AIMPSkinLayout.Control? {
        for control in controls {
            if control.control.name == name { return control }
            if let found = inControls(control.controls) { return found }
        }
        return nil
    }
    return inControls(item.controls) ?? item.items.lazy.compactMap { layoutControl(named: name, in: $0) }.first
}

/// The named rects the skin's main form lays out to at `size` in `state`.
@MainActor
func layoutRects(_ skin: AIMPSkin, _ size: CGSize, _ state: AIMPSkinState = .init()) throws -> [String: CGRect] {
    let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(), state: state)
    return try XCTUnwrap(AIMPSkinLayout(flow: flow).tree(size: size, form: nil)).offers.namedRects
}

extension NSWindow {
    /// Never seen: transparent, however the code under test orders it.
    func makeUnseen() {
        alphaValue = 0
    }

    /// Ordered in, so it reads as shown to the code under test, but never seen: a test shows no window.
    func orderInUnseen() {
        makeUnseen()
        orderFront(nil)
    }
}
