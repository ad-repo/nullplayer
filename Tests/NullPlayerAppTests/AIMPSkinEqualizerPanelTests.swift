import AppKit
import XCTest
@testable import NullPlayer

/// Sento Dark Elegance's equalizer window, as AIMP 5.40 draws it: its `EqualizerDisplay` curve in
/// the `.acs3` file's Delphi colours, and the panel's "EQ DISABLED" frame, picked by the panel's
/// `State` binding to the equalizer switch, while the equalizer is off.
final class AIMPSkinEqualizerPanelTests: XCTestCase {
    private func display(curve: String, preamp: String, delphi: Bool) throws -> (preamp: UInt32?, curve: UInt32?) {
        let node = try AIMPTestProject.node("""
            <control class="EqualizerDisplay"><properties>
              <property name="ColorCurve" value="\(curve)"/><property name="ColorPreamp" value="\(preamp)"/>
            </properties></control>
            """)
        let kind = AIMPControlClass(node, bindings: AIMPSkinBindings(node, names: .init()), resources: [:],
                                    dialect: delphi ? .init(delphiColors: true) : .modern)
        guard case .equalizer(let preamp, let curve) = kind else {
            XCTFail("not an equalizer display: \(kind)")
            throw CocoaError(.featureUnsupported)
        }
        return (preamp, curve)
    }

    /// `.acs3`: a Delphi colour, `$00BBGGRR`, opaque. Sento's `8305618` is the gold AIMP's own
    /// conversion of the skin writes as `-2966658`, `0xFFD2BB7E`.
    func testAnACS3DisplayReadsDelphiColours() throws {
        let lines = try display(curve: "8305618", preamp: "4473924", delphi: true)
        XCTAssertEqual(lines.curve, 0xFFD2_BB7E)
        XCTAssertEqual(lines.preamp, 0xFF44_4444)
        XCTAssertEqual(try display(curve: "0", preamp: "0", delphi: true).curve, 0xFF00_0000, "clBlack, not clear")
        let none = try display(curve: "536870912", preamp: "536870911", delphi: true)
        XCTAssertNil(none.preamp, "clNone draws no line")
        XCTAssertNil(none.curve, "clDefault draws no line")
    }

    /// `.acs4` on: ARGB, where a colour with no alpha is clear and draws nothing.
    func testAModernDisplayReadsARGB() throws {
        let lines = try display(curve: "-2966658", preamp: "8305618", delphi: false)
        XCTAssertEqual(lines.curve, 0xFFD2_BB7E)
        XCTAssertNil(lines.preamp, "no alpha: clear")
    }

    /// A `LayoutContainer` bound to a `State` shows the frame it reads, as a `LayoutTexture` does:
    /// frame 1 (white here) while the equalizer is off, frame 0 (clear) while it is on.
    func testAContainersStatePicksItsPicturesFrame() throws {
        let main = """
            <layout><items><item class="LayoutContainer" name="EQ"><properties>
              <property name="Alignment" value="laClient"/>
              <property name="Bindings"><link Source="acEqualizerSwitch" SourcePin="State" TargetPin="State" Expression="Not Value"/></property>
              <property name="Texture" value="Panel"/>
            </properties></item></items></layout>
            """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8)),
                                             ("Panel.img", AIMPTestProject.picture(20, 40, frames: 2) { frame, _, _ in frame == 1 })])
        func alpha(equalizerOn: Bool) throws -> UInt8 {
            var host = AIMPSkinHostState()
            host.player.eqEnabled = equalizerOn
            let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 20, height: 20), host: host)).image
            let rep = NSBitmapImageRep(cgImage: image)
            let color = try XCTUnwrap(rep.colorAt(x: 10 * rep.pixelsWide / image.width, y: 10 * rep.pixelsHigh / image.height))
            return UInt8((color.alphaComponent * 255).rounded())
        }
        XCTAssertEqual(try alpha(equalizerOn: false), 255, "off: the panel's second frame")
        XCTAssertEqual(try alpha(equalizerOn: true), 0, "on: its first")
    }
}
