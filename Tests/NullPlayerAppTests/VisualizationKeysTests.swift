import AppKit
import XCTest
@testable import NullPlayer

/// The standard visualization keys (`VisualizationKey`): ⌘↓/⌘↑ step the engine, ⌘→/⌘← the preset,
/// and a ⌘-arrow is never seek or volume.
@MainActor
final class VisualizationKeysTests: XCTestCase {
    private let protectedKeys = ["mainWindowFlameStyle", "mainWindowLightningStyle", "mainWindowMatrixColorScheme",
                                 "mainWindowEKGStyle"] + CavaSettings.preferenceKeys(for: .mainWindow)
    private var saved: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        saved = [:]
        for key in protectedKeys {
            saved[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    override func tearDown() {
        for key in protectedKeys {
            if let value = saved[key] { UserDefaults.standard.set(value, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        super.tearDown()
    }

    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                         context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                         keyCode: code)!
    }

    func testCommandArrowsAreTheStandardKeys() {
        guard case .engine(1)? = VisualizationKey(key(125, .command)) else { return XCTFail("⌘↓") }
        guard case .engine(-1)? = VisualizationKey(key(126, .command)) else { return XCTFail("⌘↑") }
        guard case .preset(1)? = VisualizationKey(key(124, .command)) else { return XCTFail("⌘→") }
        guard case .preset(-1)? = VisualizationKey(key(123, .command)) else { return XCTFail("⌘←") }
        guard case .preset(1)? = VisualizationKey(key(124, [.command, .shift])) else { return XCTFail("⌘⇧→") }
    }

    func testPlainArrowsAndOtherCommandKeysAreNotVisualizationKeys() {
        for code: UInt16 in [123, 124, 125, 126] { XCTAssertNil(VisualizationKey(key(code))) }
        XCTAssertNil(VisualizationKey(key(124, .shift)))
        XCTAssertNil(VisualizationKey(key(40, .command)))   // ⌘K
    }

    /// A visualization window takes the arrows plain too, the same as with ⌘.
    func testPlainArrowsAreTheStandardKeysInAVisualizationWindow() {
        guard case .engine(1)? = VisualizationKey(key(125), plainArrows: true) else { return XCTFail("↓") }
        guard case .engine(-1)? = VisualizationKey(key(126), plainArrows: true) else { return XCTFail("↑") }
        guard case .preset(1)? = VisualizationKey(key(124), plainArrows: true) else { return XCTFail("→") }
        guard case .preset(-1)? = VisualizationKey(key(123), plainArrows: true) else { return XCTFail("←") }
        guard case .engine(1)? = VisualizationKey(key(125, .command), plainArrows: true) else { return XCTFail("⌘↓") }
        XCTAssertNil(VisualizationKey(key(40), plainArrows: true))   // K
    }

    func testCommandArrowIsNeverSeekOrVolume() {
        for code: UInt16 in [123, 124, 125, 126] {
            XCTAssertFalse(MainWindowKeys.performArrow(key(code, .command)))
        }
    }

    /// ⌘Z, ⌘C, ⌘V are Undo, Copy and Paste, never previous, pause and stop (`MISC_TASKS.md` M124): a
    /// chord with ⌘, ⌥ or ⌃ is none of the main window's keys, in every family that shares them.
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

    func testSteppingWrapsBothWays() {
        let list = [1, 2, 3]
        XCTAssertEqual(list.stepping(from: 3, by: 1), 1)
        XCTAssertEqual(list.stepping(from: 1, by: -1), 3)
        XCTAssertEqual(list.stepping(from: 2, by: 4), 3)
        XCTAssertEqual(list.stepping(from: 9, by: 1), 2, "an element not in the list steps from the first")
    }

    func testEngineStepsFollowTheMenuOrder() {
        let all = VisualizationType.allCases
        XCTAssertEqual(all.last?.advanced(by: 1), all.first)
        XCTAssertEqual(all.first?.advanced(by: -1), all.last)
        XCTAssertEqual(VisualizationType.projectM.advanced(by: 1), all[1])
    }

    func testMainWindowModeStepsBothWaysAndOffStepsToClassic() {
        XCTAssertEqual(MainWindowVisMode.none.advanced(by: 1), .spectrum)
        XCTAssertEqual(MainWindowVisMode.none.advanced(by: -1), .spectrum)
        for mode in MainWindowVisMode.visualizationOrder {
            XCTAssertEqual(mode.advanced(by: 1).advanced(by: -1), mode, "\(mode)")
        }
    }

    func testSpectrumModeStepsBothWays() {
        for mode in SpectrumQualityMode.visualizationOrder {
            XCTAssertEqual(mode.advanced(by: -1).advanced(by: 1), mode, "\(mode)")
        }
    }

    func testArtGroupStepsToTheNextGroupsFirstEffect() {
        let groups = ArtVisEffect.groups
        for (index, group) in groups.enumerated() {
            let next = groups[(index + 1) % groups.count].effects[0]
            let previous = groups[(index - 1 + groups.count) % groups.count].effects[0]
            for effect in group.effects {
                XCTAssertEqual(effect.advancedGroup(by: 1), next, "\(effect)")
                XCTAssertEqual(effect.advancedGroup(by: -1), previous, "\(effect)")
            }
        }
    }

    func testMainWindowStyleStepsTheModesOwnList() {
        XCTAssertTrue(MainWindowVisStyle.step(.fire, by: 1, overlay: nil))
        XCTAssertEqual(UserDefaults.standard.string(forKey: "mainWindowFlameStyle"), FlameStyle.allCases[1].rawValue)
        XCTAssertTrue(MainWindowVisStyle.step(.fire, by: -2, overlay: nil))
        XCTAssertEqual(UserDefaults.standard.string(forKey: "mainWindowFlameStyle"), FlameStyle.allCases.last?.rawValue)

        XCTAssertTrue(MainWindowVisStyle.step(.ekg, by: 1, overlay: nil))
        XCTAssertNotNil(UserDefaults.standard.string(forKey: "mainWindowEKGStyle"))
    }

    func testModesWithoutAListRefuseTheStyleKeys() {
        for mode: MainWindowVisMode in [.none, .spectrum, .enhanced, .ultra, .cosmic, .snow, .visClassicExact] {
            XCTAssertFalse(MainWindowVisStyle.step(mode, by: 1, overlay: nil), "\(mode)")
        }
    }

    func testCavaStepsFromTheSkinsColoursThroughThePresetsAndBack() {
        XCTAssertEqual(CavaSettings.colorSchemeChoice(for: .mainWindow), -1)
        XCTAssertTrue(MainWindowVisStyle.step(.cava, by: 1, overlay: nil))
        XCTAssertEqual(CavaSettings.colorSchemeChoice(for: .mainWindow), 0)
        XCTAssertTrue(CavaSettings.hasCustomColors(for: .mainWindow))
        XCTAssertTrue(MainWindowVisStyle.step(.cava, by: -1, overlay: nil))
        XCTAssertEqual(CavaSettings.colorSchemeChoice(for: .mainWindow), -1)
        XCTAssertFalse(CavaSettings.hasCustomColors(for: .mainWindow))
        XCTAssertTrue(MainWindowVisStyle.step(.cava, by: -1, overlay: nil))
        XCTAssertEqual(CavaSettings.colorSchemeChoice(for: .mainWindow), CavaSettings.colorSchemes.count - 1)
    }
}
