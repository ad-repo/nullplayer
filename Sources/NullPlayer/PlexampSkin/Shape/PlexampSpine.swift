import AppKit

/// The back of a shut sleeve (`PlexampGatefold`): the track's artist and title down it, on the cover's mean colour darkened.
final class PlexampSpine {
    /// Its width by the open sleeve's: that of the two boards together.
    static let share: CGFloat = 0.11
    private var kept: (plane: PlexampPlane, cover: CGImage?, words: [String])?

    /// Its plane for an open sleeve of `sleeve` points, kept while the track and the size stay.
    func plane(for sleeve: CGSize, pixelRatio: Double, _ content: PlexampSkinContent) -> PlexampPlane? {
        let size = CGSize(width: sleeve.width * Self.share, height: sleeve.height)
        let width = Int((size.width * pixelRatio).rounded()), height = Int((size.height * pixelRatio).rounded())
        let words = ["artist", "title"].compactMap { content.fields[$0] }.filter { !$0.isEmpty }
        if let kept, kept.cover === content.cover, kept.words == words, kept.plane.texture.width == width, kept.plane.texture.height == height { return kept.plane }
        guard let plane = PlexampPlane(width: width, height: height) else { return nil }
        let ctx = plane.context
        PlexampSkinStage.useWindowPoints(ctx, pixelRatio)
        let mean = PlexampColor.channels(PlexampCoverSampler(content.cover).area(0.5, 0.5, 1, 1)) * 0.45
        ctx.setFillColor(CGColor(srgbRed: mean.x, green: mean.y, blue: mean.z, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        Self.draw(words, size, ctx)
        kept = (plane, content.cover, words)
        return plane
    }

    /// Reading downwards, the artist heavier than the title: smaller where they are long, and cut short past that.
    private static func draw(_ words: [String], _ size: CGSize, _ ctx: CGContext) {
        let room = Double(size.height * 0.84)
        func line(_ points: CGFloat) -> CTLine {
            let text = NSMutableAttributedString()
            for (i, word) in words.enumerated() {
                text.append(NSAttributedString(string: (i == 0 ? "" : "   ") + word, attributes: [
                    .font: NSFont.systemFont(ofSize: points, weight: i == 0 ? .bold : .regular), .foregroundColor: NSColor.white]))
            }
            return CTLineCreateWithAttributedString(text)
        }
        let points = size.width * 0.38, full = line(points), fitted = line(points * max(0.7, min(1, room * 0.97 / max(1, CTLineGetTypographicBounds(full, nil, nil, nil)))))
        let mark = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: NSFont.systemFont(ofSize: points * 0.7), .foregroundColor: NSColor.white]))
        guard let shown = CTLineCreateTruncatedLine(fitted, room, .end, mark) else { return }
        var ascent: CGFloat = 0, descent: CGFloat = 0
        _ = CTLineGetTypographicBounds(shown, &ascent, &descent, nil)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // Turned a quarter to the right; the text matrix undoes the canvas's y down.
        ctx.translateBy(x: size.width / 2, y: size.height * 0.08)
        ctx.rotate(by: .pi / 2)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: 0, y: (ascent - descent) / 2)
        CTLineDraw(shown, ctx)
    }
}
