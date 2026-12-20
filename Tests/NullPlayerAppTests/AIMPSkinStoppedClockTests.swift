import Foundation
import XCTest
@testable import NullPlayer

/// A stopped deck's clock (row 128): a skin that shows the system clock wakes on each half second
/// while the clock is stopped, to move its time and blink its colons; a skin without one does not.
final class AIMPSkinStoppedClockTests: XCTestCase {
    private static let clockLinks = #"<link Source="prvSystemTime" SourcePin="Time" TargetPin="DisplayValue"/><link Source="prvSystemTime" SourcePin="Flashing" TargetPin="Flashing"/>"#

    @MainActor private static func clockSkin(bound: Bool) throws -> AIMPSkin {
        try deck(#"<control class="TimeDisplay" name="Clock"><properties><property name="Bindings">\#(bound ? clockLinks : "")</property><property name="Digits" value="8"/><property name="PlaceInfo" margins="0,0,0,0" Size="48,7"/></properties></control>"#)
    }

    /// The edges fall on whole half seconds of the frame's clock: the colons flip on each, and the
    /// wake comes at the next one after `now`.
    @MainActor func testAShownClockWakesOnEachHalfSecondEdge() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.clockSkin(bound: true), player: .probe)
        XCTAssertTrue(runtime.showsClock)
        XCTAssertEqual(runtime.nextClockDue(after: 10.2), 10.5)
        XCTAssertEqual(runtime.nextClockDue(after: 10.5), 11.0)
        XCTAssertEqual(runtime.nextClockDue(after: 10.99), 11.0)
    }

    @MainActor func testASkinWithoutAClockDoesNotWakeWhileStopped() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.clockSkin(bound: false), player: .probe)
        XCTAssertFalse(runtime.showsClock)
        XCTAssertNil(runtime.nextClockDue(after: 10.2))
    }

    /// A text that shows `%TC` in its own template, or in a link's `TextFormat`, moves with the clock
    /// too (`AIMPSkinTemplate.readsClock`); one that shows `%T` alone does not.
    @MainActor func testATemplateReadingTheClockWakesTheStoppedDeck() throws {
        let templated = #"<control class="TextDisplay" name="Title"><properties><property name="Template" value="%TC"/></properties></control>"#
        let formatted = #"<control class="TextDisplay" name="Title"><properties><property name="Bindings"><link Source="prvPlayingFileInfo" SourcePin="FileInfo" TargetPin="DisplayValue" TextFormat="%TC %T"/></property></properties></control>"#
        let titleOnly = #"<control class="TextDisplay" name="Title"><properties><property name="Template" value="%T"/></properties></control>"#
        XCTAssertTrue(AIMPSkinRuntime(skin: try Self.deck(templated), player: .probe).showsClock)
        XCTAssertTrue(AIMPSkinRuntime(skin: try Self.deck(formatted), player: .probe).showsClock)
        XCTAssertFalse(AIMPSkinRuntime(skin: try Self.deck(titleOnly), player: .probe).showsClock)
    }

    /// A running line with no `DisplayValue` binding scrolls its `Template` (here the clock), though
    /// its caption is what the display keeps.
    @MainActor func testARunningLineTemplateReadingTheClockWakesTheStoppedDeck() throws {
        let line = #"<control class="RunningLine" name="Line"><properties><property name="Caption" value="Label"/><property name="Template" value="%TC"/></properties></control>"#
        XCTAssertTrue(AIMPSkinRuntime(skin: try Self.deck(line), player: .probe).showsClock)
    }

    /// A display bound to a concatenator's `Result` shows what the chain behind it reads: a `%TC` in an
    /// inner provider's template, or an input bound to the clock, at any depth. A chain reading only
    /// the title does not wake.
    @MainActor func testAClockReadThroughAConcatenatorChainWakesTheStoppedDeck() throws {
        let clock = #"<link Source="prvSystemTime" SourcePin="Time" TargetPin="Value1"/>"#
        func wakes(innerLinks: String = "", innerTemplate: String = "%TextValue1", outerLinks: String = "") throws -> Bool {
            let providers = """
            <providers>
              <provider name="Inner" class="StringOperatorConcatenator"><properties><property name="Bindings">\(innerLinks)</property><property name="Expression" value="\(innerTemplate)"/></properties></provider>
              <provider name="Outer" class="StringOperatorConcatenator"><properties><property name="Bindings"><link Source="Inner" SourcePin="Result" TargetPin="Value1"/>\(outerLinks)</property><property name="Expression" value="[%TextValue1]"/></properties></provider>
            </providers>
            """
            let control = #"<control class="TextDisplay" name="Title"><properties><property name="Bindings"><link Source="Outer" SourcePin="Result" TargetPin="DisplayValue"/></property></properties></control>"#
            let skin = try AIMPSkinScriptTests.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="100,20"/></properties>
              <controls>\(control)</controls>
            </item></items></layout>
            """, schema: providers)
            return AIMPSkinRuntime(skin: skin, player: .probe).showsClock
        }
        XCTAssertTrue(try wakes(innerTemplate: "%TC"), "a static clock in an inner template")
        XCTAssertTrue(try wakes(innerLinks: clock), "an inner input bound to the clock")
        XCTAssertTrue(try wakes(outerLinks: clock.replacingOccurrences(of: "Value1", with: "Value2")), "an immediate input bound to the clock")
        XCTAssertFalse(try wakes(innerTemplate: "%T"), "a title-only chain")
    }

    @MainActor private static func deck(_ control: String) throws -> AIMPSkin {
        try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,20"/></properties>
          <controls>\(control)</controls>
        </item></items></layout>
        """)
    }
}
