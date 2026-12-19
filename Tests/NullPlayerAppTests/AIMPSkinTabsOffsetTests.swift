import XCTest
@testable import NullPlayer

/// `TabsOffset`: a tab control's row of tabs set in from its edges (ad-repo/nullplayer#1055). AIMP
/// 5.40 starts FUi v2.1.2's library tabs 170 px in, after the "Media Library" title over the same
/// control; NullPlayer drew its tab over the title.
final class AIMPSkinTabsOffsetTests: XCTestCase {
    private func tabs(_ className: String, offset: String?) throws -> AIMPSkinControl.Tabs {
        let props = offset.map { #"<property name="TabsOffset" value="\#($0)"/>"# } ?? ""
        let bindings = className == "TabControl"
            ? #"<property name="Bindings"><link Source="prvMusicLibraryManager" SourcePin="DataSources" TargetPin="Action"/></property>"#
            : ""
        let node = try AIMPTestProject.node("<control class=\"\(className)\"><properties>\(bindings)\(props)</properties></control>")
        switch AIMPControlClass(node, bindings: AIMPSkinBindings(node, names: .init()), resources: [:], dialect: .modern) {
        case .tabControl(let tabs, _), .playlistTabs(let tabs): return tabs
        default:
            XCTFail("\(className) did not read as a tab control")
            throw CocoaError(.featureUnsupported)
        }
    }

    /// FUi's library tabs: 170 px in from the left of its 590×40 control, the full height.
    func testATabControlsRowStartsTabsOffsetIn() throws {
        let fui = try tabs("TabControl", offset: "170,0,0,0")
        XCTAssertEqual(fui.row(in: CGRect(x: 0, y: 0, width: 590, height: 40)), CGRect(x: 170, y: 0, width: 420, height: 40))
    }

    /// An `.acs3`'s `PlaylistTabs` too (Anime Gold VI's `135,0,0,0`), and all four sides, the top
    /// reaching above the control (`2,-3,2,0`, 32 skins).
    func testPlaylistTabsAndEverySide() throws {
        let control = CGRect(x: 10, y: 20, width: 300, height: 22)
        XCTAssertEqual(try tabs("PlaylistTabs", offset: "135,0,0,0").row(in: control)?.minX, 145)
        XCTAssertEqual(try tabs("PlaylistTabs", offset: "2,-3,2,0").row(in: control), CGRect(x: 12, y: 17, width: 296, height: 25))
        XCTAssertEqual(try tabs("TabControl", offset: "12,0,52,4").row(in: control), CGRect(x: 22, y: 20, width: 236, height: 18))
    }

    /// No `TabsOffset` (or one that will not read) leaves the row the control; one that leaves no
    /// room leaves no row.
    func testNoOffsetIsTheControlAndNoRoomIsNoRow() throws {
        let control = CGRect(x: 0, y: 0, width: 100, height: 20)
        XCTAssertEqual(try tabs("TabControl", offset: nil).row(in: control), control)
        XCTAssertEqual(try tabs("TabControl", offset: "4,0").row(in: control), control)
        XCTAssertNil(try tabs("TabControl", offset: "60,0,40,0").row(in: control))
        XCTAssertNil(try tabs("TabControl", offset: "60,0,60,0").row(in: control), "past the width: an inverted rect, not a row")
        XCTAssertNil(try tabs("PlaylistTabs", offset: "0,15,0,15").row(in: control), "past the height")
    }
}
