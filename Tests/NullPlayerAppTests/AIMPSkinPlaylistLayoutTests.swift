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

    /// Without its details a row is its title's line and its padding, the header band as it was: AIMP 5.40
    /// with "Show second line with info" off (ad-repo/nullplayer#1175).
    @MainActor func testARowWithoutDetailsLosesItsSecondLine() throws {
        func item(indents: String) throws -> (with: AIMPSkinPlaylistMetrics, without: AIMPSkinPlaylistMetrics) {
            let resources = try AIMPTestProject.node("""
            <property name="Resources">
              <property name="ItemLine1Font" value="Tahoma,0,15,0"/>
              <property name="ItemLine2Font" value="Tahoma,0,11,0"/>\(indents)
            </property>
            """)
            let style = AIMPSkinControl.Playlist(["Resources": resources], resources: [:], dialect: .init(delphiColors: true, sizesBySkinState: true, listKeepsRoom: true))
            return (.init(style, details: true), .init(style, details: false))
        }
        let plain = try item(indents: ""), indented = try item(indents: #"<property name="ItemIndents" value="22,10,22,10"/>"#)
        XCTAssertEqual(plain.with.item, 4 + 15 + 2 + 11 + 2)
        XCTAssertEqual(plain.without.item, 4 + 15 + 2)
        XCTAssertEqual(indented.with.item, 10 + 15 + 2 + 11 + 10)
        XCTAssertEqual(indented.without.item, 10 + 15 + 10)
        XCTAssertEqual(plain.with.header, plain.without.header)
    }

    /// A one-line row is tall enough for a selected or playing title in a taller font than the normal one's, or its
    /// glyphs are clipped at the row's bottom (the row is 4 px above, 2 px below the title's line).
    @MainActor func testOneLineRowsHoldTheTallestTitleFont() throws {
        let resources = try AIMPTestProject.node("""
        <property name="Resources">
          <property name="ItemLine1Font" value="Tahoma,0,15,0"/>
          <property name="ItemLine1FontSelectedPlaying" value="Tahoma,0,21,0"/>
          <property name="ItemLine2Font" value="Tahoma,0,11,0"/>
        </property>
        """)
        let style = AIMPSkinControl.Playlist(["Resources": resources], resources: [:], dialect: .init(delphiColors: true, sizesBySkinState: true, listKeepsRoom: true))
        let metrics = AIMPSkinPlaylistMetrics(style, details: false)
        XCTAssertEqual(metrics.item, 4 + 21 + 2, "the selected-playing title's 21-px line, not the normal 15")
        XCTAssertEqual(AIMPSkinPlaylistMetrics(style, details: true).item, 4 + 15 + 2 + 11 + 2, "two-line rows keep their layout")
    }

    /// A frame without details draws no second line, and its lit row is the shorter one.
    @MainActor func testAFrameWithoutDetailsDrawsOneLineARow() throws {
        func drawn(details: Bool) throws -> (green: Int, blueRows: Int) {
            let lines = try frameLines(details: details)
            return (lines.joined().filter { $0.g > 100 && $0.r < 40 && $0.b < 40 }.count, lines.filter { $0.contains(where: Self.isBlue) }.count)
        }
        let with = try drawn(details: true), without = try drawn(details: false)
        XCTAssertGreaterThan(with.green, 0, "the second line, in its own colour")
        XCTAssertEqual(without.green, 0)
        XCTAssertGreaterThan(with.blueRows, without.blueRows, "details add a second line to each row")
    }

    /// One-line rows with a taller selected title: it is drawn whole, and the next row, as tall, centres its
    /// own smaller title (AIMP 5.40 on a test copy of Analogue).
    @MainActor func testATallSelectedTitleFitsAndTheOthersAreCentred() throws {
        let lines = try frameLines(details: false, extra: #"<property name="ItemLine1FontSelected" value="Tahoma,255,30,0"/>"#)
        let scale = lines.count / 200
        let band = lines.indices.filter { lines[$0].contains(where: Self.isBlue) }
        let top = try XCTUnwrap(band.first), bottom = try XCTUnwrap(band.last) + 1
        XCTAssertEqual((bottom - top) / scale, 4 + 30 + 2)
        let red = lines.indices.filter { lines[$0].contains { $0.r > 200 && $0.g < 60 && $0.b < 60 } }
        XCTAssertGreaterThan(try XCTUnwrap(red.first), top)
        XCTAssertLessThan(try XCTUnwrap(red.last), bottom - 1, "the tall title is not cut off")
        let white = (bottom..<bottom + bottom - top).filter { lines[$0].contains { $0.r > 150 && $0.g > 150 && $0.b > 150 } }
        let middle = Double(try XCTUnwrap(white.first) + XCTUnwrap(white.last) + 1) / 2 - Double(bottom)
        XCTAssertEqual(middle / Double(scale), 4 + 15, accuracy: 3, "the 15-px title, in the middle of the 30-px line")
    }

    private typealias Pixel = (r: Int, g: Int, b: Int)
    private static func isBlue(_ pixel: Pixel) -> Bool { pixel == (0, 0, 255) }

    /// The pixel lines of a 200 x 200 playlist: five tracks, the second selected on blue, white titles, green details.
    @MainActor private func frameLines(details: Bool, extra: String = "") throws -> [[Pixel]] {
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", """
            <layout><items><item class="LayoutContainer" name="Main">
              <properties><property name="SizeMinimal" value="200,200"/></properties>
              <controls><control class="Playlist" name="List" link="Playlist"><properties>
                <property name="PlaceInfo" margins="0,0,0,0" Size="200,200"/>
                <property name="Resources">
                  <property name="BackgroundColor" value="-16777216"/>
                  <property name="ItemLine1Font" value="Tahoma,16777215,15,0"/>
                  <property name="ItemLine2Font" value="Tahoma,65280,11,0"/>\(extra)
                  <property name="ItemBackgroundColors"><property name="SelectedInactive" value="-16776961"/></property>
                </property>
              </properties></control></controls>
            </item></items></layout>
            """)]))
        var state = AIMPSkinState()
        state.lists.select(1)
        var player = AIMPSkinPlayerSnapshot.probe
        player.playlist = .init(rows: (1...5).map { .init(title: "Track \($0)", seconds: 120, codec: "MP3", sampleRate: 44100, bitrate: 320) })
        player.playlistIndex = -1
        player.playlistShowsDetails = details
        let image = try XCTUnwrap(AIMPSkinRenderer.frame(skin, size: CGSize(width: 200, height: 200), host: AIMPSkinHostState(player: player),
                                                         state: state, windowIsKey: false)).image
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (0..<height).map { y in
            (0..<width).map { x in
                let at = (y * width + x) * 4
                return (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
            }
        }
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
