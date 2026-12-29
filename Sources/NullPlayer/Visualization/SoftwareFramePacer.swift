import Foundation

/// Keeps a visualization drawn on the CPU (`VisualizationGLView+Software`) from starving audio:
/// standard-definition frames, smaller ones when the machine cannot keep up, and never more than
/// half the render thread's time spent drawing.
struct SoftwareFramePacer {
    /// Frame sizes as pixel counts, best first: 640x360, 480x270, 400x225, 320x180. The last is for
    /// engines that draw with GL: the CPU engines draw at least 400 across (`SoftwareCanvas`), and
    /// shrinking that costs more than it saves.
    static let pixelBudgets = [640 * 360, 480 * 270, 400 * 225, 320 * 180]
    /// Half of a 30 fps frame.
    static let slowFrame = 1.0 / 60
    /// Frames are judged this many at a time, or sooner once they took `judgeAfter` seconds.
    static let window = 30
    static let judgeAfter = 0.5
    static let fewestJudged = 4
    /// Frames after a size change that are not judged: the renderer compiles its shaders again.
    static let settling = 3

    /// The smallest size the pacer steps down to, as an index into `pixelBudgets`.
    static let lowestLevelWithGL = 3  // 320x180
    static let lowestLevelOnCPU = 2   // 400x225

    private let lowestLevel: Int
    private(set) var level = 0
    private var unjudged = 0
    private var frames = 0
    private var slowFrames = 0
    private var drawTime = 0.0
    private var nextDraw = 0.0

    init(drawsWithGL: Bool = true) {
        lowestLevel = drawsWithGL ? Self.lowestLevelWithGL : Self.lowestLevelOnCPU
    }

    func shouldDraw(at now: Double) -> Bool { now >= nextDraw }

    /// Records one drawn frame. Rests as long as it took; steps down a size when most of the
    /// frames judged were slow, so one preset load does not count.
    // ponytail: never steps back up until the engine changes; each size change restarts Goom's scene.
    mutating func drew(from start: Double, to end: Double) {
        nextDraw = end + (end - start)
        guard unjudged == 0 else { unjudged -= 1; return }
        frames += 1
        if end - start > Self.slowFrame { slowFrames += 1 }
        drawTime += end - start
        guard frames == Self.window || (frames >= Self.fewestJudged && drawTime >= Self.judgeAfter) else { return }
        if slowFrames > frames / 2, level < lowestLevel {
            level += 1
            unjudged = Self.settling
        }
        frames = 0
        slowFrames = 0
        drawTime = 0
    }

    /// The size to draw a view of this many pixels at: its own aspect, within the budget.
    func surfaceSize(width: Int, height: Int) -> (width: Int, height: Int) {
        let pixels = width * height
        guard pixels > Self.pixelBudgets[level] else { return (width, height) }
        let scale = (Double(Self.pixelBudgets[level]) / Double(pixels)).squareRoot()
        return (max(1, Int(Double(width) * scale)), max(1, Int(Double(height) * scale)))
    }
}
