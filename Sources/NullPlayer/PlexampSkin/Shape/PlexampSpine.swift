import AppKit

/// The back of a shut sleeve (`PlexampGatefold`): the track's artist and title down it, alone: the cover's edges are under them.
/// Words too long for it go by, again and again; for the listener who wants less motion they are cut short.
final class PlexampSpine {
    /// Its width by the open sleeve's: that of the two boards together.
    static let share: CGFloat = 0.11
    /// How long the start of long words stays before they go by, in seconds.
    static let hold = 2.0

    /// The words laid out for one track and size, and since when they are shown.
    private struct Words {
        let cover: CGImage?, words: [String], size: CGSize, isStill: Bool
        let line: CTLine, points: CGFloat, isDark: Bool, room: CGFloat, since: TimeInterval
        let length: CGFloat, middle: CGFloat
        /// How far on the line comes again; 0 where it fits.
        var round: CGFloat { length > room ? length + points * 3 : 0 }

        /// How far the line has gone by at `time`.
        func gone(at time: TimeInterval) -> CGFloat {
            guard round > 0, !isStill else { return 0 }
            let speed = Double(points) * 2.2
            return CGFloat(max(0, (time - since).truncatingRemainder(dividingBy: PlexampSpine.hold + Double(round) / speed) - PlexampSpine.hold) * speed)
        }
    }
    private var words: Words?
    private var kept: (plane: PlexampPlane, gone: CGFloat)?

    /// Its plane at `time` for an open sleeve of `sleeve` points, kept while nothing on it moves.
    func plane(for sleeve: CGSize, pixelRatio: Double, _ content: PlexampSkinContent, at time: TimeInterval, isStill: Bool) -> PlexampPlane? {
        let size = CGSize(width: sleeve.width * Self.share, height: sleeve.height), shown = ["artist", "title"].compactMap { content.fields[$0] }.filter { !$0.isEmpty }
        if words.map({ $0.cover === content.cover && $0.words == shown && $0.size == size && $0.isStill == isStill }) != true {
            words = Self.layOut(shown, size, content.cover, isStill: isStill, since: time)
            kept = nil
        }
        let width = Int((size.width * pixelRatio).rounded()), height = Int((size.height * pixelRatio).rounded())
        guard let words else { return nil }
        let gone = (words.gone(at: time) * pixelRatio).rounded() / pixelRatio
        if let kept, kept.gone == gone, kept.plane.texture.width == width, kept.plane.texture.height == height { return kept.plane }
        // Another each time: the shape may still be drawn from the last (`PlexampTurns`).
        guard let plane = PlexampPlane(width: width, height: height) else { return nil }
        PlexampSkinStage.useWindowPoints(plane.context, pixelRatio)
        Self.draw(words, gone: gone, plane.context)
        kept = (plane, gone)
        return plane
    }

    /// The artist heavier than the title, and both smaller where they are long.
    private static func layOut(_ words: [String], _ size: CGSize, _ cover: CGImage?, isStill: Bool, since: TimeInterval) -> Words {
        // Dark on a cover with light edges, as those are the back's colours.
        let art = PlexampCoverSampler(cover)
        let light = [0.02, 0.98].map { PlexampColor.luminanceLinear(PlexampColor.channels(art.area($0, 0.5, 0.04, 1))) }.reduce(0, +) / 2
        let isDark = cover != nil && light > 0.35, ink = isDark ? NSColor(white: 0.08, alpha: 1) : .white, room = size.height * 0.84
        func line(_ words: [String], _ points: CGFloat) -> CTLine {
            let text = NSMutableAttributedString()
            for (i, word) in words.enumerated() {
                text.append(NSAttributedString(string: (i == 0 ? "" : "   ") + word, attributes: [
                    .font: NSFont.systemFont(ofSize: points, weight: i == 0 ? .bold : .regular), .foregroundColor: ink]))
            }
            return CTLineCreateWithAttributedString(text)
        }
        func length(_ line: CTLine) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) }
        let full = size.width * 0.38, points = full * max(0.7, min(1, room * 0.97 / max(1, length(line(words, full)))))
        var shown = line(words, points)
        if isStill, length(shown) > room { shown = CTLineCreateTruncatedLine(shown, Double(room), .end, line(["…"], points)) ?? shown }
        var ascent: CGFloat = 0, descent: CGFloat = 0
        _ = CTLineGetTypographicBounds(shown, &ascent, &descent, nil)
        return Words(cover: cover, words: words, size: size, isStill: isStill, line: shown, points: points, isDark: isDark, room: room, since: since,
                     length: length(shown), middle: (ascent - descent) / 2)
    }

    /// Reading downwards.
    private static func draw(_ words: Words, gone: CGFloat, _ ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // Turned a quarter to the right; the text matrix undoes the canvas's y down.
        ctx.translateBy(x: words.size.width / 2, y: (words.size.height - words.room) / 2)
        ctx.rotate(by: .pi / 2)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: words.points * 0.35, color: CGColor(gray: words.isDark ? 1 : 0, alpha: 0.6))
        for start in words.round > 0 ? [-gone, words.round - gone] : [0] {
            ctx.textPosition = CGPoint(x: start, y: words.middle)
            CTLineDraw(words.line, ctx)
        }
        ctx.restoreGState()
        guard words.round > 0, !words.isStill else { return }
        // It comes and goes softly at both ends; at rest its start is all there.
        let soft = words.points * 1.2 / words.room, from: CGFloat = gone > 0 ? 0 : 1
        guard let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: [from, 1, 1, 0].map { CGColor(gray: 0, alpha: $0) } as CFArray,
                                    locations: [0, soft, 1 - soft, 1]) else { return }
        ctx.setBlendMode(.destinationIn)
        // Past the ends too, where it is as at them: the shadow of the first letters at rest.
        ctx.drawLinearGradient(fade, start: .zero, end: CGPoint(x: words.room, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
}
