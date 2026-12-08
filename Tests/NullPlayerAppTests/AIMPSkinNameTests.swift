import Foundation
import XCTest
@testable import NullPlayer

/// What the engine reads from names alone: the control class, the form role, the commands and
/// actions by their AIMP names.
final class AIMPSkinNameTests: XCTestCase {
    // MARK: - Names

    func testControlClassByName() throws {
        func read(_ name: String?, link: String? = nil, _ props: String = "") throws -> AIMPControlClass {
            let attributes = [name.map { " class=\"\($0)\"" }, link.map { " link=\"\($0)\"" }].compactMap { $0 }.joined()
            let node = try AIMPTestProject.node("<control\(attributes)><properties>\(props)</properties></control>")
            return AIMPControlClass(node, bindings: AIMPSkinBindings(node, names: .init()), resources: [:], dialect: .modern)
        }
        XCTAssertEqual(try read("Button").key?.role, .button)
        XCTAssertEqual(try read("Switch").key?.isKey, true)
        XCTAssertEqual(try read("TextDisplayEx").key?.role, .textDisplay)
        XCTAssertEqual(try read("RunningLine").key?.showsText, true)
        XCTAssertEqual(try read("ScrollBarVertical").key?.role, .picture, "a scroll bar bound to no list is a picture")
        XCTAssertEqual(try read("Mystery").key?.role, .picture)
        XCTAssertEqual(try read(nil).key?.role, .picture)
        XCTAssertEqual(try read("Panel", #"<property name="Color" value="-1"/>"#).key?.fill, .argb(0xFFFF_FFFF))
        guard case .slider(let vertical) = try read("SliderVertical"), vertical.isVertical, !vertical.isSeek else { return XCTFail() }
        guard case .slider(let seek) = try read("SeekBar"), seek.isSeek, !seek.isVertical else { return XCTFail() }
        guard case .selector = try read("SliderMasked") else { return XCTFail("the filmstrip is not a plain slider") }
        guard case .gauge(let reaction) = try read("Gauge"), reaction == nil else { return XCTFail() }
        guard case .playlist = try read("Panel", link: "Playlist") else { return XCTFail("bound to the playlist, the playlist") }
        guard case .search(.playlist, nil) = try read(nil, link: "PlaylistSearch") else { return XCTFail() }
    }

    func testFormRoleByName() {
        XCTAssertEqual(AIMPFormRole("AIMPMainForm"), .main)
        XCTAssertEqual(AIMPFormRole("TA2066_PlaylistWindow"), .playlist)
        XCTAssertEqual(AIMPFormRole("PLWin"), .playlist)
        XCTAssertEqual(AIMPFormRole("RX80_MusicLibraryFrame"), .library)
        XCTAssertEqual(AIMPFormRole("EqualizerFrame"), .equalizer)
        XCTAssertEqual(AIMPFormRole("Menu"), .menu)
        XCTAssertEqual(AIMPFormRole("Win_1"), .other)
        XCTAssertTrue(AIMPFormRole("LyricsFrame").isNullPlayers)
        XCTAssertFalse(AIMPFormRole("EqualizerFrame").isNullPlayers)
    }


    // MARK: - Commands

    /// The action trace and the harness print commands in this form; the live-run baseline is keyed by it.
    func testCommandsPrintAsTheTraceReadsThem() throws {
        XCTAssertEqual(AIMPSkinCommand.action(.playerPlay).description, "acPlayerPlay")
        XCTAssertEqual(AIMPSkinCommand.seek(seconds: 0).description, "seek:0.0")
        XCTAssertEqual(AIMPSkinCommand.set(.equalizerBand(3), 0.25).description, "set:prvEqualizer:3:0.25")
        XCTAssertEqual(AIMPSkinCommand.set(.named("prvReverb"), 0.5).description, "set:prvReverb:0.5")
    }

    /// An action reads once from its AIMP name and prints back as that name; one NullPlayer lacks
    /// keeps the skin's spelling, and a source that is no action (a provider) is none.
    func testActionsReadByTheirAIMPNames() {
        XCTAssertEqual(AIMPAction("acPlayerPlay"), .playerPlay)
        XCTAssertEqual(AIMPAction("acMLAddFiles")?.name, "acMLAddFiles")
        XCTAssertEqual(AIMPAction("acPlayerSeekForward")?.title, "Fast forward")
        XCTAssertEqual(AIMPAction("acPlayerJumpToTime"), .unknown("acPlayerJumpToTime"))
        XCTAssertEqual(AIMPAction("acPlayerJumpToTime")?.name, "acPlayerJumpToTime")
        XCTAssertNil(AIMPAction("prvVolume"))
        for name in ["acPlayerShuffleMode", "acMainDSPManagerEQ", "acPlayableFileShowQTE", "acSearchAdvanced"] {
            XCTAssertEqual(AIMPAction(name)?.name, name)
            XCTAssertNotEqual(AIMPAction(name), .unknown(name))
        }
    }
}
