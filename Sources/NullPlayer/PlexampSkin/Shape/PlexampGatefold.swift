import CoreGraphics
import Foundation
import simd

/// The Gatefold shape: a record's sleeve, the player on its left half and the queue on its right one, which folds over to
/// the cover on its other side.
final class PlexampGatefold: PlexampShapeMotion {
    static let room: CGFloat = 56
    /// Seconds to open or close.
    private static let time = 0.9

    private var isOpen = true
    /// 0 shut, 1 open.
    private var share = 1.0

    /// The open sleeve's size for a player of `size`.
    static func body(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: min(size.height, (size.width * 0.56).rounded())) }

    var turnTitle: String? { isOpen ? "Close the Sleeve" : "Open the Sleeve" }
    func turnOver() { isOpen.toggle() }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        let step = moment.isStill ? 1 : min(0.05, max(0, moment.elapsed)) / Self.time
        share = isOpen ? min(1, share + step) : max(0, share - step)
        let open = share * share * (3 - 2 * share)
        func between(_ shut: Double, _ opened: Double) -> Double { shut + (opened - shut) * open }

        let body = Self.body(size), half = Float(body.width / 2), h = Float(body.height), scale = Float(between(0.95, 0.88))
        // Shut, it is half as wide, and comes to the middle.
        let eye = PlexampEye(centre: SIMD2(Float(size.width / 2 + Self.room), Float(size.height / 2 + Self.room)), distance: Float(body.width) * 3)
        let turn = PlexampEye.turn(x: 6, y: between(-16, 12)) * scale, aside = SIMD3(half * Float(between(0.46, 0.02)), 0, 0)
        let hinge = PlexampEye.turn(x: 0, y: between(-179.5, -28))
        /// One side of a half: across its flat picture from `from`, darker by the fold where `shade` says.
        func side(_ plane: PlexampPlane.Kind, _ from: Float, _ width: Float, _ stops: [(at: Float, light: Float)], place: (Float) -> SIMD3<Float>) -> PlexampShapeMesh {
            let vertices = [Float(0), 1].flatMap { v in
                stops.map { stop -> PlexampShapeMesh.Vertex in
                    let p = place(stop.at) + SIMD3(0, (v - 0.5) * h, 0)
                    return .init(place: eye.place(turn * p + aside), flat: SIMD2(from + stop.at * width, v * h), light: stop.light)
                }
            }
            return PlexampShapeMesh(plane, .panel(CGRect(x: CGFloat(from), y: 0, width: CGFloat(width), height: CGFloat(h)), radius: 3), vertices, PlexampShapeMesh.grid(columns: stops.count - 1, rows: 1))
        }
        let left = side(.whole, 0, half, [(0, 0), (0.82, 0), (1, -0.5)]) { SIMD3(($0 - 1) * half, 0, 0) }
        let normal = turn * hinge * SIMD3(0, 0, 1), middle = turn * (hinge * SIMD3(half / 2, 0, 0)) + aside
        let right = eye.sees(middle, facing: normal)
            ? side(.whole, half, half, [(0, -0.55), (0.2, -0.04), (1, 0)]) { hinge * SIMD3($0 * half, 0, 0) }
            : side(.cover, 0, half * 2, [(0, 0.05), (0.4, 0), (1, -0.18)]) { hinge * SIMD3((1 - $0) * half, 0, 0) }
        return [left, right]
    }
}
