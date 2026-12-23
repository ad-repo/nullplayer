import CoreGraphics

/// Delphi's anchors, as AIMP places a control in its parent (`PlaceInfo`): anchored to both sides
/// of an axis, it stretches between the margins; to one, it keeps that margin; to neither, it moves
/// by half the parent's change, keeping its distance from the middle (Elabore's seven transport
/// keys stay a group in the middle of a stretched deck in AIMP 5.40; Mayak-232's reel hubs, with
/// no margins, sit in the middle of their 118-px panels).
enum AIMPPlacement {
    /// How a control follows its parent along one axis.
    enum Anchor: Equatable {
        /// Anchored to both sides: it stretches between its margins.
        case stretch
        /// Anchored to the left or top: it keeps that margin.
        case low
        /// Anchored to the right or bottom: it keeps that margin.
        case high
        /// Anchored to neither: it moves by half the parent's change.
        case free

        init(low: Int, high: Int) {
            switch (low != 0, high != 0) {
            case (true, true): self = .stretch
            case (true, false): self = .low
            case (false, true): self = .high
            case (false, false): self = .free
            }
        }

        /// Its offset and length on an axis `total` long.
        func place(margins mLow: CGFloat, _ mHigh: CGFloat, size: CGFloat, in total: CGFloat) -> (CGFloat, CGFloat) {
            switch self {
            // Delphi keeps no negative size: margins wider than the parent leave nothing (Bento's
            // track lines, 300 px in and 168 px from the right, on its 346-px basic view).
            case .stretch: return (mLow, max(0, total - mLow - mHigh))
            case .low: return (mLow, size)
            case .high: return (total - mHigh - size, size)
            case .free: return (((total - size + mLow - mHigh) / 2).rounded(), size)
            }
        }

        /// Whether a control so placed is parked on this axis: hidden before the parent's start, or
        /// with no length. One that stretches never is (it may have no room yet at its item's own
        /// size); one that is free is judged where its margins put it, at the size they were set
        /// for, since in a smaller parent it moves off by half the difference.
        func parks(margins mLow: CGFloat, _ mHigh: CGFloat, size: CGFloat, in total: CGFloat) -> Bool {
            switch self {
            case .stretch: return false
            case .low, .free: return size <= 0 || mLow + size <= 0
            case .high: return size <= 0 || total - mHigh <= 0
            }
        }
    }

    /// The anchors left, top, right, bottom as each axis's kind; nil when not four numbers.
    static func anchoring(_ anchors: [Int]) -> (x: Anchor, y: Anchor)? {
        guard anchors.count == 4 else { return nil }
        return (Anchor(low: anchors[0], high: anchors[2]), Anchor(low: anchors[1], high: anchors[3]))
    }

    /// `anchors` and `margins` left, top, right, bottom; nil when either is not four numbers.
    static func rect(anchors: [Int], margins: [Int], size: CGSize, in parent: CGRect) -> CGRect? {
        guard let (ax, ay) = anchoring(anchors), margins.count == 4 else { return nil }
        let m = margins.map(CGFloat.init)
        let (x, w) = ax.place(margins: m[0], m[2], size: size.width, in: parent.width)
        let (y, h) = ay.place(margins: m[1], m[3], size: size.height, in: parent.height)
        return CGRect(x: parent.minX + x, y: parent.minY + y, width: w, height: h)
    }

    /// Whether a control is parked in a parent `parent` big: left of or above it, or with no room,
    /// on either axis. Anchors or margins that are not four numbers park it.
    static func isParked(anchors: [Int], margins: [Int], size: CGSize, in parent: CGSize) -> Bool {
        guard let (ax, ay) = anchoring(anchors), margins.count == 4 else { return true }
        let m = margins.map(CGFloat.init)
        return ax.parks(margins: m[0], m[2], size: size.width, in: parent.width)
            || ay.parks(margins: m[1], m[3], size: size.height, in: parent.height)
    }
}

extension AIMPPlacement {
    /// A control's `PlaceInfo`: `anchors` and `margins` (left, top, right, bottom) and a `Size`.
    struct Info: Sendable {
        let anchors: [Int]
        let margins: [Int]
        /// Nil when it is not two numbers: the control then has no room.
        let size: CGSize?

        /// Where it sits in `parent`, with the margins a script `moved` (0 left … 3 bottom) and the
        /// size it `sized` (0 width, 1 height; Delphi keeps none below 0).
        func rect(in parent: CGRect, moved: [Int: Double] = [:], sized: [Int: Double] = [:]) -> CGRect {
            var margins = margins
            for (side, value) in moved where margins.indices.contains(side) {
                // One no layout holds (NaN, infinity, past a million, as `AIMPNode.numbers` has it)
                // leaves the margin the skin gave.
                guard let whole = Int(exactly: value.rounded()), (-1_000_000...1_000_000).contains(whole) else { continue }
                margins[side] = whole
            }
            guard var size else { return .zero }
            func given(_ axis: Int) -> CGFloat? {
                sized[axis].flatMap { $0.isFinite && abs($0) <= 1_000_000 ? CGFloat(max(0, $0.rounded())) : nil }
            }
            size.width = given(0) ?? size.width
            size.height = given(1) ?? size.height
            return AIMPPlacement.rect(anchors: anchors, margins: margins, size: size, in: parent) ?? .zero
        }
    }
}
