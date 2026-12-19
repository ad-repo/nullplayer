import XCTest
@testable import NullPlayer

/// A library list's colours as AIMP 5.40 draws them (ad-repo/nullplayer#1055): its rows' colours,
/// Delphi ones in an `.acs4`'s flat values, ARGB nested or in an `.acs5`; never `ColorContent` or
/// `ColorText`, which AIMP 5.40 sets aside as it converts an `.acs4`.
final class AIMPSkinLibraryColoursTests: XCTestCase {
    private func library(_ style: String, delphi: Bool) throws -> AIMPSkinControl.Library {
        let node = try AIMPTestProject.node("<property name=\"Style\">\(style)</property>")
        return AIMPSkinControl.Library(["Style": node], dialect: AIMPSkinDialect(delphiColors: false, delphiFlatColors: delphi))
    }

    /// FUi v2.1.2's table: white rows, yellow selected ones, dark text; its `ColorContent` and
    /// `ColorText` left out. In AIMP 5.40 the list is white with the selection (255, 204, 0).
    func testAnACS4ListsFlatColoursAreDelphiOnesAndItsRowsFillIt() throws {
        let fui = try library("""
          <property name="ColorContent" value="16777215"/><property name="ColorText" value="12345"/>
          <property name="RowColor1" value="16777215"/><property name="RowColor2" value="16777215"/>
          <property name="RowColorSelected" value="52479"/><property name="RowColorSelectedText" value="2827299"/>
          <property name="RowColorText" value="3420983"/>
          """, delphi: true)
        XCTAssertEqual(fui.fill, 0xFFFF_FFFF)
        XCTAssertEqual(fui.selected, 0xFFFF_CC00, "52479 is $00BBGGRR: yellow, as AIMP's converter writes it (-13312)")
        XCTAssertEqual(fui.selectedText, 0xFF23_242B)
        XCTAssertEqual(fui.rowText, 0xFF37_3334)
    }

    /// `ColorContent` and `ColorText` are no colour of the list's: AIMP 5.40 draws neither (changing
    /// FUi's in AIMP changes nothing).
    func testColorContentAndColorTextAreNotTheLists() throws {
        let list = try library(#"<property name="ColorContent" value="255"/><property name="ColorText" value="255"/>"#, delphi: true)
        XCTAssertNil(list.sources.fill)
        XCTAssertNil(list.sources.rowText)
    }

    /// `clNone` is none (Bliss Dark SMod's tree), and an `.acs4`'s nested `Value` is ARGB (AIMPshield's
    /// `RowColor1` 4294967295, white).
    func testClNoneIsNoneAndANestedValueIsARGB() throws {
        XCTAssertNil(try library(#"<property name="RowColor1" value="536870911"/>"#, delphi: true).fill)
        let nested = try library(#"<property name="RowColor1"><property name="Value" value="4294967295"/></property>"#, delphi: true)
        XCTAssertEqual(nested.fill, 0xFFFF_FFFF)
    }

    /// An `.acs5`'s colours are ARGB; with no `RowColor1` its `BackgroundColor` fills the list.
    func testAnACS5ListsColoursAreARGBAndBackgroundColorStandsIn() throws {
        let flo = try library("""
          <property name="RowColor1"><property name="Value" value="4294967295"/></property>
          <property name="RowColorSelected"><property name="Value" value="4294962134"/></property>
          """, delphi: false)
        XCTAssertEqual(flo.fill, 0xFFFF_FFFF)
        XCTAssertEqual(flo.selected, 0xFFFF_EBD6)
        let background = try library(#"<property name="BackgroundColor"><property name="Value" value="4280295456"/></property>"#, delphi: false)
        XCTAssertEqual(background.fill, 0xFF20_2020)
        XCTAssertNil(try library(#"<property name="RowColorSelected" value="52479"/>"#, delphi: false).selected,
                     "an ARGB colour with no alpha is clear")
    }

    /// The format decides: an `.acs4` (FUi) and an `.acs3` (4X) read them as Delphi colours, an
    /// `.acs5` (A4) as ARGB.
    func testTheFormatSaysWhoseColoursAreDelphiOnes() throws {
        // Loaded outside the assertions: a skin missing from the corpus skips the test (`XCTSkip`)
        // rather than failing it.
        let fui = try AIMPCorpusSkin.load("FUi v2.1.2.acs4"), fourX = try AIMPCorpusSkin.load("4X.acs3")
        let a4 = try AIMPCorpusSkin.load("A4.acs5")
        XCTAssertTrue(fui.index.dialect.delphiFlatColors)
        XCTAssertTrue(fourX.index.dialect.delphiFlatColors)
        XCTAssertFalse(a4.index.dialect.delphiFlatColors)
    }

    /// A spectrum's flat `Color` goes by the same rule (#1055): AIMP 5.40 draws Protoss's `.acs4`
    /// `16695823` light blue (Delphi), and FUi's `3420983` dark grey; read as ARGB both were clear.
    func testAnACS4SpectrumsFlatColourIsADelphiOne() throws {
        XCTAssertEqual(try spectrum(#"<property name="Color" value="16695823"/>"#, delphi: true), 0xFF0F_C2FE)
        XCTAssertEqual(try spectrum(#"<property name="Color" value="16695823"/>"#, delphi: false), 0x00FE_C20F,
                       "an .acs5's stays ARGB")
    }

    /// A script's `Color` is ARGB already (its setter converted the Delphi colour), so restyling writes
    /// it back flat and the spectrum reads it as is: `0xFF000020` is a system colour's range, which a
    /// second Delphi conversion would make black.
    func testAScriptSetSpectrumColourIsNotConvertedAgain() throws {
        let node = try AIMPTestProject.node(#"<control class="SpectrumDisplay" name="S"><properties><property name="Color" value="16695823"/></properties></control>"#)
        let restyled = node.overriding(["Color": "4278190112"])
        let kind = AIMPControlClass(restyled, bindings: AIMPSkinBindings(restyled, names: .init()), resources: [:],
                                    dialect: AIMPSkinDialect(delphiColors: false, delphiFlatColors: true))
        guard case .spectrum(let spectrum) = kind else { return XCTFail("not a spectrum") }
        XCTAssertEqual(spectrum.color, .argb(0xFF00_0020))
    }

    private func spectrum(_ properties: String, delphi: Bool) throws -> UInt32? {
        let node = try AIMPTestProject.node(#"<control class="SpectrumDisplay" name="S"><properties>\#(properties)</properties></control>"#)
        let kind = AIMPControlClass(node, bindings: AIMPSkinBindings(node, names: .init()), resources: [:],
                                    dialect: AIMPSkinDialect(delphiColors: false, delphiFlatColors: delphi))
        guard case .spectrum(let spectrum) = kind, case .argb(let argb)? = spectrum.color else { return nil }
        return argb
    }
}
