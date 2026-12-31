import Foundation

/// How the world is seen: flat for the marbles, and with depth for the balloons. In points; depth 0 is the glass, where a point is a
/// point either way, and more is nearer the viewer.
struct MarbleLens {
    let middle: CGPoint
    /// The eye's distance from the glass; infinite is flat.
    let distance: CGFloat

    init(size: CGSize, hasDepth: Bool) {
        middle = CGPoint(x: size.width / 2, y: size.height / 2)
        distance = hasDepth ? size.height * 1.5 : .infinity
    }

    /// How much bigger than on the glass a thing at `depth` looks.
    func scale(at depth: CGFloat) -> CGFloat { 1 / (1 - depth / distance) }

    /// Where on the screen a point of the world at `depth` is seen.
    func seen(_ point: CGPoint, at depth: CGFloat) -> CGPoint { scaled(point, by: scale(at: depth)) }

    /// The point of the world at `depth` that is seen at `point` of the screen.
    func placed(_ point: CGPoint, at depth: CGFloat) -> CGPoint { scaled(point, by: 1 / scale(at: depth)) }

    /// How far in from a screen edge a sphere's seen centre must stay, for a sphere of seen `radius` to clear the wall there. The wall
    /// leans by `atan(halfSpan / distance)` from the glass, so its clearance from the centre is the seen distance times the cosine of that.
    /// The same at every depth, as the walls are placed to project onto the edges.
    func wallInset(of radius: CGFloat, halfSpan: CGFloat) -> CGFloat { radius / cos(atan(halfSpan / distance)) }

    private func scaled(_ point: CGPoint, by scale: CGFloat) -> CGPoint {
        CGPoint(x: middle.x + (point.x - middle.x) * scale, y: middle.y + (point.y - middle.y) * scale)
    }
}
