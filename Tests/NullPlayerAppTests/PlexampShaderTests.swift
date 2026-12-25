import CoreGraphics
import XCTest
@testable import NullPlayer

/// P4: every corpus shader translates to Metal and compiles; a translated shader draws what its SkSL says.
final class PlexampShaderTests: XCTestCase {
    func testEveryCorpusShaderCompilesOnMetal() throws {
        guard let runtime = PlexampShaderRuntime() else { throw XCTSkip("no Metal device") }
        var failures: [String] = []
        var count = 0
        for url in try PlexampCorpus.skinURLs() {
            let package = try PlexampSkinLoader.load(url)
            let library = package.json["library"] as? String
            for (name, source) in package.shaders.sorted(by: { $0.key < $1.key }) {
                count += 1
                do {
                    _ = try runtime.compile(url.lastPathComponent + "/" + name, source: source, library: library)
                } catch {
                    failures.append("\(url.lastPathComponent) \(name): " + "\(error)".components(separatedBy: "\n").filter { $0.contains("error:") }.prefix(2).joined(separator: " | "))
                }
            }
        }
        for f in failures { print("PLEXAMP_SHADER_FAIL \(f)") }
        print("PLEXAMP_SHADERS count=\(count) failures=\(failures.count)")
        XCTAssert(failures.isEmpty, "\(failures.count) of \(count) shaders fail")
    }

    func testATranslatedShaderDrawsItsPixels() throws {
        guard let runtime = PlexampShaderRuntime() else { throw XCTSkip("no Metal device") }
        let source = """
        uniform float2 resolution;
        uniform float3 tint;
        half4 main(float2 p) { return p.x < resolution.x * 0.5 ? half4(tint, 1) : half4(0, 0, 1, 1); }
        """
        let c = try runtime.compile("t", source: source, library: nil)
        let image = try XCTUnwrap(runtime.run(c, pixels: CGSize(width: 8, height: 2), scale: 2, value: { u in
            u.name == "resolution" ? .vector(SIMD4(4, 1, 0, 0), 2) : .color(0xFFFF_0000)
        }, inputs: [:]))
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        XCTAssertEqual(Array(data[0..<4]), [255, 0, 0, 255], "left half takes the colour uniform")
        XCTAssertEqual(Array(data[28..<32]), [0, 0, 255, 255], "right half is blue")
    }
}
