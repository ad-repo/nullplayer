import XCTest
@testable import NullPlayer

/// An animator that keeps its own frame (`AIMPSkinScript.Engine.stepAnimators`) steps at the pace
/// the renderer's clock reads (`AIMPSkinDataflow.animatorPace`): its `AnimationInterval` and
/// `AnimationReversed` bindings first, then its properties.
@MainActor
final class AIMPSkinAnimatorTests: XCTestCase {
    /// The frame a three-frame animator on frame 1 steps to 50 ms in, with `properties` and `bindings`.
    private func stepped(properties: String = "", bindings: String = "") throws -> Int? {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="Animator" name="Reel"><properties><property name="Bindings">\(bindings)</property>
            \(properties)<property name="Skin" value="Reel"/><property name="PlaceInfo" margins="0,0,0,0" Size="10,10"/></properties></control></controls>
        </item></items></layout>
        """, files: [("Reel.img", AIMPTestProject.picture(10, 30, frames: 3))])
        var state = AIMPSkinState()
        state.animation["Reel"].frame = 1
        var host = AIMPSkinHostState()
        host.feedback.clock = 0.05
        let engine = AIMPSkinScript.Engine(skin: skin, host: host, state: state)
        engine.visualize()
        return engine.state.animation["Reel"].frame
    }

    func testItsPropertiesSetItsPace() throws {
        XCTAssertEqual(try stepped(properties: #"<property name="AnimationInterval" value="20"/>"#), 2)
        XCTAssertEqual(try stepped(properties: #"<property name="AnimationInterval" value="1000"/>"#), 1, "not yet")
        XCTAssertEqual(try stepped(), 1, "no interval: it holds")
        XCTAssertEqual(try stepped(properties: #"<property name="AnimationInterval" value="20"/><property name="AnimationReversed" value="True"/>"#),
                       0, "reversed: back one")
    }

    func testItsBindingsComeBeforeItsProperties() throws {
        let fast = #"<link Source="Given" SourcePin="Value" TargetPin="AnimationInterval" Expression="20"/>"#
        XCTAssertEqual(try stepped(properties: #"<property name="AnimationInterval" value="1000"/>"#, bindings: fast), 2)
        XCTAssertEqual(try stepped(bindings: fast), 2, "bound, with no interval of its own")
        let back = #"<link Source="Given" SourcePin="Value" TargetPin="AnimationReversed" Expression="1"/>"#
        XCTAssertEqual(try stepped(properties: #"<property name="AnimationInterval" value="20"/>"#, bindings: back), 0)
    }
}
