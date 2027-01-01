import XCTest
@testable import NullPlayer

/// The skin language's semantics (`plexamp-skin-guide/reference/format.md`, the spec's `language.md`).
final class PlexampSkinLanguageTests: XCTestCase {
    private func machine(_ program: String, settings: [PlexampSkinSetting] = []) throws -> PlexampMachine {
        try PlexampSkinProgram.makeMachine(program: program, library: nil, settings: settings, published: [])
    }

    private func eval(_ expression: String, _ m: PlexampMachine? = nil) throws -> PlexampValue {
        let machine = try m ?? self.machine("")
        return try PlexampSkinProgram.compileExpression(expression, machine: machine)(machine)
    }

    func testNumbersFollowSkSL() throws {
        XCTAssertEqual(try eval("7 / 2"), .int(3))
        XCTAssertEqual(try eval("-7 / 2"), .int(-3))
        XCTAssertEqual(try eval("7.0 / 2"), .float(3.5))
        XCTAssertEqual(try eval("1.0 / 0.0"), .float(0), "division by zero is zero")
        XCTAssertEqual(try eval("sqrt(-4.0)"), .float(0))
        XCTAssertEqual(try eval("mod(-1.0, 3.0)"), .float(2))
        XCTAssertEqual(try eval("max(1.0, 5.0, 3.0)"), .float(5))
        XCTAssertEqual(try eval("float(true) + float(2 > 1)"), .float(2))
        XCTAssertEqual(try eval("queueAt == below"), .bool(true))
    }

    /// A dot that starts a statement after a condition's `)` or an `else` is a fraction, not member access.
    func testADotAfterAConditionStartsAFraction() throws {
        XCTAssertNoThrow(try machine("float x; void main() { if (true) .5, x = 1.0; }"))
        XCTAssertNoThrow(try machine("float x; void main() { if (true) x = 1.0; else .5, x = 2.0; }"))
    }

    /// No number a skin works out can take the app down: past `Int`'s range it is held to it, not finite it is 0.
    func testHugeNumbersAreHeldInRange() throws {
        let m = try machine("""
        state float trail[4];
        void main() { trail[pow(10.0, 30.0)] = 7.0; trail[-pow(10.0, 30.0)] = 5.0; }
        """)
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["trail"], .array([5, 0, 0, 7]))
        XCTAssertEqual(try eval("trail[pow(10.0, 30.0)]", m), .float(7))
        XCTAssertEqual(PlexampValue.float(.nan).whole, 0)
        XCTAssertEqual(PlexampValue.float(-.infinity).whole, 0)
        // Each only has to come back.
        for e in ["~pow(10.0, 30.0)", "pow(10.0, 30.0) & 255", "pow(10.0, 30.0) << 62", "pow(10.0, 30.0) >> -pow(10.0, 30.0)",
                  "99999999999999999999 + 1", "(1 << 62) * 2 / -1", "(1 << 62) * 2 % -1", "-((1 << 62) * 2)",
                  "abs((1 << 62) * 2)", "max((1 << 62) * 2 - 1, 1)", "color(pow(10.0, 30.0))", "track.title.code(pow(10.0, 30.0))"] {
            _ = try eval(e, m)
        }
        for format in ["time", "percent", "0", "0.0"] {
            for v in [1e30, -1e30, .nan, .infinity] { _ = PlexampTemplate.format(.float(v), format) }
        }
    }

    /// An array's element is of its declared type: Hard Bop keeps its inks in a `color` array, and read back as numbers
    /// they all drew white (#1388).
    func testAnArraysElementKeepsItsType() throws {
        let m = try machine("""
        state color inks[3];
        state int counts[2];
        state bool flags[2];
        state float3 v;
        out color ink, mixed;
        out int half;
        void main() {
            color local[2];
            inks[1] = #e4571b; inks[2] = float4(0.0, 1.0, 0.0, 1.0); counts[0] = 7; counts[1] = 2000000001; flags[1] = true; v[1] = 0.5;
            local[0] = inks[1];
            ink = local[0]; mixed = skin.mixc(inks[1], #e4571b, 0.5); half = counts[0] / 2;
        }
        """)
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["ink"], .color(0xFFE4_571B))
        XCTAssertEqual(m["mixed"], .color(0xFFE4_571B))
        XCTAssertEqual(try eval("inks[2]", m), .color(0xFF00_FF00), "a float4 packs itself")
        XCTAssertEqual(m["half"], .int(3), "an int divides as one")
        XCTAssertEqual(try eval("counts[1]", m), .int(2_000_000_001), "kept whole")
        XCTAssertEqual(try eval("flags[1] == true", m), .bool(true))
        XCTAssertEqual(try eval("v[1]", m), .float(0.5))
    }

    /// The same for a node's numbers: a repeat's `count` and `from`, particles, a size.
    func testHugeNodeNumbersDraw() throws {
        let huge = "=pow(10.0, 30.0)"
        let row: [String: Any] = ["type": "box", "fill": "#ff0000", "style": ["height": 40]]
        let json: [String: Any] = ["format": 0, "name": "Huge", "root": ["type": "box", "children": [
            ["type": "repeat", "count": huge, "item": row], ["type": "repeat", "from": huge, "item": row],
            ["type": "particles", "count": huge, "particle": "void item(int i, int n, out Particle p) { p.x = 1.0; }", "style": ["width": 40, "height": 40]],
            ["type": "feedback", "iterations": huge, "style": ["width": 1e30, "height": 1e30]],
            ["type": "spectrum", "bars": huge, "gap": "=-pow(10.0, 30.0)", "style": ["width": 40, "height": 40]],
            ["type": "spectrum", "bars": "=-pow(10.0, 30.0)", "style": ["width": 40, "height": 40]],
            ["type": "text", "text": "x", "lines": huge]] as [[String: Any]]] as [String: Any]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/huge.json"), name: "Huge", json: json, root: nil))
        let stage = PlexampSkinStage(skin: skin)
        PlexampFixture.apply(to: stage)
        XCTAssertNotNil(stage.frame(window: CGSize(width: 300, height: 300), pixelRatio: 1))
    }

    /// A node's expressions compile once: a repeat's `from` that eases keeps its state from frame to frame, and one that
    /// doesn't compile isn't tried again.
    func testNodeExpressionsCompileOnce() throws {
        let row: [String: Any] = ["type": "box", "style": ["height": 40]]
        let json: [String: Any] = ["format": 0, "name": "Once", "root": ["type": "box", "children": [
            ["type": "repeat", "from": "=skin.ease(0.0, 4.0)", "item": row], ["type": "box", "opacity": "=skin.ease(nothing, 1.0)"]] as [[String: Any]]] as [String: Any]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/once.json"), name: "Once", json: json, root: nil))
        let stage = PlexampSkinStage(skin: skin)
        PlexampFixture.apply(to: stage)
        let sites = (0..<3).map { _ -> Int in
            _ = stage.frame(window: CGSize(width: 300, height: 300), pixelRatio: 1)
            return skin.machine.sites.count
        }
        XCTAssertEqual(sites[0], sites[2])
    }

    func testVectorsAndSwizzles() throws {
        XCTAssertEqual(try eval("float3(float2(1.0, 2.0), 3.0).zyx"), .vector(SIMD4(3, 2, 1, 0), 3))
        XCTAssertEqual(try eval("(float2(1.0, 2.0) * 2.0).y"), .float(4))
        XCTAssertEqual(try eval("length(float2(3.0, 4.0))"), .float(5))
        XCTAssertEqual(try eval("float4(#ff0000).r"), .float(1))
    }

    func testColours() throws {
        XCTAssertEqual(try eval("#abc"), .color(0xFFAA_BBCC))
        XCTAssertEqual(try eval("skin.alpha(#ffffff, 0.0)"), .color(0x00FF_FFFF))
        XCTAssertEqual(try eval("skin.hsv(0.0, 1.0, 1.0)"), .color(0xFFFF_0000))
        XCTAssertEqual(try eval("skin.mixc(#000000, #ffffff, 0.5)"), .color(0xFF80_8080))
        XCTAssertEqual(try eval("skin.hue(#00ff00)").number, 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(try eval("true ? #eeeeef : #78818b"), .color(0xFFEE_EEEF))
    }

    /// An `out` value stays until the program sets it again: language.md's example works `oneAlbum` out only on the
    /// frames `queueVersion` changes, and reads it on every one.
    func testStateAndOutKeepTheirValues() throws {
        let m = try machine("""
        state float count;
        state float checked;
        out bool fresh;
        out color ink = #ff0000;
        void main() {
            count += 1.0;
            if (float(queueVersion) != checked) { checked = float(queueVersion); fresh = true; ink = #00ff00; }
        }
        """)
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["ink"], .color(0xFFFF_0000), "its first value until it is set")
        m.inputs["queueVersion"] = .int(1)
        for _ in 0..<2 {
            m.beginFrame(); m.runMain()
            XCTAssertEqual(m["fresh"], .bool(true))
            XCTAssertEqual(m["ink"], .color(0xFF00_FF00))
        }
        XCTAssertEqual(m["count"], .float(3))
    }

    /// A function may call one defined after it (Lucid's `hueish`); the Related tab's lists are inputs, empty here.
    func testAFunctionCallsOneDefinedAfterItAndTheRecommendationsAreEmpty() throws {
        let m = try machine("""
        out float y;
        float twice(float x) { return half(x) * 4.0; }
        float half(float x) { return x * 0.5; }
        void main() { y = twice(3.0); }
        """)
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["y"].number, 6)
        XCTAssertEqual(try eval("relatedTracks.length + similarTracks.length + discoverTracks.length", m).number, 0)
    }

    func testFunctionsLoopsAndArrays() throws {
        let m = try machine("""
        const int kN = 4;
        state float trail[8];
        out float total;
        float sq(float x) { return x * x; }
        void fill(out float a, float b) { a = b * 2.0; }
        void main() {
            for (int i = 0; i < kN; i++) { if (i == 3) break; trail[i] = sq(float(i)); }
            trail[99] = 7.0;
            float t = 0.0;
            for (int i = 0; i < 8; i++) { t += trail[i]; }
            fill(total, t);
        }
        """)
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["trail"], .array([0, 1, 4, 0, 0, 0, 0, 7]), "an index past the end is clamped to it")
        XCTAssertEqual(m["total"], .float(24))
    }

    func testSettingsAndHandlers() throws {
        let m = try machine("""
        state float mode;
        void onTap(Tap t) { mode = mode >= 2.0 ? 0.0 : mode + 1.0; skin.haptic("select"); skin.next(); }
        """, settings: PlexampSkinSetting.parse([["key": "finish", "default": 3]]))
        XCTAssertEqual(try eval("finish == 3", m), .bool(true))
        XCTAssertTrue(m.runHandler("onTap", [.record([:])]))
        XCTAssertEqual(m["mode"], .float(1))
        XCTAssertEqual(m.takeActions(), [.haptic("select"), .next])
    }

    func testStatefulFunctionsKeepOnePerSite() throws {
        let m = try machine("""
        out float a, b;
        out bool flipped;
        state float target;
        void main() { a = skin.ease(target, 10.0); b = skin.ease(1.0 - target, 10.0); flipped = skin.changed(target); }
        """)
        m.inputs["realDt"] = .float(0.05)
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["a"], .float(0), "an ease starts at its target")
        XCTAssertEqual(m["b"], .float(1))
        XCTAssertEqual(m["flipped"], .bool(false))
        m["target"] = .float(1)
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["a"].number, 0.5, accuracy: 1e-9)
        XCTAssertEqual(m["b"].number, 0.5, accuracy: 1e-9)
        XCTAssertEqual(m["flipped"], .bool(true))
        for _ in 0..<40 { m.beginFrame(); m.runMain() }
        XCTAssertEqual(m["a"], .float(1), "an ease comes to rest exactly")
    }

    func testStrings() throws {
        let m = try machine("out bool live; out int n; void main() { live = track.album.lower().contains(\"live\"); n = \"Björk\".length; }")
        m.inputs["track"] = .record(["album": .string("Alive In Paris")])
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["live"], .bool(true))
        XCTAssertEqual(m["n"], .int(5))
    }

    func testQueueAndNodesReadFromTheCaller() throws {
        let m = try machine("out float w; void main() { w = nodes.jacket.w + queue[2].rating; }")
        m.externals["nodes"] = .record(["jacket": .record(["w": .float(100)])])
        m.queueEntry = { .record(["rating": .float(Double($0))]) }
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["w"], .float(102))
    }

    func testAGlobalNamedLikeAnEngineNameIsTheSkinsOwn() throws {
        let m = try machine("state float2 lists = float2(7.0, 8.0); state float2 queue = float2(5.0, 6.0); out float a; out float b; void main() { a = lists.xy[0]; b = queue[1]; }")
        m.beginFrame(); m.runMain()
        XCTAssertEqual(m["a"], .float(7))
        XCTAssertEqual(m["b"], .float(6))
    }

    func testUndeclaredNameIsAnErrorWithItsPlace() {
        XCTAssertThrowsError(try machine("void main() {\n  glowz = 1.0;\n}")) { error in
            XCTAssertEqual((error as? PlexampSyntaxError)?.position, PlexampSourcePosition(line: 2, column: 3))
        }
    }

    /// Every corpus skin's library and program compile (`PlexampCorpusParseTests` reads the corpus).
    func testEveryCorpusProgramCompiles() throws {
        var failures: [String] = []
        let skins = try PlexampCorpus.skinJSONs()
        for (name, json) in skins {
            var published: [String] = []
            PlexampCorpus.walk(json) { key, value in if key == "as", let s = value as? String, !s.hasPrefix("$") { published.append(s) } }
            do {
                _ = try PlexampSkinProgram.makeMachine(program: json["program"] as? String, library: json["library"] as? String,
                                                       settings: PlexampSkinSetting.parse(json["settings"]),
                                                       published: published)
            } catch {
                failures.append("\(name): \(error)")
            }
        }
        print("PLEXAMP_COMPILE skins=\(skins.count) failures=\(failures.count)")
        XCTAssert(failures.isEmpty, failures.joined(separator: "\n"))
    }
}
