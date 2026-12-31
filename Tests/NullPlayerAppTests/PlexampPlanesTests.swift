import CoreGraphics
import XCTest
@testable import NullPlayer

/// The player drawn in planes for a shape (`PlexampSkinStage.planes`), over the corpus: put back together they are the
/// frame Boxed shows, but for what reads or covers the layers under it. Prints `PLEXAMP_PLANES <skin> …` a skin.
@MainActor
final class PlexampPlanesTests: XCTestCase {
    private static let size = CGSize(width: 960, height: 640)

    func testThePlanesPutTogetherAreTheFrame() throws {
        // `PLEXAMP_RENDER_SKINS` limits it, as the sweep; `PLEXAMP_RENDER_OUT` gets the planes as pictures.
        let env = ProcessInfo.processInfo.environment
        let only = env["PLEXAMP_RENDER_SKINS"].map { Set($0.split(separator: ",").map(String.init)) }
        let out = env["PLEXAMP_RENDER_OUT"].map { URL(fileURLWithPath: $0) }
        let urls = try PlexampCorpus.skinURLs().filter { only?.contains($0.deletingPathExtension().lastPathComponent) ?? true }
        try PlexampFixture.ensureIcons()
        let shaders = PlexampShaderRuntime(), state = PlexampFrameState()
        var split = 0
        for url in urls {
            let name = url.deletingPathExtension().lastPathComponent
            // A stage each, as a frame moves what the next one draws.
            func stage() throws -> PlexampSkinStage {
                let stage = PlexampSkinStage(skin: try PlexampSkin(url: url), shaders: shaders)
                PlexampFixture.apply(to: stage)
                stage.machine.inputs["beside"] = .bool(true)
                return stage
            }
            let boxed = try stage(), shaped = try stage()
            PlexampFixture.advance(boxed, frame: 0); PlexampFixture.advance(shaped, frame: 0)
            _ = boxed.frame(window: Self.size, pixelRatio: 1); _ = shaped.planes(window: Self.size, pixelRatio: 1)
            PlexampFixture.advance(boxed, frame: 1); PlexampFixture.advance(shaped, frame: 1)
            let frame = try XCTUnwrap(boxed.frame(window: Self.size, pixelRatio: 1), name)
            let planes = try XCTUnwrap(shaped.planes(window: Self.size, pixelRatio: 1), name)
            let parts: [PlexampPlane.Kind] = [.backdrop, .player, .queue], pictures = parts.map { planes[$0]?.context.picture() }
            let whole = try XCTUnwrap(CGContext.premultipliedSRGB(width: frame.width, height: frame.height))
            let rect = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
            for case let picture? in pictures { whole.draw(picture, in: rect) }
            let off = Self.difference(try XCTUnwrap(whole.picture()), frame)
            let clear = pictures.map { $0.map(Self.clearShare) ?? 1 }
            // Where a skin paints nothing (Glass's queue column) the backdrop is Boxed's black, or the desktop shows through.
            XCTAssertEqual(clear[0], 0, "\(name)'s backdrop has holes")
            // Split in two: a player with room round its objects. The shapes that need one are greyed out for the others.
            if clear[1] > 0.05 { split += 1 }
            XCTAssertEqual(PlexampSkinShape.unboxed.suits(shaped.skin.name), clear[1] > 0.05, name)
            print("PLEXAMP_PLANES \(name) off=\(String(format: "%.2f", off)) clear=" + clear.map { String(format: "%.2f", $0) }.joined(separator: "/"))
            // Each piece of the Scatter, and every control on one.
            let snapshot = try XCTUnwrap(PlexampFrameSnapshot(shaped)), areas = PlexampScatter.areas(of: snapshot), at = snapshot.layout.player.origin
            var lost: [String] = []
            snapshot.scene.visit { n in
                let middle = CGPoint(x: at.x + n.frame.midX * snapshot.layout.scale, y: at.y + n.frame.midY * snapshot.layout.scale)
                guard n.isControl, n.frame.width > 2, n.frame.height > 2, n.frame.width * n.frame.height < snapshot.scene.size.width * snapshot.scene.size.height * 0.6, snapshot.layout.player.contains(middle), !areas.contains(where: { $0.contains(middle) }) else { return }
                lost.append("\(n.type) \(n.node.properties["action"] ?? "")")
            }
            XCTAssertEqual(lost, [], "\(name): controls on no piece")
            print("PLEXAMP_SCATTER \(name) pieces=\(areas.count)")
            if let out {
                try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                for (kind, picture) in zip(parts, pictures) {
                    if let picture { try PlexampFixture.writePNG(picture, to: out.appendingPathComponent("\(name)-\(kind).png")) }
                }
                // Each shape a second into its motion, a third of the way through a track that swells three times.
                let wave = (0..<PlexampSongRing.count).map { 0.5 + 0.3 * sin(Double($0) / 21) + 0.2 * sin(Double($0 * $0)) }
                let moment = PlexampShapeMoment(elapsed: 1, aspect: shaped.skin.faceAspect, column: shaped.layout?.column, progress: 0.33, loudness: wave, accent: SIMD3(1, 0.2, 0.33))
                let shapes = env["PLEXAMP_RENDER_SHAPES"].map { Set($0.split(separator: ",").map(String.init)) }
                for (shape, pose) in [(PlexampSkinShape.unboxed, ""), (.songShaped, ""), (.membrane, ""), (.solid, ""), (.solid, "Back"), (.gatefold, ""), (.gatefold, "Shut"), (.gatefold, "Behind"), (.gatefold, "Round"), (.diorama, ""), (.diorama, "Left"), (.diorama, "Right"), (.spill, ""), (.scatter, "")]
                    where shapes?.contains(shape.rawValue) ?? true {
                    let motion = shape.motion()
                    if let sheet = motion as? PlexampMembrane {
                        sheet.grab(CGPoint(x: Self.size.width, y: Self.size.height / 2))
                        sheet.pull(CGVector(dx: 40, dy: -20))
                    }
                    if pose == "Back" { (motion as? PlexampSolid)?.turnOver() }
                    if pose == "Shut" { (motion as? PlexampGatefold)?.turnOver() }
                    if pose == "Behind" { (motion as? PlexampGatefold)?.bend(from: 130, by: 0, player: Self.size) }
                    if pose == "Round" { (motion as? PlexampGatefold)?.turning.go(toX: 10, y: 205) }
                    let scatter = motion as? PlexampScatter
                    scatter?.cut(areas, skin: name, size: Self.size, left: [])
                    _ = scatter?.makeRoom()
                    if !pose.isEmpty { (motion as? PlexampDiorama)?.look(from: pose == "Left" ? SIMD2(-1, -1) : SIMD2(1, 1)) }
                    for _ in 0..<60 { _ = motion?.meshes(player: Self.size, moment) }
                    let meshes = motion?.meshes(player: Self.size, moment) ?? shape.meshes(player: Self.size)
                    let room = scatter?.margins ?? .init(shape.room)
                    let window = CGSize(width: Self.size.width + room.left + room.right, height: Self.size.height + room.top + room.bottom)
                    let own = try stage(), flat = shape.flat(player: Self.size, aspect: shaped.skin.faceAspect), isSplit = !shape.isHalved && !meshes.contains { $0.plane == .whole && $0.paint.isPlayer }
                    own.isHalved = shape.isHalved
                    own.bleed = shape.bleed
                    if shape == .spill {
                        // The frame before says where the cover is.
                        PlexampFixture.advance(own, frame: 0); _ = own.planes(window: flat, pixelRatio: 1); PlexampFixture.advance(own, frame: 1)
                    }
                    guard let planes = isSplit && shape != .spill ? planes : own.planes(window: flat, pixelRatio: 1, isSplit: isSplit, hasCover: meshes.contains { $0.plane == .cover }),
                          let surface = state.surface(planes, on: meshes, player: flat, window: window, pixelRatio: 1),
                          let picture = PlexampSkinMainView.picture(surface) else { continue }
                    try PlexampFixture.writePNG(picture, to: out.appendingPathComponent("\(name)-\(shape)\(pose).png"))
                }
            }
        }
        print("PLEXAMP_PLANES_TOTAL skins=\(urls.count) split=\(split)")
    }

    /// The mean difference of two pictures' colours, 0 to 255.
    private static func difference(_ a: CGImage, _ b: CGImage) -> Double {
        guard let p = a.dataProvider?.data as Data?, let q = b.dataProvider?.data as Data?, a.bytesPerRow == b.bytesPerRow else { return 255 }
        var sum = 0, count = 0
        p.withUnsafeBytes { p in q.withUnsafeBytes { q in
            for y in 0..<a.height { for x in 0..<a.width { for c in 0..<3 {
                let i = y * a.bytesPerRow + x * 4 + c
                sum += abs(Int(p[i]) - Int(q[i])); count += 1
            } } }
        } }
        return Double(sum) / Double(max(count, 1))
    }

    /// How much of a picture is clear.
    private static func clearShare(_ image: CGImage) -> Double {
        guard let data = image.dataProvider?.data as Data? else { return 1 }
        var clear = 0
        data.withUnsafeBytes { p in
            for y in 0..<image.height { for x in 0..<image.width where p[y * image.bytesPerRow + x * 4 + 3] == 0 { clear += 1 } }
        }
        return Double(clear) / Double(image.width * image.height)
    }
}
