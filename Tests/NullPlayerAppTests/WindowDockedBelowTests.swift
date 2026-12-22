import AppKit
import XCTest
@testable import NullPlayer

/// `WindowManager.windowsDocked(below:among:threshold:)`, the walk the centre stack's slide-up and its
/// bounds share: which windows hang under a frame, directly or through one another.
@MainActor
final class WindowDockedBelowTests: XCTestCase {

    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        super.tearDown()
    }

    private func window(_ frame: NSRect, visible: Bool = true) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.setFrame(frame, display: false)
        if visible { window.orderFront(nil) }
        windows.append(window)
        return window
    }

    func testTheWalkFollowsDockedEdgesNearestFirst() {
        let top = NSRect(x: 100, y: 500, width: 275, height: 116)
        let deep = window(NSRect(x: 100, y: 268, width: 275, height: 116))      // under `direct`
        let direct = window(NSRect(x: 100, y: 384, width: 275, height: 116))    // under `top`
        let nearMiss = window(NSRect(x: 150, y: 382, width: 100, height: 116))  // 2pt gap, in threshold
        let besideIt = window(NSRect(x: 400, y: 384, width: 275, height: 116))  // no horizontal overlap
        let tooFar = window(NSRect(x: 100, y: 120, width: 275, height: 140))    // 8pt below `deep`
        let hidden = window(NSRect(x: 100, y: 152, width: 275, height: 116), visible: false)

        let docked = WindowManager.windowsDocked(below: top, among: [deep, direct, nearMiss, besideIt, tooFar, hidden],
                                                 threshold: 3)
        XCTAssertEqual(docked, [direct, nearMiss, deep],
                       "both windows under the frame first, then the one under them; never the hidden one")
    }

    /// Row 140: an AIMP deck replacing its 96-pt placeholder (bottom 561 → −43, AppKit's y up) with
    /// its top-left held does not move its child windows, so a child still at the old edge is moved;
    /// one AppKit carried, now at the new edge, is not moved twice, however small the change.
    func testAChildIsLeftOutOnlyWhereAppKitCarriedIt() {
        XCTAssertFalse(WindowManager.isCarried(top: 561, from: 561, to: -43), "left at the placeholder's edge")
        XCTAssertTrue(WindowManager.isCarried(top: -43, from: 561, to: -43), "already at the deck's edge")
        XCTAssertTrue(WindowManager.isCarried(top: 98, from: 100, to: 98), "carried by a 2 pt change")
        XCTAssertFalse(WindowManager.isCarried(top: 100, from: 100, to: 98), "not carried by a 2 pt change")
    }

    /// Row 57: the windows snapped to a deck's right edge, directly or through one another, follow it
    /// when the deck changes width (Himera's playlist key); one above or below the deck does not.
    func testTheWalkFollowsWindowsDockedToTheRight() {
        let deck = NSRect(x: 100, y: 300, width: 907, height: 700)
        let browser = window(NSRect(x: 1007, y: 500, width: 400, height: 300))  // at the deck's right edge
        let art = window(NSRect(x: 1409, y: 500, width: 200, height: 200))      // 2pt beyond the browser
        let below = window(NSRect(x: 1007, y: 100, width: 200, height: 200))    // right edge, under the deck
        let away = window(NSRect(x: 1100, y: 400, width: 200, height: 200))     // not at the edge
        let docked = WindowManager.windowsDocked(rightOf: deck, among: [art, below, away, browser], threshold: 3)
        XCTAssertEqual(docked, [browser, art], "the browser at the edge, then the window snapped to it")
    }

    func testNothingDockedIsEmpty() {
        let away = window(NSRect(x: 0, y: 0, width: 50, height: 50))
        XCTAssertTrue(WindowManager.windowsDocked(below: NSRect(x: 0, y: 400, width: 50, height: 50),
                                                  among: [away], threshold: 3).isEmpty)
    }
}
