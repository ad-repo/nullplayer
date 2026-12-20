import Foundation
import XCTest
@testable import NullPlayer

/// A stopped deck's clock (row 128): a skin that shows the system clock wakes on each half second
/// while the clock is stopped, to move its time and blink its colons; a skin without one does not.
final class AIMPSkinStoppedClockTests: XCTestCase {
    @MainActor private static func skin(clock: Bool) throws -> AIMPSkin {
        let clockLinks = #"<link Source="prvSystemTime" SourcePin="Time" TargetPin="DisplayValue"/><link Source="prvSystemTime" SourcePin="Flashing" TargetPin="Flashing"/>"#
        let control = #"<control class="TimeDisplay" name="Clock"><properties><property name="Bindings">\#(clock ? clockLinks : "")</property><property name="Digits" value="8"/><property name="PlaceInfo" margins="0,0,0,0" Size="48,7"/></properties></control>"#
        return try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,20"/></properties>
          <controls>\(control)</controls>
        </item></items></layout>
        """)
    }

    /// The edges fall on whole half seconds of the frame's clock: the colons flip on each, and the
    /// wake comes at the next one after `now`.
    @MainActor func testAShownClockWakesOnEachHalfSecondEdge() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.skin(clock: true), player: .probe)
        XCTAssertTrue(runtime.showsClock)
        XCTAssertEqual(runtime.nextClockDue(after: 10.2), 10.5)
        XCTAssertEqual(runtime.nextClockDue(after: 10.5), 11.0)
        XCTAssertEqual(runtime.nextClockDue(after: 10.99), 11.0)
    }

    @MainActor func testASkinWithoutAClockDoesNotWakeWhileStopped() throws {
        let runtime = AIMPSkinRuntime(skin: try Self.skin(clock: false), player: .probe)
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

    @MainActor private static func deck(_ control: String) throws -> AIMPSkin {
        try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,20"/></properties>
          <controls>\(control)</controls>
        </item></items></layout>
        """)
    }
}
