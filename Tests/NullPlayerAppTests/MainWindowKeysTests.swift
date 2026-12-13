import AppKit
import XCTest
@testable import NullPlayer

/// The main window's keys (`MainWindowKeys`) answer none of a chord with ⌘, ⌥ or ⌃: those are a menu's
/// or a window's own keys, in every family that shares these keys.
@MainActor
final class MainWindowKeysTests: XCTestCase {
    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                         context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                         keyCode: code)!
    }

    /// ⌘Z, ⌘C, ⌘V are Undo, Copy and Paste, never previous, pause and stop (`MISC_TASKS.md` M124).
    func testAChordIsNoMainWindowKey() {
        for (code, letter): (UInt16, String) in [(6, "z"), (7, "x"), (8, "c"), (9, "v"), (11, "b"), (14, "e")] {
            for flags: NSEvent.ModifierFlags in [.command, .option, .control] {
                let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                             windowNumber: 0, context: nil, characters: letter,
                                             charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code)!
                XCTAssertFalse(MainWindowKeys.perform(event), "\(flags) \(letter)")
            }
        }
        for code: UInt16 in [36, 49, 123, 124, 125, 126] {
            XCTAssertFalse(MainWindowKeys.perform(key(code, .option)), "⌥ \(code)")
            XCTAssertFalse(MainWindowKeys.perform(key(code, .control)), "⌃ \(code)")
        }
        XCTAssertFalse(MainWindowKeys.isChord(key(49, .shift)), "Shift alone is no chord")
    }
}
