import CoreGraphics
import Foundation
import simd

/// The Membrane shape: the player on a soft sheet of springs that swells with the bass, sways while music plays, and
/// stretches where it is pulled.
final class PlexampMembrane: PlexampShapeMotion {
    static let room: CGFloat = 80
    /// How far a press pulls the sheet before the window comes along.
    static let reach: CGFloat = 48
    /// Corners across and down.
    private static let side = 32
    /// The springs' steps a second. Their stiffness and damping below are a step's.
    private static let rate = 240.0

    /// How far each corner is from where it rests, row by row, and how fast it goes.
    private var offsets = [SIMD2<Float>](repeating: .zero, count: side * side)
    private var speeds = [SIMD2<Float>](repeating: .zero, count: side * side)
    /// The point of the flat player that is held and how far it is pulled.
    private var held: (flat: CGPoint, pull: CGVector)?
    /// The sway's clock, and how much of it there is: it comes and goes with the music.
    private var time = 0.0, sway = 0.0
    private var owed = 0.0

    func grab(_ flat: CGPoint) { held = (flat, .zero) }
    func pull(_ by: CGVector) { held?.pull = by }
    func letGo() { held = nil }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        if moment.isStill {
            offsets = offsets.map { _ in .zero }
            speeds = offsets
        } else {
            // After a stall, a quarter of a second at most is caught up.
            owed += min(0.25, max(0, moment.elapsed)) * Self.rate
            while owed >= 1 {
                owed -= 1
                step(size, moment)
            }
            settle()
        }
        let side = Self.side, room = Float(Self.room), width = Float(size.width), height = Float(size.height)
        let cell = width / Float(side - 1)
        let vertices = offsets.indices.map { k -> PlexampShapeMesh.Vertex in
            let row = k / side, column = k % side, first = row * side
            let flat = SIMD2(Float(column) / Float(side - 1) * width, Float(row) / Float(side - 1) * height)
            let a = max(0, column - 1), b = min(side - 1, column + 1)
            // Pulled tight it is lighter, bunched up darker, and lighter low down where it hangs.
            let stretch = (offsets[first + b].x - offsets[first + a].x) / (Float(b - a) * cell)
            let light = max(-0.12, min(0.2, stretch * 0.35)) + offsets[k].y * 0.0004
            let most = SIMD2(width, height) + 2 * room - 1
            let place = simd_clamp(flat + offsets[k] + room, SIMD2(1, 1), most)
            return PlexampShapeMesh.Vertex(place: SIMD4(place.x, place.y, 0, 1), flat: flat, light: light)
        }
        let radius = min(70, min(width, height) * 0.13)
        return [PlexampShapeMesh(.whole, .sheet(radius: radius), vertices, PlexampShapeMesh.grid(columns: side - 1, rows: side - 1))]
    }

    /// One step of the springs: each corner goes towards its neighbours' mean, and a little towards its own place.
    private func step(_ size: CGSize, _ moment: PlexampShapeMoment) {
        let dt = 1 / Self.rate, side = Self.side
        sway += ((moment.isPlaying ? 1 : 0) - sway) * min(1, dt * 3)
        if sway < 0.002, !moment.isPlaying { sway = 0 }
        time += dt
        let beat = Float(moment.beat), sway = Float(sway), t = Float(time.truncatingRemainder(dividingBy: 20 * .pi))
        let w = Float(size.width), h = Float(size.height)
        // The waves' whole tenths keep the clock's wrap unseen.
        let lean = (0..<side).map { sin(t * 1.7 + (Float($0) / Float(side - 1) - 0.5) * 7) * 7 * sway }
        let lift = (0..<side).map { sin(t * 1.3 + (Float($0) / Float(side - 1) - 0.5) * 6) * 6 * sway }
        offsets.withUnsafeMutableBufferPointer { offsets in speeds.withUnsafeMutableBufferPointer { speeds in
            for row in 0..<side {
                for column in 0..<side {
                    let k = row * side + column
                    var sum = SIMD2<Float>.zero, count: Float = 0
                    if column > 0 { sum += offsets[k - 1]; count += 1 }
                    if column < side - 1 { sum += offsets[k + 1]; count += 1 }
                    if row > 0 { sum += offsets[k - side]; count += 1 }
                    if row < side - 1 { sum += offsets[k + side]; count += 1 }
                    let from = SIMD2(Float(column) / Float(side - 1) - 0.5, Float(row) / Float(side - 1) - 0.5)
                    let swell = from * SIMD2(w, h) * 0.05 * beat * (1 - 0.3 * simd_length(from))
                    let goal = swell + SIMD2(lean[row], lift[column])
                    speeds[k] += (sum / count - offsets[k]) * 0.24 + (goal - offsets[k]) * 0.006
                }
            }
            if let held {
                let flat = SIMD2(Float(held.flat.x), Float(held.flat.y))
                let column = Int((flat.x / w * Float(side - 1)).rounded()), row = Int((flat.y / h * Float(side - 1)).rounded())
                let at = max(0, min(side - 1, row)) * side + max(0, min(side - 1, column))
                let pull = SIMD2(Float(held.pull.dx), Float(held.pull.dy)) - offsets[at]
                let spread = 9000 * pow(min(w, h) / 440, 2)
                for k in offsets.indices {
                    let place = SIMD2(Float(k % side) / Float(side - 1) * w, Float(k / side) / Float(side - 1) * h)
                    speeds[k] += pull * exp(-simd_length_squared(place - flat) / spread) * 0.05
                }
            }
            for k in offsets.indices {
                speeds[k] *= 0.972
                offsets[k] += speeds[k] * 0.5
            }
        } }
    }

    /// Springs never quite stop: under a tenth of a pixel they do, and the skin can rest.
    private func settle() {
        guard held == nil, sway == 0, zip(offsets, speeds).allSatisfy({ simd_length_squared($0) < 0.0025 && simd_length_squared($1) < 0.0001 }) else { return }
        offsets = offsets.map { _ in .zero }
        speeds = offsets
    }
}
