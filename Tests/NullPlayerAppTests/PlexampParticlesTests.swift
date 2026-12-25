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
