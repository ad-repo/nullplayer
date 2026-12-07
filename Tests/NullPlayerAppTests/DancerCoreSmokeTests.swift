import XCTest
import CDancerCore

/// The dancer's C core through its shim (skills/dancer): the bundled character and dance content
/// load, a steady 120 BPM kick is tracked, and the figure moves between beats.
final class DancerCoreSmokeTests: XCTestCase {
    private static let dancer = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/NullPlayer/Resources/Dancer")

    private func loadedCore(_ character: String = "") throws -> OpaquePointer {
        let core = try XCTUnwrap(DancerCore_create())
        var reason = [CChar](repeating: 0, count: 512)
        let ok = DancerCore_load(core, Self.dancer.appendingPathComponent("models").path, character,
                                 Self.dancer.appendingPathComponent("dance").path, &reason, reason.count)
        XCTAssertEqual(ok, 1, "\(character): \(String(cString: reason))")
        return core
    }

    /// Every bundled character loads with a texture; a missing name falls back to SURI's default.
    func testEveryBundledCharacterLoads() throws {
        let folders = try FileManager.default.contentsOfDirectory(
            at: Self.dancer.appendingPathComponent("models"), includingPropertiesForKeys: nil)
            .filter(\.hasDirectoryPath).map(\.lastPathComponent)
        XCTAssertFalse(folders.isEmpty)
        for character in folders + ["no-such-character"] {
            let core = try loadedCore(character)
            defer { DancerCore_destroy(core) }
            XCTAssertGreaterThan(DancerCore_vertexCount(core), 1000, character)
            var size = 0
            XCTAssertNotNil(DancerCore_texture(core, &size), character)
        }
    }

    func testBundledCharacterAndContentLoad() throws {
        let core = try loadedCore()
        defer { DancerCore_destroy(core) }
        XCTAssertGreaterThan(DancerCore_vertexCount(core), 1000)
        XCTAssertEqual(DancerCore_indexCount(core) % 3, 0)
        XCTAssertGreaterThan(DancerCore_styleCount(core), 0)
        var size = 0
        XCTAssertNotNil(DancerCore_texture(core, &size), "the character's base-color texture")
        XCTAssertGreaterThan(size, 0)
    }

    /// The converter's GLB path on a bundled Rocketbox character: copied, a Biped descriptor written,
    /// and the result loads. The FBX path needs a model the repository does not carry: set
    /// NULLPLAYER_DANCER_FBX to a rigged .fbx (a Rocketbox avatar beside its Textures/) to run it too.
    func testConvertsACharacterThatThenLoads() throws {
        var inputs = [Self.dancer.appendingPathComponent("models/rocketbox-male-adult-01/rocketbox-male-adult-01.glb")]
        if let fbx = ProcessInfo.processInfo.environment["NULLPLAYER_DANCER_FBX"] { inputs.append(URL(fileURLWithPath: fbx)) }
        for input in inputs {
            let models = FileManager.default.temporaryDirectory.appendingPathComponent("dancer-test-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: models) }
            var note = [CChar](repeating: 0, count: 512)
            let ok = DancerCore_convert(input.path, models.appendingPathComponent("converted").path, "converted", 512, &note, note.count)
            XCTAssertEqual(ok, 1, String(cString: note))
            XCTAssertEqual(String(cString: note), "", "a Biped rig is recognised")
            let descriptor = try JSONSerialization.jsonObject(
                with: Data(contentsOf: models.appendingPathComponent("converted/converted.dance.json"))) as? [String: Any]
            XCTAssertEqual((descriptor?["joints"] as? [String: Any])?.count, 18, input.lastPathComponent)
            let core = try XCTUnwrap(DancerCore_create())
            defer { DancerCore_destroy(core) }
            var reason = [CChar](repeating: 0, count: 512)
            XCTAssertEqual(DancerCore_load(core, models.path, "converted", Self.dancer.appendingPathComponent("dance").path,
                                           &reason, reason.count), 1, String(cString: reason))
            XCTAssertGreaterThan(DancerCore_vertexCount(core), 1000)
        }
    }

    /// 20 s of a 120 BPM bass pulse at 60 fps: the tracker locks near 120, and the skinned mesh is
    /// finite and differs half a beat apart.
    func testTracksA120BPMPulseAndDances() throws {
        let core = try loadedCore()
        defer { DancerCore_destroy(core) }
        DancerCore_start(core, "", 42, 0.65)
        let dt: Float = 1.0 / 60.0
        let count = Int(DancerCore_vertexCount(core)) * 3
        var snapshots: [[Float]] = []
        for frame in 0..<(60 * 20) {
            let phase = (Float(frame) * dt).truncatingRemainder(dividingBy: 0.5)
            DancerCore_update(core, phase < 0.06 ? 1.0 : 0.1, 0.2, 0.1, dt)
            if frame == 60 * 18 || frame == 60 * 18 + 15 {
                DancerCore_skin(core)
                snapshots.append(Array(UnsafeBufferPointer(start: DancerCore_positions(core), count: count)))
            }
        }
        var clock: Float = 0, tracker: Float = 0, confidence: Float = 0
        DancerCore_tempo(core, &clock, &tracker, &confidence)
        XCTAssertEqual(tracker, 120, accuracy: 2)
        XCTAssertEqual(clock, 120, accuracy: 2)
        XCTAssertGreaterThan(confidence, 0.8)
        XCTAssertTrue(snapshots.joined().allSatisfy(\.isFinite))
        let moved = zip(snapshots[0], snapshots[1]).map { abs($0 - $1) }.max() ?? 0
        XCTAssertGreaterThan(moved, 0.001, "the figure moves between beats")
    }
}
