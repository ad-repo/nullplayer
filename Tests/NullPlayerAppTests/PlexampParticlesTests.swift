import CoreGraphics
import XCTest
@testable import NullPlayer

/// A `particles` node's item program (`language.md` § *Items*): its outputs, a `carry` passed from
/// one particle to the next, `persist` keeping each particle's own, and the program's names read.
final class PlexampParticlesTests: XCTestCase {
    private let source = """
    carry float last;
    void item(int i, int n, out Particle p) {
        p.x = float(i) / float(n);
        p.y = last;
        p.size = base + nw;
        last = last + 1.0;
    }
    """

    func testCarryPassesFromParticleToParticleAndStartsAfreshEachFrame() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: "state float base = 1.0;", library: nil, settings: [], published: [])
        let program = try PlexampItemProgram(source: source, machine: machine)
        for _ in 0..<2 {
            let ps = program.run(count: 3, size: CGSize(width: 10, height: 5), origin: .zero, persist: false, machine: machine)
            XCTAssertEqual(ps.map(\.y), [0, 1, 2], "each frame the carry starts at its declared value")
            XCTAssertEqual(ps.map(\.x), [0, 1.0 / 3, 2.0 / 3])
            XCTAssertEqual(ps.first?.size, 11, "the program's state and the node's size are read")
        }
    }

    func testPersistKeepsEachParticlesOwnCarry() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: "state float base = 1.0;", library: nil, settings: [], published: [])
        let program = try PlexampItemProgram(source: source, machine: machine)
        let first = program.run(count: 3, size: .zero, origin: .zero, persist: true, machine: machine)
        let second = program.run(count: 3, size: .zero, origin: .zero, persist: true, machine: machine)
        XCTAssertEqual(first.map(\.y), [0, 0, 0], "with persist no particle hands its carry to the next")
        XCTAssertEqual(second.map(\.y), [1, 1, 1], "and each keeps its own into the next frame")
    }

    /// `unset` is about a field the program names, as a whole member name: `alphaScale` doesn't name `alpha`.
    func testUnsetReadsWholeMemberNames() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: "", library: nil, settings: [], published: [])
        let program = try PlexampItemProgram(source: "void item(int i, int n, out Glyph p) { p.alphaScale = 2.0; p.dx = 1.0; }", machine: machine)
        XCTAssertEqual(program.unset("alpha", 1), 1, "the program never sets alpha")
        XCTAssertEqual(program.unset("alphaScale", 1), 0)
        XCTAssertEqual(program.unset("dx", 1), 0)
        XCTAssertEqual(program.unset("scale", 1), 1)
    }

    /// A member named in a comment isn't one the program sets; one after a space before its `.` is.
    func testUnsetReadsMembersFromTokensNotText() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: "", library: nil, settings: [], published: [])
        let commented = try PlexampItemProgram(source: "/* p.alpha = 0.5; */ void item(int i, int n, out Glyph p) { p.dx = 1.0; }", machine: machine)
        XCTAssertEqual(commented.unset("alpha", 1), 1)
        let spaced = try PlexampItemProgram(source: "void item(int i, int n, out Glyph p) { p . alpha = 0.5; }", machine: machine)
        XCTAssertEqual(spaced.unset("alpha", 1), 0)
    }

    /// Two nodes' helpers of one name, and the skin's own, each stay their own; one may be defined after its caller.
    func testHelpersDoNotCollide() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: "float k() { return 1.0; } out float y; void main() { y = k(); }",
                                                         library: nil, settings: [], published: [])
        let programs = try [2, 3].map {
            try PlexampItemProgram(source: "void item(int i, int n, out Particle p) { p.x = k(); } float k() { return \($0).0; }", machine: machine)
        }
        XCTAssertEqual(programs.map { $0.run(count: 1, size: .zero, origin: .zero, persist: false, machine: machine).first?.x }, [2, 3])
        machine.beginFrame(); machine.runMain()
        XCTAssertEqual(machine["y"], .float(1))
    }

    /// A warp's program has helpers and carries like any other.
    func testAWarpIsAnItemProgram() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: nil, library: nil, settings: [], published: [])
        let program = try PlexampItemProgram(source: "carry float t; float half1(float v) { return v * 0.5; } void item(out WarpPoint p) { t += 1.0; p.zoom = half1(p.zoom) + t; }",
                                             machine: machine)
        program.begin(machine)
        let points = (0..<2).map { program.item($0, of: 2, record: ["zoom": .float(4), "dx": .float(7)], machine: machine) }
        XCTAssertEqual(points.map { $0["zoom"] }, [.float(3), .float(4)])
        XCTAssertEqual(points[0]["dx"], .float(7), "what it doesn't set keeps its default")
    }

    func testTwoNodesItemsDoNotCollide() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: nil, library: nil, settings: [], published: [])
        let a = try PlexampItemProgram(source: "void item(int i, int n, out Particle p) { p.x = 0.25; }", machine: machine)
        let b = try PlexampItemProgram(source: "void item(int i, int n, out Particle p) { p.x = 0.75; }", machine: machine)
        XCTAssertEqual(a.run(count: 1, size: .zero, origin: .zero, persist: false, machine: machine).first?.x, 0.25)
        XCTAssertEqual(b.run(count: 1, size: .zero, origin: .zero, persist: false, machine: machine).first?.x, 0.75)
        XCTAssertNil(machine.functions["item"], "an item program stays out of the skin's function table")
    }
}

/// A text's `glyphs` program runs per character with its code point (Delay's digit strips).
final class PlexampGlyphProgramTests: XCTestCase {
    func testEachCharacterGetsItsOwnShiftAndReadsItsCodePoint() throws {
        let machine = try PlexampSkinProgram.makeMachine(program: nil, library: nil, settings: [], published: [])
        let program = try PlexampItemProgram(source: "void item(int i, int n, out Glyph p) { p.dx = float(i) * 2.0; p.alpha = float(c == 55); }",
                                             machine: machine)
        let scalars = Array("0789".unicodeScalars)
        let r = program.records(count: 4, size: .zero, origin: .zero, persist: false, machine: machine) { i in
            machine.externals["c"] = .int(Int(scalars[i].value))
        }
        XCTAssertEqual(r.map { $0["dx"]?.number ?? -1 }, [0, 2, 4, 6])
        XCTAssertEqual(r.map { $0["alpha"]?.number ?? -1 }, [0, 1, 0, 0], "only the 7 shows")
    }
}
