import AppKit
import CoreGraphics

/// Keeps the player's embedded library and playlist inside the frame the skin draws round them (#1260).
extension WasabiSceneRenderer {
    /// Where a holder's component goes: its declared box, and for the library and playlist in the
    /// player's own window, no nearer the edge of the `<grid>` behind it than that grid's border.
    ///
    /// ClassicPro's engine puts them 2 px and 1 px inside its panes whatever the skin's art, and
    /// CPro_Plasticine's border is 3 px wide, so they covered its dark inner line.
    func componentFrame(of node: WasabiSceneNode, kind: WinampModernComponentKind) -> CGRect {
        insetFrame(of: node, kind: kind) ?? node.frame
    }

    /// The box `componentFrame` cuts the holder back to, or nil when no frame grid applies and the
    /// holder keeps its declared box.
    func insetFrame(of node: WasabiSceneNode, kind: WinampModernComponentKind) -> CGRect? {
        guard kind == .library || kind == .playlist,
              container.xmlID?.caseInsensitiveCompare("main") == .orderedSame else { return nil }
        // The nearest grid that is a frame: drawn before the holder and all the way round it.
        var pane: WasabiSceneNode?
        for candidate in currentScene() {
            if candidate.object === node.object { break }
            if candidate.object.tag.is(.grid), isVisible(candidate.object),
               candidate.object.attributes["middle"] != nil, candidate.frame.contains(node.frame) {
                pane = candidate
            }
        }
        guard let pane else { return nil }
        let border = gridBorder(of: pane.object)
        // A frame with no border has nothing to keep clear of, so the holder bleeds as it always did.
        guard border.left + border.right + border.top + border.bottom > 0 else { return nil }
        let inside = CGRect(x: pane.frame.minX + border.left, y: pane.frame.minY + border.top,
                            width: pane.frame.width - border.left - border.right,
                            height: pane.frame.height - border.top - border.bottom)
        let kept = node.frame.intersection(inside)
        return kept.width > 1 && kept.height > 1 ? kept : nil
    }

    /// A filled `<rect>`'s box, kept inside the border like the library or playlist it is the backing of:
    /// the engine's playlist widget paints one over its whole box, search bar included.
    func plateFrame(of node: WasabiSceneNode) -> CGRect {
        guard Self.isFilledRect(node.object),
              let holder = node.object.parent?.children.first(where: {
                  guard WinampModernComponentRegistry.isHolderElement($0.tag) else { return false }
                  let kind = Self.componentKind(of: $0)
                  return kind == .library || kind == .playlist
              }),
              // Only a rect behind the whole holder is its backing; a header beside it is not.
              let held = currentScene().first(where: { $0.object === holder }), node.frame.contains(held.frame)
        else { return node.frame }
        return componentFrame(of: node, kind: Self.componentKind(of: holder) ?? .other)
    }

    /// How many pixels of each side of a `<grid>`'s art come before its fill, the colour in the centre
    /// of `middle`. 0 for a side whose art never reaches the fill: it does not say where its border ends.
    private func gridBorder(of grid: WasabiObject) -> NSEdgeInsets {
        let ids = ["middle", "left", "right", "top", "bottom"].map { grid.attributes[$0] ?? "" }
        let key = ids.joined(separator: "\n")
        if let known = gridBorders[key] { return known }
        let art = ids.map { $0.isEmpty ? nil : resources.bitmap(identifier: $0) }
        var border = NSEdgeInsets()
        if let middle = art[0],
           let fill = middle.pixel(at: CGPoint(x: middle.width / 2, y: middle.height / 2)), fill.alpha >= 240 {
            func depth(_ piece: WasabiBitmap?, _ length: (WasabiBitmap) -> Int,
                       _ point: (WasabiBitmap, Int) -> CGPoint) -> CGFloat {
                guard let piece else { return 0 }
                let first = (0..<length(piece)).first { step in
                    guard let pixel = piece.pixel(at: point(piece, step)), pixel.alpha >= 240 else { return false }
                    return abs(Int(pixel.red) - Int(fill.red)) <= 16 && abs(Int(pixel.green) - Int(fill.green)) <= 16
                        && abs(Int(pixel.blue) - Int(fill.blue)) <= 16
                }
                return CGFloat(first ?? 0)
            }
            border.left = depth(art[1], \.width) { CGPoint(x: $1, y: $0.height / 2) }
            border.right = depth(art[2], \.width) { CGPoint(x: $0.width - 1 - $1, y: $0.height / 2) }
            border.top = depth(art[3], \.height) { CGPoint(x: $0.width / 2, y: $1) }
            border.bottom = depth(art[4], \.height) { CGPoint(x: $0.width / 2, y: $0.height - 1 - $1) }
        }
        gridBorders[key] = border
        return border
    }
}
