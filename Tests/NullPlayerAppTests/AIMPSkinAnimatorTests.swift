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

    /// A follower (`AnimationFrameIndex` bound to another animator's) draws the frame its leader
    /// draws: the one the leader keeps when it keeps one, else the clock's. Sharp GF-777's left
    /// antenna rod follows its right one, which a script sets to frame 25 and which folds one frame
    /// at a time while its own frame gates it on; read off the clock, the left rod wound round three
    /// times while the right one folded once.
    func testAFollowerDrawsTheFrameItsLeaderDraws() throws {
        let gate = #"<link Source="Rod" SourcePin="AnimationFrameIndex" TargetPin="Accessibility" Expression="value&gt;0 and value&lt;26"/>"#
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls>
            <control class="Animator" name="Rod"><properties><property name="Bindings">\(gate)</property>
              <property name="AnimationInterval" value="20"/><property name="AnimationReversed" value="True"/>
              <property name="Skin" value="Rod"/><property name="PlaceInfo" margins="0,0,0,0" Size="10,10"/></properties></control>
            <control class="Animator" name="Mirror"><properties><property name="Bindings">
              <link Source="Rod" SourcePin="AnimationFrameIndex" TargetPin="Accessibility" Expression="0"/>
              <link Source="Rod" SourcePin="AnimationFrameIndex" TargetPin="AnimationFrameIndex"/></property>
              <property name="AnimationInterval" value="100"/><property name="AnimationReversed" value="True"/>
              <property name="Skin" value="Rod"/><property name="PlaceInfo" margins="20,0,0,0" Size="10,10"/></properties></control>
          </controls>
        </item></items></layout>
        """, files: [("Rod.img", AIMPTestProject.picture(10, 270, frames: 27))])
        let rod = try XCTUnwrap(skin.index.animators["Rod"])
        let mirror = try XCTUnwrap(skin.index.animators["Mirror"])
        var host = AIMPSkinHostState()
        // Where the clock alone would put the rod somewhere else than the frame it keeps.
        host.feedback.clock = 1234.567
        for kept in [25, 17, 1, 0] {
            var state = AIMPSkinState()
            state.animation["Rod"].frame = kept
            let flow = AIMPSkinDataflow(skin: skin, host: host, state: state)
            XCTAssertEqual(flow.animatorFrame(rod, frames: 27), kept)
            XCTAssertEqual(flow.animatorFrame(mirror, frames: 27), kept, "the mirror on the rod's frame \(kept)")
        }
        // Keeping none, the rod runs off the clock, and the mirror with it.
        let flow = AIMPSkinDataflow(skin: skin, host: host, state: AIMPSkinState())
        XCTAssertEqual(flow.animatorFrame(mirror, frames: 27), flow.animatorFrame(rod, frames: 27), "the rod's clock frame")
    }
}
