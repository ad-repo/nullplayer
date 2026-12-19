import XCTest
@testable import NullPlayer

/// The playlist as AIMP lays it out: a header over each group, each track on two lines with its
/// format and size under the title (eX-Black's, AIMP 5.40's sample playlist).
final class AIMPSkinPlaylistLayoutTests: XCTestCase {
    /// Rows of their own heights, a header band above the first of each group; a click over a header
    /// picks no track.
    func testRowsCarryTheirGroupsHeaders() {
        let groups = ["a", "a", "b", "b", "b"]
        let rows = AIMPSkinLayout.Rows(top: 0, count: groups.count, room: 100, metrics: .init(item: 0, header: 0)) { row in
            (row == 0 || groups[row] != groups[row - 1] ? 20 : 0, 30)
        }
        XCTAssertEqual(rows.slots.map(\.top), [0, 50, 80])
        XCTAssertEqual(rows.slots.map(\.header), [20, 0, 20])
        XCTAssertEqual(rows.visible, 2, "the third row, 80-130, runs past the 100-px list")
        XCTAssertNil(rows.row(at: 10), "the first group's header")
        XCTAssertEqual(rows.row(at: 25), 0)
        XCTAssertEqual(rows.row(at: 60), 1)
        XCTAssertNil(rows.row(at: 90), "the second group's header")
    }

    /// Scrolled past the end, the list stops where its last row shows at the bottom.
    func testRowsStopAtTheLastRow() {
        let rows = AIMPSkinLayout.Rows(top: 10, count: 5, room: 70, metrics: .init(item: 0, header: 0)) { _ in (0, 30) }
        XCTAssertEqual(rows.first, 3)
        XCTAssertEqual(rows.slots.map(\.row), [3, 4])
    }

    /// The last row that can be at the top is where the last rows fit at the bottom, not the count
    /// less the rows in view at the top: a header band on the last track lets one row fewer show.
    func testRowsKnowTheLastRowThatCanBeAtTheTop() {
        let rows = AIMPSkinLayout.Rows(top: 0, count: 10, room: 30, metrics: .init(item: 0, header: 0)) { row in (row == 9 ? 10 : 0, 10) }
        XCTAssertEqual(rows.visible, 3)
        XCTAssertEqual(rows.lastTop, 8, "rows 8 and 9 (its header and itself) fill the 30 px")
        XCTAssertEqual(AIMPSkinLayout.Rows(top: 0, count: 2, room: 30, metrics: .init(item: 0, header: 0)) { _ in (0, 10) }.lastTop, 0, "all in view")
    }

    /// AIMP's second line: `MP3 :: 22 kHz, 32 kbps, 614.13 KB`.
    func testATracksDetailsReadAsAIMPs() {
        let row = AIMPSkinPlayerSnapshot.Playlist.Row(title: "Sample Artist - Sample Track 1", seconds: 158, bytes: 628_869,
                                                      group: "sample", codec: "MP3", sampleRate: 22050, bitrate: 32)
        XCTAssertEqual(row.details, "MP3 :: 22 kHz, 32 kbps, 614.13 KB")
        XCTAssertEqual(AIMPSkinPlayerSnapshot.Playlist.Row(title: "Stream", seconds: 0).details, "")
    }

    /// The header's and second line's fonts, and the marks and switches by their earlier names too.
    @MainActor func testAPlaylistReadsItsHeaderSecondLineAndMarks() throws {
        let resources = try AIMPTestProject.node("""
        <property name="Resources">
          <property name="HeaderFont" value="Segoe UI,5460819,13,0"/>
          <property name="ItemLine1Font" value="Segoe UI,4802889,15,0"/>
          <property name="ItemLine2Font" value="Tahoma,6710886,11,0"/>
          <property name="HeaderExpandButtons" value="Playlist.Resources.HeaderExpandButtons"/>
          <property name="SkinMarks" value="Playlist.Resources.SkinMarks"/>
          <property name="SkinSwitches" value="Playlist.Resources.SkinSwitches"/>
        </property>
        """)
        let style = AIMPSkinControl.Playlist(["Resources": resources], resources: [:], dialect: .init(delphiColors: true, sizesBySkinState: true, listKeepsRoom: true))
        XCTAssertEqual(style.headerFont.height, 13)
        XCTAssertEqual(style.look(.normal, .inactive).font?.height, 15)
        XCTAssertEqual(style.look(.normal, .inactive).detailFont?.height, 11)
        XCTAssertEqual(style.expandButtons, "Playlist.Resources.HeaderExpandButtons")
        XCTAssertEqual(style.marks, "Playlist.Resources.SkinMarks")
        XCTAssertEqual(style.switches, "Playlist.Resources.SkinSwitches")
    }

    /// A flat playing and selected row's fonts are `ItemLine1FontSelectedPlaying` and
    /// `ItemLine2FontSelectedPlaying`, in the order of `ItemHighlightColorSelectedPlaying`: 4X's orange
    /// title, as AIMP 5.40 draws it (ad-repo/nullplayer#1057), not the normal font.
    @MainActor func testAFlatPlayingAndSelectedRowReadsItsOwnFonts() throws {
        let resources = try AIMPTestProject.node("""
        <property name="Resources">
          <property name="ItemLine1Font" value="Tahoma,16119285,13,0"/>
          <property name="ItemLine1FontPlaying" value="Tahoma,723723,13,0"/>
          <property name="ItemLine1FontSelected" value="Tahoma,15461355,13,0"/>
          <property name="ItemLine1FontSelectedPlaying" value="Tahoma,2002925,13,0"/>
          <property name="ItemLine2Font" value="Tahoma,8421504,11,0"/>
          <property name="ItemLine2FontSelectedPlaying" value="Tahoma,2002925,10,0"/>
        </property>
        """)
        let style = AIMPSkinControl.Playlist(["Resources": resources], resources: [:], dialect: .init(delphiColors: true, sizesBySkinState: true, listKeepsRoom: true))
        XCTAssertEqual(style.look(.playingSelected, .inactive).font?.color, AIMPSkinFont(flat: "Tahoma,2002925,13,0")?.color)
        XCTAssertEqual(style.look(.playing, .inactive).font?.color, AIMPSkinFont(flat: "Tahoma,723723,13,0")?.color)
        XCTAssertEqual(style.look(.selected, .inactive).font?.color, AIMPSkinFont(flat: "Tahoma,15461355,13,0")?.color)
        XCTAssertEqual(style.look(.playingSelected, .inactive).detailFont?.height, 10)
    }
}
