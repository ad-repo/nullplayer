import Foundation
import XCTest
@testable import NullPlayer

/// Resources, colours and fonts through their aliases, and the scalar values documents hold.
final class AIMPSkinResourceTests: XCTestCase {
    func testColoursFollowResourcesAndLinks() throws {
        func resource(_ xml: String) throws -> AIMPSkinResource { AIMPSkinResource(["Resource": try AIMPTestProject.node(xml)]) }
        let resources = [
            "Content.Background": try resource(#"<property name="Resource"><property name="ID" value="Content.Background.Dark"/></property>"#),
            "Content.Background.Dark": try resource(#"<property name="Resource"><property name="Value" value="4282137660"/></property>"#),
            "Content.Background.Light": try resource(#"<property name="Resource"><property name="Value" value="4294967295"/></property>"#),
        ]
        XCTAssertEqual(AIMPSkin.color("Content.Background", in: resources), 0xFF3C_3C3C, "a resource naming another")
        XCTAssertEqual(AIMPSkin.color("Content.Background", in: resources, links: ["Content.Background": "Content.Background.Light"]),
                       0xFFFF_FFFF, "a theme a script repointed")
        XCTAssertNil(AIMPSkin.color("clrNone", in: resources))
    }

    /// Images, colours and fonts resolve through one resolver: a `link` or an `ID` naming another
    /// resource, and a script's repointing first.
    func testResourcesResolveOneWayForImagesColoursAndFonts() throws {
        func resource(_ xml: String) throws -> AIMPSkinResource { AIMPSkinResource(["Resource": try AIMPTestProject.node(xml)]) }
        let resources = [
            "Bobina": try resource(#"<property name="Resource" link="Bob"/>"#),
            "Bob": try resource(#"<property name="Resource" value="BobResource"/>"#),
            "Font.Title": try resource(#"<property name="Resource"><property name="ID" value="Font.Big"/><property name="Color" value="4278190335"/></property>"#),
            "Font.Big": try resource(#"<property name="Resource"><property name="Name" value="Arial"/><property name="Height" value="20"/></property>"#),
            "Font.Small": try resource(#"<property name="Resource"><property name="Height" value="9"/></property>"#),
        ]
        let bob = AIMPSkin.resource("Bobina", in: resources)
        XCTAssertEqual(bob?.id, "Bob")
        XCTAssertEqual(bob?.entry?.value, "BobResource")
        XCTAssertEqual(AIMPSkin.resource("Picture", in: resources)?.id, "Picture", "an entry named directly")
        XCTAssertEqual(AIMPSkin.resource("Self", in: ["Self": try resource(#"<property name="Resource" link="Self"/>"#)])?.id, "Self",
                       "one naming itself is itself")
        XCTAssertNil(AIMPSkin.resource("Ping", in: ["Ping": try resource(#"<property name="Resource" link="Pong"/>"#),
                                                     "Pong": try resource(#"<property name="Resource" link="Ping"/>"#)]))

        let font = AIMPSkinFont(try AIMPTestProject.node(#"<property name="Font"><property name="ID" value="Font.Title"/></property>"#), resources: resources)
        XCTAssertEqual(font.name, "Arial", "a font resource naming another")
        XCTAssertEqual(font.height, 20)
        XCTAssertEqual(font.color, 0xFF00_00FF, "its own colour over the font it names")
        XCTAssertEqual(font.resource?.id, "Font.Title")
        let repointed = try XCTUnwrap(AIMPSkin.resource("Font.Title", in: resources, links: ["Font.Title": "Font.Small"])?.chain)
        XCTAssertEqual(AIMPSkinFont(resource: repointed), AIMPSkinFont(name: "Tahoma", height: 9, bold: false, color: 0xFFFF_FFFF),
                       "a font a script repointed")
        var sized = font
        sized.height = 30
        let drawn = sized.resolved(in: resources, links: ["Font.Title": "Font.Small"])
        XCTAssertEqual(drawn.name, "Tahoma", "the repointed resource's face")
        XCTAssertEqual(drawn.height, 30, "what the skin set over the resource stays")
        XCTAssertEqual(font.resolved(in: resources, links: [:]), font)
    }

    /// A chain of redirects resolves however long it is, scripts' links and the skin's aliases
    /// alike; one that comes round again names nothing.
    func testLongAliasChainsResolveAndLoopsStop() throws {
        func resource(_ xml: String) throws -> AIMPSkinResource { AIMPSkinResource(["Resource": try AIMPTestProject.node(xml)]) }
        var resources: [String: AIMPSkinResource] = ["R12": try resource(#"<property name="Resource" value="End"/>"#)]
        for step in 0..<12 { resources["R\(step)"] = try resource("<property name=\"Resource\" link=\"R\(step + 1)\"/>") }
        XCTAssertEqual(AIMPSkin.resource("R0", in: resources)?.entry?.value, "End", "twelve aliases")
        XCTAssertEqual(AIMPSkin.resource("Start", in: resources, links: ["Start": "R0"])?.entry?.value, "End", "a link, then the aliases")
        resources["R12"] = try resource(#"<property name="Resource" link="R3"/>"#)
        XCTAssertNil(AIMPSkin.resource("R0", in: resources), "a loop nine names round")
        // A hostile 50,000-name chain resolves in one pass, the first-named last.
        var long: [String: AIMPSkinResource] = ["L50000": try resource(#"<property name="Resource" value="End"/>"#)]
        for step in 0..<50_000 { long["L\(step)"] = try resource("<property name=\"Resource\" link=\"L\(step + 1)\"/>") }
        let chain = try XCTUnwrap(AIMPSkin.resource("L0", in: long)?.chain)
        XCTAssertEqual(chain.count, 50_001)
        XCTAssertEqual(chain.first?.value, "End", "the terminal resource first")
        XCTAssertEqual(chain.last?.alias, "L1", "the first-named last")
    }

    /// A setting a control declares over its font resource stays when a script repoints the resource,
    /// even where it equals what the resource gave; what it left to the resource follows it.
    func testDeclaredFontSettingsStayWhenTheResourceIsRepointed() throws {
        func resource(_ xml: String) throws -> AIMPSkinResource { AIMPSkinResource(["Resource": try AIMPTestProject.node(xml)]) }
        let resources = [
            "Font.Big": try resource(#"<property name="Resource"><property name="Name" value="Arial"/><property name="Height" value="20"/></property>"#),
            "Font.Small": try resource(#"<property name="Resource"><property name="Name" value="Tahoma"/><property name="Height" value="9"/></property>"#),
        ]
        let font = AIMPSkinFont(try AIMPTestProject.node(#"<property name="Font"><property name="ID" value="Font.Big"/><property name="Height" value="20"/></property>"#),
                                resources: resources)
        let drawn = font.resolved(in: resources, links: ["Font.Big": "Font.Small"])
        XCTAssertEqual(drawn.height, 20, "declared, though the resource gave the same")
        XCTAssertEqual(drawn.name, "Tahoma", "left to the resource")
    }

    /// A state font that inherits the normal one's resource keeps the settings the normal font declared
    /// over it, when it declares none of its own; one naming a resource of its own declares only its own.
    func testAStateFontInheritsTheDeclaredSettingsOfTheResourceItKeeps() throws {
        func resource(_ xml: String) throws -> AIMPSkinResource { AIMPSkinResource(["Resource": try AIMPTestProject.node(xml)]) }
        let resources = [
            "Font.Big": try resource(#"<property name="Resource"><property name="Name" value="Arial"/><property name="Height" value="20"/></property>"#),
            "Font.Small": try resource(#"<property name="Resource"><property name="Name" value="Tahoma"/><property name="Height" value="9"/></property>"#),
        ]
        let normal = AIMPSkinFont(try AIMPTestProject.node(#"<property name="Font"><property name="ID" value="Font.Big"/><property name="Height" value="20"/></property>"#),
                                  resources: resources)
        let links = ["Font.Big": "Font.Small"]
        let hot = AIMPSkinFont(try AIMPTestProject.node(#"<property name="Hot"/>"#), resources: resources, fallback: normal)
        XCTAssertEqual(hot.resolved(in: resources, links: links).height, 20, "the normal font's declared height, kept")
        XCTAssertEqual(hot.resolved(in: resources, links: links).name, "Tahoma", "left to the resource")
        let own = AIMPSkinFont(try AIMPTestProject.node(#"<property name="Hot"><property name="ID" value="Font.Small"/></property>"#),
                               resources: resources, fallback: normal)
        XCTAssertEqual(own.resolved(in: resources, links: links).height, 9, "its own resource declares nothing of the normal font's")
    }

    /// A texture linked to one that allows coloration is drawn in the colour it names itself: the rule
    /// in Soot's settings (`texSeparatorImportPreview`, `texSeparatorHorz` in `clrBackgroundTop`) is
    /// light grey in AIMP 5.40, its picture black. With coloration allowed nowhere it keeps its own.
    func testATextureTakesItsColourWhereTheOneItLinksAllowsIt() throws {
        func tint(_ allows: String) throws -> UInt32? {
            let schema = """
            <schema><forms><form name="AIMPMainForm"/></forms><properties><resources>
              <item><property name="ID" value="Grey"/><property name="ResourceClassName" value="TACLResourceColor"/>
                <property name="Resource"><property name="Value" value="4293651435"/></property></item>
              <item><property name="ID" value="Line"/><property name="ResourceClassName" value="TASETexture"/>
                <property \(allows) name="Resource" value="LineResource"/></item>
              <item><property name="ID" value="Rule"/><property name="ResourceClassName" value="TASETexture"/>
                <property ColorID="Grey" ColorMode="0" link="Line" name="Resource"/></item></resources></properties></schema>
            """
            let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)),
                                                 ("Schema.xml", Data(schema.utf8)), ("LineResource.img", AIMPTestProject.picture(4, 1))])
            return try XCTUnwrap(skin.image("Rule")).tint
        }
        XCTAssertEqual(try tint(#"AllowColoration="1""#), 0xFFEB_EBEB)
        XCTAssertNil(try tint(""))
    }

    /// The requested texture's colour wins over the one it links to.
    func testTheRequestedTextureColourWinsOverTheOneItLinksTo() throws {
        let schema = """
        <schema><forms><form name="AIMPMainForm"/></forms><properties><resources>
          <item><property name="ID" value="Grey"/><property name="ResourceClassName" value="TACLResourceColor"/>
            <property name="Resource"><property name="Value" value="4293651435"/></property></item>
          <item><property name="ID" value="Black"/><property name="ResourceClassName" value="TACLResourceColor"/>
            <property name="Resource"><property name="Value" value="4278190080"/></property></item>
          <item><property name="ID" value="Line"/><property name="ResourceClassName" value="TASETexture"/>
            <property ColorID="Black" ColorMode="0" name="Resource" value="LineResource"/></item>
          <item><property name="ID" value="Rule"/><property name="ResourceClassName" value="TASETexture"/>
            <property AllowColoration="1" ColorID="Grey" ColorMode="0" link="Line" name="Resource"/></item></resources></properties></schema>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)),
                                             ("Schema.xml", Data(schema.utf8)), ("LineResource.img", AIMPTestProject.picture(4, 1))])
        XCTAssertEqual(try XCTUnwrap(skin.image("Rule")).tint, 0xFFEB_EBEB)
    }

    /// A repointed font resource brings its height's kind (letters' or line's) with its height, and
    /// its `ColorID` in place of the one the old resource gave; a `ColorID` the control declared stays.
    func testARepointedFontResourceBringsItsEmHeightAndColorID() throws {
        func resource(_ xml: String) throws -> AIMPSkinResource { AIMPSkinResource(["Resource": try AIMPTestProject.node(xml)]) }
        let resources = [
            "Font.Light": try resource(#"<property name="Resource"><property name="Height" value="-20"/><property name="ColorID" value="Light"/></property>"#),
            "Font.Dark": try resource(#"<property name="Resource"><property name="Height" value="20"/><property name="ColorID" value="Dark"/></property>"#),
            "Light": try resource(#"<property name="Resource"><property name="Value" value="4294967295"/></property>"#),
            "Dark": try resource(#"<property name="Resource"><property name="Value" value="4278190080"/></property>"#),
        ]
        let font = AIMPSkinFont(try AIMPTestProject.node(#"<property name="Font"><property name="ID" value="Font.Light"/></property>"#), resources: resources)
        XCTAssertTrue(font.emHeight)
        XCTAssertEqual(font.colorID, "Light")
        let drawn = font.resolved(in: resources, links: ["Font.Light": "Font.Dark"])
        XCTAssertEqual(drawn.height, 20)
        XCTAssertFalse(drawn.emHeight, "the line's height, as the new resource has it")
        XCTAssertEqual(drawn.colorID, "Dark", "the inherited ColorID follows the resource")
        XCTAssertEqual(drawn.color, 0xFF00_0000)
        let own = AIMPSkinFont(try AIMPTestProject.node(#"<property name="Font"><property name="ID" value="Font.Light"/><property name="ColorID" value="Light"/></property>"#),
                               resources: resources)
        XCTAssertEqual(own.resolved(in: resources, links: ["Font.Light": "Font.Dark"]).colorID, "Light", "declared by the control")
    }

    /// A resource's empty `link` names nothing: its nested `ID` does.
    func testAnEmptyLinkFallsBackToTheNestedID() throws {
        let entry = AIMPSkinResource.Entry(try AIMPTestProject.node(#"<property name="Resource" link=""><property name="ID" value="Picture"/></property>"#))
        XCTAssertEqual(entry.alias, "Picture")
        XCTAssertEqual(AIMPSkinResource.Entry(try AIMPTestProject.node(#"<property name="Resource" link="Other"><property name="ID" value="Picture"/></property>"#)).alias,
                       "Other", "a link that names something comes first")
    }

    /// An item's colour given in a nested `Value` is read, but is not one it declares: as AIMP 5.40
    /// draws Windows Media Player 8 and 9, whose title strips would otherwise paint over their search box.
    func testAColourInANestedValueIsNotDeclared() throws {
        func item(_ color: String) throws -> AIMPSkinItem {
            AIMPSkinItem(try AIMPTestProject.node("<item name=\"Panel\"><properties>\(color)</properties></item>"),
                         parentIsRow: true, compile: { _ in XCTFail("no controls"); fatalError() }, names: AIMPSkinIndex.Names())
        }
        let nested = try item(#"<property name="Color"><property name="Value" value="4278190335"/></property>"#)
        XCTAssertEqual(nested.color, .argb(0xFF00_00FF))
        XCTAssertFalse(nested.declaresColor)
        XCTAssertTrue(try item(#"<property name="Color" value="4278190335"/>"#).declaresColor)
        XCTAssertFalse(try item("").declaresColor)
    }

    /// A text document's `CDATA` is its element's text, with the text around it.
    func testCDATAIsAnElementsText() throws {
        XCTAssertEqual(try AIMPTestProject.node("<caption>Now <![CDATA[<playing>]]></caption>").text, "Now <playing>")
    }

    /// A `FileInfo` template's playing row, clock and day count towards its fingerprint where it
    /// shows them, and only there: the clock does not move a title's.
    func testTheTemplateFingerprintFollowsWhatTheTemplateShows() {
        var player = AIMPSkinPlayerSnapshot()
        let before = (title: player.templateFingerprint("%T"), row: player.templateFingerprint("%IN. %T"), lower: player.templateFingerprint("%in"),
                      clock: player.templateFingerprint("%TC"), day: player.templateFingerprint("%DC"))
        player.playlistIndex += 1
        player.timeOfDay += 1
        player.today = Date(timeIntervalSince1970: 86_400 * 400)
        XCTAssertEqual(player.templateFingerprint("%T"), before.title)
        XCTAssertNotEqual(player.templateFingerprint("%IN. %T"), before.row)
        XCTAssertNotEqual(player.templateFingerprint("%in"), before.lower, "Dark v1.7's tag writes it lowercase")
        XCTAssertEqual(player.templateFingerprint("%Info"), AIMPSkinPlayerSnapshot().templateFingerprint("%Info"), "a longer field is not the row")
        XCTAssertEqual(player.templateFingerprint("%IN2"), AIMPSkinPlayerSnapshot().templateFingerprint("%IN2"), "nor one with digits after it")
        XCTAssertNotEqual(player.templateFingerprint("%TC"), before.clock)
        XCTAssertNotEqual(player.templateFingerprint("%DC"), before.day)
    }

    func testDelphiColoursReadAsARGB() {
        XCTAssertEqual(AIMPSkinColor.argb(delphi: 0x0033_66CC), 0xFFCC_6633, "$00BBGGRR, opaque")
        XCTAssertEqual(AIMPSkinColor.argb(delphi: 0x80FF_0000), 0x80FF_0000, "the top byte set: ARGB already")
        XCTAssertEqual(AIMPSkinColor.argb(delphi: 0xFF00_0005), 0xFFFF_FFFF, "a system colour (the window's)")
        XCTAssertEqual(AIMPSkinColor.argb(delphi: 0x1FFF_FFFF), 0, "clNone: clear")
        XCTAssertEqual(AIMPSkinColor.argb(delphi: 0x2000_0000), 0, "clDefault: clear")
    }
}
