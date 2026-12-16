import XCTest
@testable import NullPlayer

/// What a script reads and runs through `FindObject`: a control's `DisplayText` as it shows, and
/// `Execute` on a name the skin declares running the skin's object, not AIMP's action of that name.
@MainActor
final class AIMPSkinScriptObjectTests: XCTestCase {
    private func run(_ body: String, form: String = #"<form name="AIMPMainForm"/>"#, schema: String = "") throws -> AIMPSkinScript.Engine {
        let skin = try AIMPSkinScriptTests.skin(form: form, schema: schema)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>\(body)</compoundstmt></procedure></program>
        """)))
        return engine
    }

    private func found(_ name: String, _ method: String, _ args: String...) -> String {
        "<dsgn><node text=\"FindObject\"/><expr><string text=\"'\(name)'\"/></expr><node text=\"\(method)\"/>"
            + args.map { "<expr><string text=\"'\($0)'\"/></expr>" }.joined() + "</dsgn>"
    }

    /// After `Set('Template', …)` the control shows the new text, and `DisplayText` reads it.
    func testDisplayTextReadsATemplateAScriptSet() throws {
        let form = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="TextDisplay" name="Label"><properties><property name="Template" value="Old"/>
            <property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control></controls>
        </item></items></layout>
        """
        let before = try run(AIMPSkinScriptTests.assign("Where", found("Label", "Get", "DisplayText")), form: form)
        XCTAssertEqual(before.state.script.variables["where"], "Old")
        let after = try run("<callstmt>\(found("Label", "Set", "Template", "New"))</callstmt>"
            + AIMPSkinScriptTests.assign("Where", found("Label", "Get", "DisplayText")), form: form)
        XCTAssertEqual(after.state.script.variables["where"], "New")
    }

    /// A template a script sets reads its `@Lng:` captions as one in the markup does: Telos's
    /// `GWStrings` sets its options form's captions to `'@Lng:48;'`. The key is AIMP's own
    /// `AIMPML\Duration` ("Duration"), as this test skin has no strings of its own; the trailing
    /// spaces go, as the markup's do.
    func testATemplateAScriptSetsReadsItsCaptions() throws {
        let form = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="TextDisplay" name="Label"><properties><property name="Template" value="Old"/>
            <property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control></controls>
        </item></items></layout>
        """
        let engine = try run("<callstmt>\(found("Label", "Set", "Template", "@Lng:AIMPML\\Duration;"))</callstmt>", form: form)
        XCTAssertEqual(engine.state.script["Label"].text, "Duration")
        let trimmed = try run("<callstmt>\(found("Label", "Set", "Template", "@Lng:AIMPML\\Duration;  "))</callstmt>", form: form)
        XCTAssertEqual(trimmed.state.script["Label"].text, "Duration")
    }

    /// A template's `@Lng:` keys expand to no more than a template may hold: a few bytes of keys
    /// naming a long string of the skin's are not kept, and the template stays as it was.
    func testATemplatesLanguageExpansionIsHeldToTheStoredLimit() throws {
        let form = """
        <layout><items><item class="LayoutContainer" name="Main"><properties><property name="SizeMinimal" value="100,50"/></properties>
          <controls><control class="TextDisplay" name="Label"><properties><property name="Template" value="Old"/>
            <property name="PlaceInfo" margins="0,0,0,0" Size="40,20"/></properties></control></controls>
        </item></items></layout>
        """
        let long = String(repeating: "y", count: AIMPSkinTemplate.textLimit + 1)
        let lng = try XCTUnwrap("[Skin]\r\n1=\(long)\r\n2=Short\r\n".data(using: .utf16LittleEndian).map { Data([0xFF, 0xFE]) + $0 })
        let skin = try AIMPSkinScriptTests.skin(form: form, files: [("English.lng", lng)])
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <callstmt>\(found("Label", "Set", "Template", "@Lng:2;"))</callstmt><callstmt>\(found("Label", "Set", "Template", "@Lng:1;"))</callstmt>
        </compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.state.script["Label"].text, "Short", "the long expansion is not kept")
    }

    /// The skin's own counter `acPlayerPlay` is not AIMP's Play; an undeclared action name still runs.
    func testExecuteOnADeclaredNameIsNotAIMPsAction() throws {
        let engine = try run("<callstmt>\(found("acPlayerPlay", "Execute"))</callstmt><callstmt>\(found("acPlayerStop", "Execute"))</callstmt>",
                             schema: #"<providers><provider name="acPlayerPlay" class="LogicalOperatorCounter"/></providers>"#)
        XCTAssertEqual(engine.actions, [.action(.playerStop)])
    }
}
