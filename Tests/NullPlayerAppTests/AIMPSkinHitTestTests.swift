import CoreGraphics
import Foundation
import XCTest
@testable import NullPlayer

/// What a click and a tooltip reach without a corpus: a key's clear pixels, a scroll view's bare
/// face, and a target clipped by what holds it.
final class AIMPSkinHitTestTests: XCTestCase {
    func testAClickOnAKeysClearPixelsReachesTheKeyUnderIt() throws {
        // Bento's logo: a 68-px About key, clear on its left, over its 29-px OPT key.
        let context = try XCTUnwrap(CGContext(data: nil, width: 68, height: 39, bitsPerComponent: 8, bytesPerRow: 68 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 39, y: 0, width: 29, height: 39))
        let logo = try XCTUnwrap(context.makeImage())
        let options = AIMPSkinTarget(control: .init(value: 1), name: "OPT", kind: .action(.options), rect: CGRect(x: 275, y: 127, width: 29, height: 14))
        var about = AIMPSkinTarget(control: .init(value: 2), name: "About", kind: .action(.mainAbout), rect: CGRect(x: 273, y: 117, width: 68, height: 39))
        about.pixels = AIMPAlphaMask(logo)

        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 285, y: 134))?.name, "OPT")
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 330, y: 130))?.name, "About")
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 300, y: 150))?.name, "About",
                       "clear with nothing under it: the key still takes it")
        about.pixels = nil
        XCTAssertEqual(AIMPSkinTarget.topmost([options, about], at: CGPoint(x: 285, y: 134))?.name, "About", "no picture: its rect")
    }

    /// A left press on a text with a `PopupMenu` reaches the key under it, a right click the text (J.R
    /// Black on Black's menu keys, #1379), whatever `Action` the text has; on one with no key under it, or on a panel, neither passes.
    @MainActor func testALeftPressGoesThroughALabelToTheKeyUnderIt() throws {
        func menu(_ x: Int) -> String {
            #"<property name="PopupMenu" value="pmMain"/><property name="PlaceInfo" margins="\#(x),0,0,0" Size="40,20"/>"#
        }
        func key(_ x: Int) -> String {
            #"<control class="Button" name="Key\#(x)"><properties><property name="Bindings"><link Source="acPlayerPlay" TargetPin="Action"/></property><property name="PlaceInfo" margins="\#(x),0,0,0" Size="40,20"/></properties></control>"#
        }
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="250,20"/></properties>
          <controls>\(key(0))\(key(100))\(key(150))\(key(200))
            <control class="TextDisplay" name="Open"><properties><property name="Caption" value="Open"/>\(menu(0))</properties></control>
            <control class="TextDisplay" name="Bare"><properties><property name="Caption" value="Bare"/>\(menu(50))</properties></control>
            <control class="TextDisplay" name="View"><properties><property name="Caption" value="View"/><property name="Bindings"><link Source="acPlayerStop" TargetPin="Action"/></property>\(menu(150))</properties></control>
            <control class="TextDisplay" name="Info"><properties><property name="Caption" value="Info"/><property name="Bindings"><link Source="acPlayerStop" SourcePin="Action" TargetPin="ContextMenu"/></property><property name="PlaceInfo" margins="200,0,0,0" Size="40,20"/></properties></control>
            <control class="Panel" name="Cover"><properties>\(menu(100))</properties></control>
          </controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 250, height: 20), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        XCTAssertEqual(frame.target(at: CGPoint(x: 20, y: 10))?.name, "Key0")
        XCTAssertEqual(frame.rightTarget(at: CGPoint(x: 20, y: 10))?.name, "Open")
        XCTAssertEqual(frame.target(at: CGPoint(x: 70, y: 10))?.kind, .face, "no key under it: the window moves")
        XCTAssertEqual(frame.target(at: CGPoint(x: 120, y: 10))?.name, "Cover", "a panel covers its key")
        XCTAssertEqual(frame.target(at: CGPoint(x: 170, y: 10))?.name, "Key150", "the key's action, not the text's")
        XCTAssertEqual(frame.target(at: CGPoint(x: 220, y: 10))?.name, "Key200", "a text with only a right-click of its own")
        XCTAssertEqual(frame.rightTarget(at: CGPoint(x: 220, y: 10))?.name, "Info")
    }

    /// A clear button drawn above a label does not take a left press meant for the label: only keys beneath it count.
    func testALeftPressOnALabelIgnoresAClearKeyAboveIt() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 40 * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        var label = AIMPSkinTarget(control: .init(value: 1), name: "Title", kind: .action(.mainAbout), rect: CGRect(x: 0, y: 0, width: 40, height: 20))
        label.isLabel = true
        var button = AIMPSkinTarget(control: .init(value: 2), name: "Clear", kind: .action(.options), rect: CGRect(x: 0, y: 0, width: 40, height: 20))
        button.pixels = AIMPAlphaMask(try XCTUnwrap(context.makeImage()))

        XCTAssertEqual(AIMPSkinTarget.pressed([label, button], at: CGPoint(x: 20, y: 10))?.name, "Title",
                       "a clear button above the label is not a key under it")
    }

    /// A label over a seek bar with no key beneath it keeps its own press: only keys under a label take its click.
    func testALeftPressOnALabelOverASeekBarWithNoKeyKeepsTheLabel() {
        var label = AIMPSkinTarget(control: .init(value: 1), name: "Title", kind: .action(.mainAbout), rect: CGRect(x: 0, y: 0, width: 40, height: 20))
        label.isLabel = true
        let seek = AIMPSkinTarget(control: .init(value: 2), name: "Seek", kind: .seek, rect: CGRect(x: 0, y: 0, width: 40, height: 20))

        XCTAssertEqual(AIMPSkinTarget.pressed([seek, label], at: CGPoint(x: 20, y: 10))?.name, "Title",
                       "a seek bar beneath a label is not a key under it")
        let key = AIMPSkinTarget(control: .init(value: 3), name: "Key", kind: .playlistStep(rows: 1, maxTop: 1), rect: seek.rect)
        XCTAssertEqual(AIMPSkinTarget.pressed([key, label], at: CGPoint(x: 20, y: 10))?.name, "Key", "a scroll key is one")
        let panel = AIMPSkinTarget(control: .init(value: 4), name: "Panel", kind: .face, rect: seek.rect)
        XCTAssertEqual(AIMPSkinTarget.pressed([key, panel, label], at: CGPoint(x: 20, y: 10))?.name, "Title", "a key a panel covers")
    }

    /// A scroll view's own area takes the wheel but no click: a press on its bare face reaches no
    /// target (the window moves), one on a key in it the key.
    func testAClickOnAScrollViewsBareFaceReachesNoTarget() {
        let area = AIMPSkinTarget(control: .init(value: Int.min), name: "View", kind: .viewScroll(view: "View", maxTop: 50, thumb: 0),
                                  rect: CGRect(x: 0, y: 0, width: 100, height: 100))
        let key = AIMPSkinTarget(control: .init(value: 1), name: "Key", kind: .action(.options), rect: CGRect(x: 10, y: 10, width: 20, height: 20))
        XCTAssertNil(AIMPSkinTarget.topmost([area, key], at: CGPoint(x: 60, y: 60)))
        XCTAssertEqual(AIMPSkinTarget.topmost([area, key], at: CGPoint(x: 15, y: 15))?.name, "Key")
    }

    /// A target cut by what holds it is in sight only where it shows, for the wheel and drags as for clicks.
    func testAClippedTargetIsInSightOnlyWhereItShows() {
        var slider = AIMPSkinTarget(control: .init(value: 1), name: "Slider", kind: .seek, rect: CGRect(x: 0, y: 0, width: 100, height: 10))
        slider.visibleRect = CGRect(x: 0, y: 0, width: 50, height: 10)
        XCTAssertTrue(slider.isInSight(at: CGPoint(x: 20, y: 5)))
        XCTAssertFalse(slider.isInSight(at: CGPoint(x: 70, y: 5)), "the hidden half")
        XCTAssertFalse(slider.hit(CGPoint(x: 70, y: 5)))
    }

    /// A mirrored key is hit as drawn: its pixels read mirrored the same way.
    func testAMirroredMaskReadsMirrored() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 16,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        // Top-left pixel only (Core Graphics' origin is the bottom left).
        context.fill(CGRect(x: 0, y: 1, width: 1, height: 1))
        let mask = try XCTUnwrap(AIMPAlphaMask(context.makeImage()))
        XCTAssertTrue(mask.covers(0, 0))
        XCTAssertFalse(mask.covers(3, 0))
        let across = mask.flipped(x: true, y: false)
        XCTAssertTrue(across.covers(3, 0))
        XCTAssertFalse(across.covers(0, 0))
        XCTAssertTrue(mask.flipped(x: true, y: true).covers(3, 1))
        XCTAssertTrue(across.flipped(x: true, y: false).covers(0, 0), "mirrored twice is as drawn")
    }

    /// A control held in a panel that runs past its item takes no clicks past the item's edge: the
    /// item is a window, and its children's children are inside it too.
    @MainActor func testANestedControlTakesNoClicksPastItsItem() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <items><item class="LayoutContainer" name="Narrow">
            <properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="50,100"/><property name="SizeMaximal" value="50,100"/></properties>
            <controls><control class="Panel" name="Holder"><properties><property name="PlaceInfo" margins="0,0,0,0" Size="100,40"/></properties>
              <controls>
                <control class="Button" name="Inside"><properties><property name="Bindings"><link Source="acPlayerPlay" TargetPin="Action"/></property>
                  <property name="PlaceInfo" margins="10,0,0,0" Size="30,20"/></properties></control>
                <control class="Button" name="Past"><properties><property name="Bindings"><link Source="acPlayerStop" TargetPin="Action"/></property>
                  <property name="PlaceInfo" margins="60,0,0,0" Size="30,20"/></properties></control>
              </controls>
            </control></controls>
          </item></items>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let past = try XCTUnwrap(frame.namedRects["Past"])
        XCTAssertGreaterThanOrEqual(past.minX, 50, "laid out past the item's edge")
        XCTAssertEqual(frame.target(at: CGPoint(x: 20, y: 10))?.name, "Inside")
        XCTAssertNotEqual(frame.target(at: CGPoint(x: past.midX, y: past.midY))?.name, "Past")
    }

    /// A view's scroll bar held in a panel that runs past its item takes no clicks past the item's
    /// edge either, though its target is made only once its view is laid out.
    @MainActor func testANestedViewScrollBarTakesNoClicksPastItsItem() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <items>
            <item class="LayoutContainer" name="Narrow">
              <properties><property name="Alignment" value="laLeft"/><property name="SizeMinimal" value="50,100"/><property name="SizeMaximal" value="50,100"/></properties>
              <controls><control class="Panel" name="Holder"><properties><property name="PlaceInfo" margins="0,0,0,0" Size="100,40"/></properties>
                <controls>
                  <control class="ScrollBar" name="Inside"><properties><property name="Bindings"><link Source="Sv" SourcePin="ScrollBarVert" TargetPin="Position"/></property>
                    <property name="PlaceInfo" margins="10,0,0,0" Size="20,40"/></properties></control>
                  <control class="ScrollBar" name="Past"><properties><property name="Bindings"><link Source="Sv" SourcePin="ScrollBarVert" TargetPin="Position"/></property>
                    <property name="PlaceInfo" margins="60,0,0,0" Size="20,40"/></properties></control>
                </controls>
              </control></controls>
            </item>
            <item class="LayoutScrollView" name="Sv">
              <properties><property name="Alignment" value="laRight"/><property name="SizeMinimal" value="50,100"/><property name="SizeMaximal" value="50,100"/></properties>
            </item>
          </items>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let past = try XCTUnwrap(frame.namedRects["Past"])
        XCTAssertGreaterThanOrEqual(past.minX, 50, "laid out past the item's edge")
        XCTAssertEqual(frame.target(at: CGPoint(x: 20, y: 20))?.name, "SvScrollBar")
        XCTAssertNil(frame.target(at: CGPoint(x: past.midX, y: past.midY)))
    }

    /// AIMP 5.40 opens a `PopupMenu` on the left button only on a key. On a display or panel (A4's
    /// artist line and the display panels across its title bar, SL-1200's record label) the right
    /// button opens it, and a left press moves the window as on the form's bare face.
    @MainActor func testAPopupMenuOnADisplayOrPanelOpensOnTheRightButtonAndAPressMovesTheWindow() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls>
            <control class="Panel" name="Display"><properties><property name="PopupMenu" value="pmDisplay"/>
              <property name="PlaceInfo" margins="0,0,0,0" Size="200,40"/></properties></control>
            <control class="TextDisplayEx" name="Artist"><properties><property name="PopupMenu" value="pmSort"/>
              <property name="PlaceInfo" margins="0,50,0,0" Size="100,20"/></properties></control>
            <control class="Button" name="Add"><properties><property name="PopupMenu" value="pmAdd"/>
              <property name="PlaceInfo" margins="0,75,0,0" Size="20,20"/></properties></control>
          </controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let display = try XCTUnwrap(frame.target(at: CGPoint(x: 100, y: 20)))
        XCTAssertEqual(display.name, "Display")
        XCTAssertTrue(display.kind.movesWindow, "a press on the panel moves the window")
        XCTAssertEqual(display.rightClick, .menu(.visualization), "the visualization display's menu, as AIMP 5.40 opens it")
        let artist = try XCTUnwrap(frame.target(at: CGPoint(x: 10, y: 60)))
        XCTAssertEqual(artist.name, "Artist")
        XCTAssertTrue(artist.kind.movesWindow)
        XCTAssertEqual(artist.rightClick, .menu(.sort))
        let add = try XCTUnwrap(frame.target(at: CGPoint(x: 10, y: 85)))
        XCTAssertEqual(add.name, "Add")
        XCTAssertEqual(add.kind, .menu(.add), "a key opens its menu on a left click")
        XCTAssertFalse(add.kind.movesWindow)
        XCTAssertNil(add.rightClick)
    }

    /// A panel bound to the visualization's `ContextMenu` key keeps that menu as its right click, the
    /// press that the key's own `Action` gives it turning into a face (not a menu on the left button).
    @MainActor func testAContextMenuKeyOnAPanelKeepsItsMenuOnTheRightButton() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls>
            <control class="Panel" name="Display"><properties>
              <property name="Bindings"><link Source="prvVisual" SourcePin="ContextMenu" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="200,40"/></properties></control>
          </controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let display = try XCTUnwrap(frame.target(at: CGPoint(x: 100, y: 20)))
        XCTAssertEqual(display.name, "Display")
        XCTAssertTrue(display.kind.movesWindow, "a left press on a panel moves the window")
        XCTAssertEqual(display.rightClick, .menu(.visualization), "the visualization menu stays on the right button")
    }

    /// A rating drawn with its picture keeps its right click when its `Accessibility` is 0: a rating is
    /// no key, so the disabled flag (a key's alone) stays off and its face still takes the click.
    @MainActor func testARatingKeepsItsRightClickWhenAccessibilityIsZero() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls>
            <control class="Rating" name="Stars"><properties>
              <property name="Skin" value="Stars"/>
              <property name="Bindings">
                <link Source="Given" SourcePin="Value" TargetPin="Accessibility" Expression="0"/>
                <link Source="prvVisual" SourcePin="ContextMenu" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="50,10"/></properties></control>
          </controls>
        </item></items></layout>
        """, files: [("Stars.img", AIMPTestProject.picture(50, 10, frames: 1))])
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 50), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let stars = try XCTUnwrap(frame.target(at: CGPoint(x: 10, y: 5)))
        XCTAssertEqual(stars.name, "Stars")
        XCTAssertEqual(stars.rightClick, .menu(.visualization), "a rating is no key: its Accessibility leaves its right click")
    }

    /// A skin's own counter named like a player provider (`prvBookmarks`) keeps its reset on the right
    /// click: the player's menu applies only to a name the skin does not declare.
    @MainActor func testADeclaredCounterKeepsItsContextMenuReset() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls>
            <control class="Button" name="Marks"><properties>
              <property name="Bindings"><link Source="prvBookmarks" TargetPin="ContextMenu" Expression="0"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="20,20"/></properties></control>
          </controls>
        </item></items></layout>
        """, schema: #"<providers><provider name="prvBookmarks" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider></providers>"#)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let marks = try XCTUnwrap(frame.target(at: CGPoint(x: 10, y: 10)))
        XCTAssertEqual(marks.rightClick, .counter(name: "prvBookmarks", step: AIMPSkinStep("0")))
    }

    /// Keys sharing one rect, each shaped by its mask, show the tooltip of the key a click there
    /// reaches (Aurorae's dial: five keys on one square); nowhere a click reaches none of them, a
    /// label's tooltip still covers its rect.
    func testATooltipFollowsTheShapedKeyAClickReaches() throws {
        func mask(_ fill: CGRect) throws -> AIMPAlphaMask {
            let context = try XCTUnwrap(CGContext(data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); context.fill(fill)
            return try XCTUnwrap(AIMPAlphaMask(try XCTUnwrap(context.makeImage())))
        }
        let rect = CGRect(x: 0, y: 0, width: 20, height: 20)
        let left = AIMPSkinControl.ID(value: 1), right = AIMPSkinControl.ID(value: 2), label = AIMPSkinControl.ID(value: 3)
        let image = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        var frame = AIMPSkinFrame(image: image, targets: [
            AIMPSkinTarget(control: left, name: "Previous", kind: .action(.playerPrevTrack), rect: rect,
                           mask: try mask(CGRect(x: 0, y: 0, width: 8, height: 20))),
            AIMPSkinTarget(control: right, name: "Next", kind: .action(.playerNextTrack), rect: rect,
                           mask: try mask(CGRect(x: 12, y: 0, width: 8, height: 20))),
        ])
        frame.hints = [.init(rect: rect, text: "Previous track", control: left), .init(rect: rect, text: "Next track", control: right),
                       .init(rect: CGRect(x: 20, y: 0, width: 20, height: 20), text: "Title", control: label)]
        XCTAssertEqual(frame.hint(at: CGPoint(x: 3, y: 10)), "Previous track", "not the topmost square's")
        XCTAssertEqual(frame.hint(at: CGPoint(x: 16, y: 10)), "Next track")
        XCTAssertNil(frame.hint(at: CGPoint(x: 10, y: 10)), "between the keys, where no click lands")
        XCTAssertEqual(frame.hint(at: CGPoint(x: 30, y: 10)), "Title", "a label's over its rect")
        // A key with no tooltip over a display with one: none, not the display's.
        frame.hints.append(.init(rect: rect, text: "Artist – Title", control: label))
        frame.hints.removeAll { $0.control == right }
        XCTAssertNil(frame.hint(at: CGPoint(x: 16, y: 10)), "over a key with no tooltip")
    }

    /// A key with no `Action` takes the action its `Hint` names, unless it has a `PopupMenu`: then a
    /// left click opens the menu, the `Hint` only its tooltip (AIMP 5.40 on Mayak-203's tone key,
    /// hinted "Equalizer [On]": the menu opens and the EQ stays on).
    @MainActor func testAHintedKeyWithAMenuOpensTheMenu() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,20"/></properties>
          <controls>
            <control class="Switch" name="Tone"><properties><property name="Bindings"><link Source="acEqualizerSwitch" SourcePin="Action" TargetPin="Hint"/></property>
              <property name="PopupMenu" value="pmEqualizer"/><property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control>
            <control class="Button" name="Driven"><properties><property name="Bindings"><link Source="acEqualizerSwitch" SourcePin="Action" TargetPin="Hint"/></property>
              <property name="PlaceInfo" margins="50,0,0,0" Size="40,20"/></properties></control>
          </controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 20), host: AIMPSkinHostState(),
                                                         state: AIMPSkinState()))
        let tone = try XCTUnwrap(frame.targets.first { $0.name == "Tone" })
        guard case .menu(.equalizer?) = tone.kind else { return XCTFail("the menu, not the EQ switch: \(tone.kind)") }
        let driven = try XCTUnwrap(frame.targets.first { $0.name == "Driven" })
        guard case .action(.equalizerSwitch) = driven.kind else { return XCTFail("no menu: the hinted action, \(driven.kind)") }
    }

    /// A key with no `Hint` is titled by its action, as AIMP 5.40 titles 8-bit v21's keys ("Stop
    /// playback", "Shuffle [Off] (S)"): NullPlayer's words where it set them, else AIMP's own
    /// (`english.lng`), read by the name the skin wrote, an alias and an action NullPlayer lacks
    /// included; a switch's state; the key that does it in NullPlayer.
    @MainActor func testAKeyWithNoHintIsTitledByItsAction() throws {
        let keys = [("Search", "acSearchQuick"), ("Add", "acMainAddFiles"), ("Report", "acMLMakeReport"), ("Sleep", "acOptionShutdown"),
                    ("Shuffle", "acPlayerShuffle"), ("Library", "acMainShowMusicLibrary"), ("Stop", "acPlayerStop"),
                    ("Converter", "acUtilsAudioConverter"), ("Help", "acHelp")]
        let controls = keys.enumerated().map { i, key in
            """
            <control class="Button" name="\(key.0)"><properties><property name="Bindings"><link Source="\(key.1)" SourcePin="Action" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="\(i * 50),0,0,0" Size="40,20"/></properties></control>
            """
        }.joined()
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="450,20"/></properties>
          <controls>\(controls)</controls>
        </item></items></layout>
        """)
        var host = AIMPSkinHostState()
        host.player.shuffle = true
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 450, height: 20), host: host, state: AIMPSkinState()))
        // A control with no target fails, rather than reading as one with no hint.
        let hint = { (name: String) throws -> String? in
            let target = try XCTUnwrap(frame.targets.first { $0.name == name }, "no \(name) target")
            return frame.hints.first { $0.control == target.control }?.text
        }
        XCTAssertEqual(try hint("Search"), "Quick Search (start / continue) (F3)", "the key that does it here")
        XCTAssertEqual(try hint("Add"), "Add Files", "AIMP's words for the alias the skin wrote")
        XCTAssertEqual(try hint("Report"), "Report... (not available in nullplayer)")
        XCTAssertEqual(try hint("Sleep"), "Sleep timer", "the assigned control names what NullPlayer does")
        XCTAssertEqual(try hint("Shuffle"), "Shuffle [On] (S)", "a switch's state, then NullPlayer's key, not AIMP's")
        XCTAssertNil(try hint("Library"), "AIMP 5.40 shows none on an acMainShow… key")
        XCTAssertEqual(try hint("Stop"), "Stop playback (V)")
        XCTAssertEqual(try hint("Converter"), "Show in Finder", "what it does here, not AIMP's Audio Converter")
        XCTAssertEqual(try hint("Help"), "About", "acHelp opens About here")
    }

    /// A control held in a smaller one shows its tooltip only over the part that draws.
    @MainActor func testAClippedControlsTooltipCoversOnlyWhatShows() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="200,100"/></properties>
          <controls><control class="Panel" name="Holder"><properties><property name="PlaceInfo" margins="10,10,0,0" Size="50,40"/></properties>
            <controls><control class="Button" name="Child"><properties><property name="Bindings">
              <link Source="acPlayerPlay" TargetPin="Action"/><link Source="acPlayerPlay" TargetPin="Hint"/></property>
              <property name="PlaceInfo" margins="0,0,0,0" Size="100,20"/></properties></control></controls>
          </control></controls>
        </item></items></layout>
        """)
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 100), form: nil,
                                                         host: AIMPSkinHostState(), state: AIMPSkinState()))
        let child = try XCTUnwrap(frame.namedRects["Child"])
        XCTAssertGreaterThan(child.width, 60, "the child is wider than its holder")
        XCTAssertNotNil(frame.hint(at: CGPoint(x: child.minX + 5, y: child.midY)))
        XCTAssertNil(frame.hint(at: CGPoint(x: child.minX + 70, y: child.midY)), "past the holder's edge, where it does not draw")
    }

    /// A knob is hit only on its mask's drawn pixels: Crysis 2 Nanosuite rings its transport keys
    /// with a 150-px volume knob, listed after them, and a click in the ring's clear middle reaches
    /// the key there, not the knob.
    @MainActor func testAClickInARingKnobsClearMiddleReachesTheKeyInside() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main">
          <properties><property name="SizeMinimal" value="100,40"/></properties>
          <controls>
            <control class="Button" name="Play"><properties><property name="Bindings"><link Source="acPlayerPlayPause" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="45,15,0,0" Size="10,10"/><property name="Skin" value="Play.Skin"/></properties></control>
            <control class="SliderMasked" name="Volume"><properties><property name="Bindings"><link Source="prvVolume" TargetPin="Action"/></property>
              <property name="PlaceInfo" margins="30,0,0,0" Size="40,40"/><property name="Skin" value="Volume.Skin"/></properties></control>
          </controls>
        </item></items></layout>
        """, files: [("Play.Skin.img", AIMPTestProject.picture(10, 10)), ("Volume.Skin.img", Self.ring())])
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 100, height: 40), host: AIMPSkinHostState(),
                                                         state: AIMPSkinState()))
        XCTAssertTrue(frame.targets.contains { if case .knob = $0.kind { $0.name == "Volume" } else { false } }, "the knob turns")
        XCTAssertEqual(frame.target(at: CGPoint(x: 50, y: 20))?.name, "Play", "the ring's clear middle")
        XCTAssertEqual(frame.target(at: CGPoint(x: 33, y: 20))?.name, "Volume", "on the ring")
    }

    /// A switch is hit on its picture's drawn pixels only where its skin says so
    /// (`SkinHitTestMask` 1). Gentator's mute switch does, a ring over its transport keys, and a click in
    /// its clear middle reaches them; ESET NOD32's does not, and takes a click beside its glyph. A mask that
    /// draws nothing takes none: PCB's Repeat label is a lamp (AIMP 5.40, #1242).
    @MainActor func testASwitchsClearPixelsLetAClickThroughWhereItsSkinNamesAHitMask() throws {
        func reached(_ settings: String, at x: CGFloat = 6, drawn: @escaping (Int) -> Bool = { _ in false }) throws -> String? {
            // The switch over the key, both 8x8 at (2, 10), the switch drawing nothing but its `drawn` columns.
            let skin = try AIMPSkinTestFixtures.skin(objects: [("PlayPauseBtn", nil), ("MuteBtn", nil)], objectSettings: "SkinFrames=6\r\n" + settings,
                                                     pictureSizes: ["PlayPauseBtn": (48, 8), "MuteBtn": (48, 8)], drawnColumns: ["MuteBtn": drawn])
            let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, form: nil))
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, form: nil))
            let play = try XCTUnwrap(frame.targets.firstIndex { $0.name == "PlayPauseBtn" }), mute = try XCTUnwrap(frame.targets.firstIndex { $0.name == "MuteBtn" })
            XCTAssertLessThan(play, mute, "the switch lies over the key")
            return frame.target(at: CGPoint(x: x, y: 14))?.name
        }
        XCTAssertEqual(try reached("SkinHitTestMask=1\r\nSkinHitTestMaskFrame=0\r\n"), "PlayPauseBtn")
        XCTAssertEqual(try reached("SkinHitTestMask=1\r\nSkinHitTestMaskFrame=5\r\n"), "PlayPauseBtn")
        XCTAssertEqual(try reached("SkinHitTestMask=0\r\nSkinHitTestMaskFrame=0\r\n"), "MuteBtn")
        XCTAssertEqual(try reached("SkinHitTestMask=1\r\nSkinHitTestMaskFrame=6\r\n"), "MuteBtn", "past its frames")
        XCTAssertEqual(try reached(""), "MuteBtn")
        // The first frame draws its left half, the last its right half: each takes the click where it draws.
        let halves = { (x: Int) in (0..<4).contains(x) || (44..<48).contains(x) }
        for (named, drawn, clear) in [(0, 3.5, 8.5), (5, 8.5, 3.5)] {
            let settings = "SkinHitTestMask=1\r\nSkinHitTestMaskFrame=\(named)\r\n"
            XCTAssertEqual(try reached(settings, at: drawn, drawn: halves), "MuteBtn", "frame \(named)")
            XCTAssertEqual(try reached(settings, at: clear, drawn: halves), "PlayPauseBtn", "frame \(named)")
        }
    }

    /// A centred picture smaller than its key is hit where it is drawn, not stretched over the key:
    /// Easiness' key that clears the playlist, a 14-px glyph in a key that widens with the window (#1242).
    @MainActor func testANamedHitMaskIsHitWhereItsCentredPictureIsDrawn() throws {
        // Two 4x4 frames, only the first column drawn, in a key 8x8 at (2, 10): at (4, 12).
        let picture = AIMPSkinTestFixtures.ase(width: 8, height: 4, frames: 2, fill: 2, hitTest: (1, 0)) { x, _ in x % 4 == 0 ? 200 : 0 }
        let skin = try AIMPSkinTestFixtures.skin(objects: [("NextBtn", nil)], myimgs: ["NextBtn": picture])
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, form: nil))
        let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, form: nil))
        let hit = (0..<8).flatMap { y in (0..<8).filter { frame.target(at: CGPoint(x: Double($0) + 2.5, y: Double(y) + 10.5))?.name == "NextBtn" }.map { [$0, y] } }
        XCTAssertEqual(hit, [[2, 2], [2, 3], [2, 4], [2, 5]])
    }

    /// A button that names a hit mask takes no click beside it, even with nothing under it, where one
    /// that names none does (AIMP 5.40: Crysis 2 Nanosuite's Next key, #1242).
    @MainActor func testAButtonTakesNoClickBesideTheHitMaskItsSkinNames() throws {
        func reached(_ settings: String) throws -> String? {
            let skin = try AIMPSkinTestFixtures.skin(objects: [("NextBtn", nil)], objectSettings: "SkinFrames=2\r\n" + settings,
                                                     pictureSizes: ["NextBtn": (16, 8)], keyColoured: ["NextBtn"])
            let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, form: nil))
            return try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, form: nil)).target(at: CGPoint(x: 6, y: 14))?.name
        }
        XCTAssertNil(try reached("SkinHitTestMask=1\r\nSkinHitTestMaskFrame=0\r\n"))
        XCTAssertNil(try reached("SkinHitTestMask=1\r\nSkinHitTestMaskFrame=1\r\n"))
        XCTAssertEqual(try reached("SkinHitTestMask=0\r\n"), "NextBtn")
    }

    /// The columns each of five 8-px frames draws, all different: a key's four and one left over.
    private static let fiveFrames = [0..<4, 1..<5, 4..<8, 0..<8, 2..<6]

    /// `NextBtn`, a button 8x8 at (2, 10) with the picture `fiveFrames`.
    private static func fiveFrameButton(_ settings: String) throws -> AIMPSkin {
        try AIMPSkinTestFixtures.skin(objects: [("NextBtn", nil)], objectSettings: "SkinFrames=5\r\n" + settings,
                                      pictureSizes: ["NextBtn": (40, 8)], drawnColumns: ["NextBtn": { fiveFrames[$0 / 8].contains($0 % 8) }])
    }

    /// A key is hit on the frame its picture names, whichever it is, over the one left after its states,
    /// where one that names none is hit (#1242).
    @MainActor func testAKeyIsHitOnTheFrameItsSkinNames() throws {
        func columns(_ settings: String) throws -> [Int] {
            let skin = try Self.fiveFrameButton(settings)
            let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, form: nil))
            let frame = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: size, form: nil))
            return (0..<8).filter { frame.target(at: CGPoint(x: Double($0) + 2.5, y: 14))?.name == "NextBtn" }
        }
        XCTAssertEqual(try columns(""), Array(Self.fiveFrames[4]), "names none: the frame left over")
        for named in Self.fiveFrames.indices {
            XCTAssertEqual(try columns("SkinHitTestMask=1\r\nSkinHitTestMaskFrame=\(named)\r\n"), Array(Self.fiveFrames[named]), "frame \(named)")
        }
    }

    /// A state's frame named as the hit mask is still drawn in that state (#1242).
    @MainActor func testAStatesFrameNamedAsTheHitMaskIsStillDrawn() throws {
        func drawn(naming named: Int, _ point: (inout AIMPSkinInteraction, AIMPSkinControl.ID) -> Void) throws -> Int? {
            let skin = try Self.fiveFrameButton("SkinHitTestMask=1\r\nSkinHitTestMaskFrame=\(named)\r\n")
            guard case .control(let control)? = skin.index.byName["NextBtn"] else { throw AIMPSkinTestFixtures.Missing(name: "NextBtn") }
            var interaction = AIMPSkinInteraction()
            point(&interaction, control.id)
            let layout = AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: .init(), state: .init()), interaction: interaction)
            let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin, form: nil))
            let tree = try XCTUnwrap(layout.tree(size: size))
            guard case .key(_, let frame, _)? = layoutControl(named: "NextBtn", in: tree.root)?.look else { return nil }
            return frame
        }
        XCTAssertEqual(try drawn(naming: 0) { _, _ in }, 0)
        XCTAssertEqual(try drawn(naming: 1) { $0.hovered = $1 }, 1)
        XCTAssertEqual(try drawn(naming: 2) { $0.pressed = $1 }, 2)
    }

    /// A 40x40 knob strip, two frames stacked: a grey ring, then its mask, the same ring grey by
    /// angle (4 px wide, clear inside and out).
    private static func ring() -> Data {
        let (side, frames) = (40, 2)
        var pixels = Data(count: side * side * frames * 4)
        for frame in 0..<frames {
            for y in 0..<side {
                for x in 0..<side {
                    let distance = ((Double(x) - 19.5) * (Double(x) - 19.5) + (Double(y) - 19.5) * (Double(y) - 19.5)).squareRoot()
                    guard distance >= 16, distance < 20 else { continue }
                    let at = ((frame * side + y) * side + x) * 4
                    let grey = UInt8(frame == 0 ? 128 : (atan2(Double(y) - 19.5, Double(x) - 19.5) + .pi) / (2 * .pi) * 255)
                    pixels[at] = grey; pixels[at + 1] = grey; pixels[at + 2] = grey; pixels[at + 3] = 255
                }
            }
        }
        return AIMPTestProject.aclImage(width: side, height: side * frames, pixels: pixels, frames: frames)
    }
}
