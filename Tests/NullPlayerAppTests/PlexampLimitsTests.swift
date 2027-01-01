import XCTest
import ZIPFoundation
@testable import NullPlayer

/// A malformed skin is refused or cut short, never a crash or a hang (`PlexampLimits`). Each runs on a thread with the
/// 512 KB a skin's own loading and drawing threads have.
final class PlexampLimitsTests: XCTestCase {
    private func onSkinThread(_ body: @escaping () throws -> Void) throws {
        let done = expectation(description: "done")
        var failure: Error?
        let thread = Thread {
            do { try body() } catch { failure = error }
            done.fulfill()
        }
        thread.stackSize = 512 * 1_024
        thread.start()
        wait(for: [done], timeout: 60)
        if let failure { throw failure }
    }

    private func machine(_ program: String) throws -> PlexampMachine {
        try PlexampSkinProgram.makeMachine(program: program, library: nil, settings: [], published: [])
    }

    private func skin(_ json: [String: Any]) throws -> PlexampSkin {
        try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/limits.json"), name: "Limits",
                                                    json: json.merging(["format": 0, "name": "Limits"]) { $1 }, root: nil))
    }

    /// A skin published for a later level says which when it fails, and lists it as a problem when it loads all the same.
    func testASkinForALaterLevelSaysSo() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        func load(_ level: Int, program: String) throws -> PlexampSkin {
            let json: [String: Any] = ["format": 0, "name": "Later", "root": ["type": "box"], "program": program, "published": ["requires": level]]
            try JSONSerialization.data(withJSONObject: json).write(to: file)
            return try PlexampSkin(url: file)
        }
        let ours = PlexampSkin.engineLevel, broken = "void main() { nothing = 1.0; }"
        XCTAssertThrowsError(try load(ours + 2, program: broken)) {
            XCTAssertTrue("\($0)".contains("level \(ours + 2)") && "\($0)".contains("level \(ours)."), "\($0)")
        }
        XCTAssertThrowsError(try load(ours, program: broken)) { XCTAssertFalse("\($0)".contains("level"), "\($0)") }
        XCTAssertEqual(PlexampPresentedSkin(skin: try load(ours + 2, program: "void main() {}")).problems.count, 1)
        XCTAssertEqual(try load(ours, program: "void main() {}").fileProblems(), [])
    }

    func testAFunctionThatCallsItselfEnds() throws {
        try onSkinThread {
            for body in ["return f(x + 1.0) + 1.0;", "return f(x) + f(x + 1.0);"] {
                let m = try self.machine("state float after; out float y; float f(float x) { \(body) } void main() { y = f(0.0); after += 1.0; }")
                m.beginFrame(); m.runMain()
                XCTAssertEqual(m["after"], .float(1), "the rest of the program still runs")
            }
        }
    }

    /// Three loops of 4,096 inside each other would take hours; the next frame has its operations back.
    func testNestedLoopsRunOutOfOperations() throws {
        try onSkinThread {
            let m = try self.machine("""
            state float frames;
            void main() {
                frames += 1.0;
                for (int i = 0; i < 4096; i++) { for (int j = 0; j < 4096; j++) { for (int k = 0; k < 4096; k++) { } } }
            }
            """)
            m.beginFrame(); m.runMain()
            XCTAssertGreaterThan(m.operations, PlexampLimits.operations)
            m.beginFrame(); m.runMain()
            XCTAssertLessThan(m.operations, PlexampLimits.operations / 50, "from then on it can't hold every frame up")
            XCTAssertEqual(m["frames"], .float(2))
        }
    }

    func testDeepAndLongExpressionsAreRefused() throws {
        try onSkinThread {
            let n = 60_000
            for source in [String(repeating: "(", count: n) + "1" + String(repeating: ")", count: n), "1" + String(repeating: "+1", count: n),
                           String(repeating: "-", count: n) + "1", "1" + String(repeating: ".x", count: n), String(repeating: "1?1:", count: n) + "1"] {
                XCTAssertThrowsError(try PlexampParser.expression(source), String(source.prefix(8)))
            }
            XCTAssertThrowsError(try PlexampParser.program("void main() " + String(repeating: "{", count: n)))
            XCTAssertNoThrow(try PlexampParser.expression("1" + String(repeating: "+1", count: 200)))
        }
    }

    func testASwizzlePastFourIsNothing() throws {
        let m = try machine("out float a; void main() { float3 v = float3(1.0, 2.0, 3.0); a = v.xyxyx + 5.0; v.xyxyx = float4(9.0); a += v.x; }")
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["a"], .float(6))
    }

    func testAStyleOrPartNamingItselfIsRefused() throws {
        try onSkinThread {
            let doubling = Dictionary(uniqueKeysWithValues: (0..<32).map { ("s\($0)", ["style": ["s\($0 + 1)", "s\($0 + 1)"]]) })
            let words = Dictionary(uniqueKeysWithValues: (0..<15).map { i -> (String, Any) in
                ("p\(i)", ["type": "box", "children": [["use": "p\(i + 1)", "with": ["x": "$x$x$x$x"]]]])
            } + [("p15", ["type": "text", "text": "$x"])])
            for json: [String: Any] in [["styles": ["a": ["style": "a"]], "root": ["type": "box", "style": "a"]],
                                        ["styles": doubling, "root": ["type": "box", "style": "s0"]],
                                        ["parts": ["a": ["use": "a"]], "root": ["use": "a"]],
                                        ["parts": words, "root": ["use": "p0", "with": ["x": "words"]]]] {
                XCTAssertThrowsError(try self.skin(json)) { XCTAssertEqual(($0 as? PlexampSkinLoadError)?.code, "PLX0003") }
            }
        }
    }

    func testAShadersArraySizeIsHeld() {
        for size in ["1e30", "0", "5000"] {
            XCTAssertThrowsError(try PlexampShaderTranslator.translate("uniform float a[\(size)]; half4 main(float2 p) { return half4(a[0]); }", library: nil))
        }
    }

    /// A bundle leaves no folder behind, and its files are read by their paths in any case.
    func testABundleIsReadWhole() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let made = dir.appendingPathComponent("Made/pictures"), bundle = dir.appendingPathComponent("made.plexampskin")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(#"{"format":0,"name":"Made","root":{"type":"box"}}"#.utf8).write(to: dir.appendingPathComponent("Made/skin.json"))
        try Data("key".utf8).write(to: made.appendingPathComponent("Key.png"))
        try FileManager.default.zipItem(at: dir.appendingPathComponent("Made"), to: bundle)
        func unpacked() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path).filter { $0.hasPrefix("PlexampSkin-") })
        }
        let before = try unpacked()
        let package = try PlexampSkinLoader.load(bundle)
        XCTAssertEqual(try unpacked().subtracting(before), [])
        XCTAssertEqual(try package.file("pictures/key.png", limit: 10), Data("key".utf8))
        XCTAssertNil(try package.file("pictures/none.png", limit: 10))
        XCTAssertThrowsError(try package.file("pictures/key.png", limit: 2))
        XCTAssertThrowsError(try package.file("../skin.json", limit: 10))
    }

    /// No corpus program comes near the operations a frame may take.
    func testCorpusProgramsKeepWithinTheirOperations() throws {
        var most: [(String, Int)] = []
        for url in try PlexampCorpus.skinURLs() {
            let skin = try PlexampSkin(url: url), stage = PlexampSkinStage(skin: skin, shaders: nil)
            PlexampFixture.apply(to: stage)
            for _ in 0..<3 { skin.machine.beginFrame(); skin.machine.runMain() }
            most.append((skin.name, skin.machine.mostOperations))
        }
        most.sort { $0.1 > $1.1 }
        print("PLEXAMP_OPERATIONS", most.prefix(6))
        XCTAssertLessThan(most.first?.1 ?? 0, PlexampLimits.operations / 4)
    }
}
