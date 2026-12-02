import CoreGraphics

/// Delphi's anchors, as AIMP places a control in its parent (`PlaceInfo`): anchored to both sides
/// of an axis, it stretches between the margins; to one, it keeps that margin; to neither, it moves
/// by half the parent's change, keeping its distance from the middle (Elabore's seven transport
/// keys stay a group in the middle of a stretched deck in AIMP 5.40; Mayak-232's reel hubs, with
/// no margins, sit in the middle of their 118-px panels).
enum AIMPPlacement {
    /// `anchors` and `margins` left, top, right, bottom; nil when either is not four numbers.
    static func rect(anchors: [Int], margins: [Int], size: CGSize, in parent: CGRect) -> CGRect? {
        guard anchors.count == 4, margins.count == 4 else { return nil }
        func axis(_ low: Int, _ high: Int, _ mLow: Int, _ mHigh: Int, _ size: CGFloat, _ total: CGFloat) -> (CGFloat, CGFloat) {
            switch (low != 0, high != 0) {
            // Delphi keeps no negative size: margins wider than the parent leave nothing (Bento's
            // track lines, 300 px in and 168 px from the right, on its 346-px basic view).
            case (true, true): return (CGFloat(mLow), max(0, total - (CGFloat(mLow) + CGFloat(mHigh))))
            case (true, false): return (CGFloat(mLow), size)
            case (false, true): return (total - CGFloat(mHigh) - size, size)
            case (false, false):
                return ((CGFloat(mLow) + (total - CGFloat(mLow) - size - CGFloat(mHigh)) / 2).rounded(), size)
            }
        }
        let (x, w) = axis(anchors[0], anchors[2], margins[0], margins[2], size.width, parent.width)
        let (y, h) = axis(anchors[1], anchors[3], margins[1], margins[3], size.height, parent.height)
        return CGRect(x: parent.minX + x, y: parent.minY + y, width: w, height: h)
    }
}
