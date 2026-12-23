import Foundation
import XCTest
@testable import NullPlayer

enum AIMPScriptFixtures {
    // MARK: - Helpers

    /// A script program whose `Execute` procedure runs `statements`.
    static func execute(_ statements: String) -> String {
        "<program><procedure><name text=\"Execute\"/><compoundstmt>\(statements)</compoundstmt></procedure></program>"
    }

    /// FastScript's tree (`.fsxml`) of `object.method('arg'…)`.
    static func call(_ object: String, _ method: String, _ args: String...) -> String {
        "<dsgn><node text=\"\(object)\"/><node text=\"\(method)\"/>"
            + args.map { "<expr><string text=\"'\($0)'\"/></expr>" }.joined() + "</dsgn>"
    }

    /// FastScript's tree of `name := value`, `value` a tree itself.
    static func assign(_ name: String, _ value: String) -> String {
        "<assignstmt><dsgn><node text=\"\(name)\"/></dsgn><expr>\(value)</expr></assignstmt>"
    }

    /// FastScript's tree of `FindObject('object').Set('property', value)`, `value` a number.
    static func set(_ object: String, _ property: String, _ value: String) -> String {
        setting(object, property, to: "<number text=\"\(value)\"/>")
    }

    /// As `set`, `text` given as text (`'true'`, as Analogue gives it).
    static func set(_ object: String, _ property: String, text: String) -> String {
        setting(object, property, to: "<string text=\"'\(text)'\"/>")
    }

    private static func setting(_ object: String, _ property: String, to value: String) -> String {
        "<callstmt><dsgn><node text=\"FindObject\"/><expr><string text=\"'\(object)'\"/></expr><node text=\"Set\"/>"
            + "<expr><string text=\"'\(property)'\"/></expr><expr>\(value)</expr></dsgn></callstmt>"
    }

    /// `program` compiled and run once from a fresh state; its results are the skin's variables.
    static func run(_ program: String) throws -> AIMPSkinScript.Engine {
        let engine = try engine()
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(program)))
        return engine
    }

    static func engine() throws -> AIMPSkinScript.Engine {
        AIMPSkinScript.Engine(skin: try skin(), host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
    }

    /// A project file (`ACSJ`) holding one main form (empty unless given), any `more` entries, compiled
    /// `scripts` by name (`<name>.fsxml`), and a `Schema.xml` declaring the variables the tests read
    /// their results from: what a script needs of a skin.
    /// `schema` is added to the `Schema.xml` (its `<forms>`, `<providers>`).
    static func skin(form: String = #"<form name="AIMPMainForm"/>"#, entries more: [(String, String)] = [],
                     scripts: [String: String] = [:], files: [(String, Data)] = [], schema extra: String = "") throws -> AIMPSkin {
        let schema = """
        <schema><variables><variable name="Defaulted" value="0"/><variable name="Given" value="0"/><variable name="Seen" value="0"/>
          <variable name="Where" value="" valueType="String"/></variables>\(extra)</schema>
        """
        let entries = ([("AIMPMainForm.xml", form), ("Schema.xml", schema)] + more).map { ($0, Data($1.utf8)) }
            + (try scripts.sorted { $0.key < $1.key }.map { ("\($0.key).fsxml", fsxml(try AIMPTestProject.node($0.value))) }) + files
        return try AIMPSkinLoader.load(data: AIMPTestProject.data(entries))
    }

    /// `tree` as AIMP stores a compiled script (`FSXMLBIN`, `AIMPSkinScript.parse`).
    static func fsxml(_ tree: AIMPNode) -> Data {
        func wide(_ text: String) -> Data {
            Data([UInt8(text.utf16.count & 0xFF), UInt8(text.utf16.count >> 8)]) + (text.data(using: .utf16LittleEndian) ?? Data())
        }
        func encode(_ node: AIMPNode) -> Data {
            // Escaped, so the decoder's entity pass gives each value back as it was (`&` and `"` included).
            let attributes = node.attributes.sorted { $0.key < $1.key }.map { key, value in
                "\(key)=\"\(value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;"))\""
            }.joined(separator: " ")
            return node.children.reduce(wide(node.tag) + wide(attributes) + withUnsafeBytes(of: UInt32(node.children.count).littleEndian) { Data($0) }) {
                $0 + encode($1)
            }
        }
        return Data("FSXMLBIN".utf8) + encode(tree)
    }
}
