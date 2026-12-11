import Foundation
import XCTest
@testable import NullPlayer

/// What a sizing drag's frame costs against the same deck at rest (`AIMP_RESIZE_BENCH=1`; the skin
/// `AIMP_RESIZE_BENCH_SKIN`, A4 Negative by default): the deck drawn at 2× along a drag's sizes, out
/// by 300×200 skin pixels in 30 steps and back, each frame measured as a drag's is (its own drawn
/// bounds), then 30 frames at one size measured the same way (`same-size`): the nearest the bench
/// comes to a frame at rest, which the window draws without measuring at all, and not a settle,
/// whose pointer-revealed draws run only when the layout moved. Prints `RESIZE-COST` lines, median,
/// p90 and max in ms (`aimp-skin-guide/reference/harness.md` § *Resizing*).
final class AIMPSkinResizeCostTests: XCTestCase {
    func testADragsFramesCostWhatFramesAtRestDo() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["AIMP_RESIZE_BENCH"] == "1" else { throw XCTSkip("AIMP_RESIZE_BENCH=1 runs it") }
        let skin = try AIMPCorpusSkin.load(environment["AIMP_RESIZE_BENCH_SKIN"] ?? "A4 Negative.acs4")
        let start = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let host = AIMPSkinHostState(player: .probe)
        func draw(_ size: CGSize, content: Int, revealed: Bool) -> Double {
            let input = AIMPSkinFrameScheduler.RenderInput(skin: skin, size: size, form: nil, host: host, state: AIMPSkinState(),
                                                           interaction: .init(), scale: 2, measures: true, presentation: revealed ? .settle : .dragStep,
                                                           generation: .init(skin: 1, content: content))
            let began = CACurrentMediaTime()
            _ = AIMPSkinFrameScheduler.draw(input)
            return (CACurrentMediaTime() - began) * 1000
        }
        _ = draw(start, content: 0, revealed: true)
        let steps = 30
        let path = (1...steps).map { CGFloat($0) } + (0..<steps).reversed().map { CGFloat($0) }
        let drag = path.enumerated().map { i, step in
            draw(CGSize(width: start.width + (300 * step / CGFloat(steps)).rounded(), height: start.height + (200 * step / CGFloat(steps)).rounded()),
                 content: i + 1, revealed: false)
        }
        // `AIMP_RESIZE_BENCH_LOOPS`: the drag again, for a profiler to sample.
        for _ in 0..<(Int(environment["AIMP_RESIZE_BENCH_LOOPS"] ?? "") ?? 0) {
            for (i, step) in path.enumerated() {
                _ = draw(CGSize(width: start.width + (300 * step / CGFloat(steps)).rounded() + 1, height: start.height + (200 * step / CGFloat(steps)).rounded()),
                         content: i + 1, revealed: false)
            }
        }
        let sameSize = (0..<steps).map { _ in draw(start, content: 0, revealed: false) }
        func line(_ name: String, _ times: [Double]) -> String {
            let sorted = times.sorted()
            return String(format: "RESIZE-COST %@ frames=%d median=%.1fms p90=%.1fms max=%.1fms", name, times.count,
                          sorted[sorted.count / 2], sorted[Int(Double(sorted.count - 1) * 0.9)], sorted.last ?? 0)
        }
        print(line("drag", drag))
        print(line("drag-out", Array(drag.prefix(steps))))
        print(line("drag-back", Array(drag.suffix(steps))))
        print(line("same-size", sameSize))
    }
}
