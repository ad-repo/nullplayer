import CoreGraphics

/// The bar row of an analyzer: every bar on one whole-pixel pitch, the row centred in its box.
/// Shared by the `<vis>` analyzer and the `{0000000A}` holder's analyzer, so both lay out the same row.
struct WasabiAnalyzerColumns {
    let count: Int
    let pitch: CGFloat
    let gap: CGFloat
    let originX: CGFloat

    /// The row for about `bands` bars across `frame`. The pitch is rounded to whole pixels and the
    /// count follows from it, so the row fills the box: at a 1px pitch that is more bars than `bands`
    /// (a 108px `thin` box draws 108), never a narrower row with empty margins. Thin bars and any
    /// pitch under 3px abut; a wide row keeps a gap of a quarter of the pitch, rounded, at least 1px.
    static func layout(bands: Int, in frame: CGRect, isThin: Bool) -> WasabiAnalyzerColumns {
        let width = max(1, frame.width.rounded(.down))
        let pitch = max(1, (width / CGFloat(max(1, bands))).rounded())
        let count = max(1, Int(width / pitch))
        let gap: CGFloat = isThin || pitch < 3 ? 0 : max(1, (pitch / 4).rounded())
        let originX = frame.minX.rounded(.down) + ((width - CGFloat(count) * pitch) / 2).rounded(.down)
        return WasabiAnalyzerColumns(count: count, pitch: pitch, gap: gap, originX: originX)
    }

    /// Bar `index`. The gap sits after the bar, its left half rounded down, so an odd pixel of gap
    /// falls on the right.
    func column(_ index: Int) -> (x: CGFloat, width: CGFloat) {
        (originX + CGFloat(index) * pitch + (gap / 2).rounded(.down), pitch - gap)
    }
}
