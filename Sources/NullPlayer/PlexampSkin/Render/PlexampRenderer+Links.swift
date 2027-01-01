import CoreGraphics
import CoreText

/// A text's links as they are drawn (skins.md § *Links*), all measured in Plexamp 5.1.0-beta.6.
extension PlexampRenderer {
    /// A sliding text held still under the pointer: how far into its slide, and how far that is behind the clock.
    struct LinkHold {
        var text: String
        var behind = 0.0
        /// Where it is held, and since when the pointer has been off it.
        var at: Double?, left: Double?
    }

    /// Where each of a text's links is, by its place in `links`: as wide as its words and as tall as the type, a rect for each
    /// line it is on and for each copy of a text that loops.
    func linkPlaces(_ n: PlexampSceneNode) -> [(link: Int, rect: CGRect)] { places(of: n.links.map(\.range), in: n).map { ($0.index, $0.rect) } }

    private func places(of ranges: [Range<Int>], in n: PlexampSceneNode) -> [(index: Int, rect: CGRect)] {
        let layout = n.textLayout
        return textRuns(n, layout, frame: n.frame).flatMap { run in
            layout.lines.enumerated().flatMap { number, line -> [(index: Int, rect: CGRect)] in
                let start = layout.start(of: line, number: number, in: run.rect, align: run.align), shown = PlexampTextLayout.words(of: line)
                return ranges.enumerated().compactMap { i, range in
                    let part = range.clamped(to: shown)
                    guard !part.isEmpty else { return nil }
                    let a = CTLineGetOffsetForStringIndex(line, part.lowerBound, nil), b = CTLineGetOffsetForStringIndex(line, part.upperBound, nil)
                    return abs(b - a) < 0.5 ? nil : (i, CGRect(x: start.x + min(a, b), y: start.y - layout.ascent,
                                                             width: abs(b - a), height: layout.ascent + layout.descent))
                }
            }
        }
    }

    /// The link of `n` the pointer is on.
    func hoveredLink(in n: PlexampSceneNode) -> Int? { Self.key(n) == hoveredControl ? hoveredLink : nil }

    /// A value of `links`, as the skin writes it.
    private func linkValue(_ n: PlexampSceneNode, _ key: String) -> PlexampValue? {
        (n.node.properties["links"] as? [String: Any])?[key].flatMap { n.node.value("links." + key, raw: $0, machine: machine) }
    }

    /// A link's own colour; nil for the text's.
    func linkColor(_ n: PlexampSceneNode, _ i: Int) -> UInt32? {
        let hover = i == hoveredLink(in: n) ? linkValue(n, "hoverColor") : nil
        return (hover ?? linkValue(n, "color")).flatMap(PlexampNode.color)
    }

    /// The colour of the words between credited artists.
    func joinColor(_ n: PlexampSceneNode, ink: UInt32) -> UInt32 {
        let share = min(1, max(0, linkValue(n, "joinOpacity")?.numeral ?? 0.6))
        return UInt32((Double(ink >> 24) * share).rounded()) << 24 | ink & 0xFF_FFFF
    }

    /// The chip behind the link the pointer is on.
    func drawLinkChip(_ n: PlexampSceneNode, ink: UInt32, _ ctx: CGContext) {
        guard let hovered = hoveredLink(in: n) else { return }
        let chip = linkValue(n, "chip")
        if chip?.text == "none" { return }
        let pad = CGFloat(linkValue(n, "pad")?.numeral ?? 2), radius = CGFloat(linkValue(n, "radius")?.numeral ?? 4)
        let faint = UInt32((Double(ink >> 24) * 0.12).rounded()) << 24 | ink & 0xFF_FFFF
        ctx.saveGState()
        ctx.setFillColor(Self.cg(chip.flatMap(PlexampNode.color) ?? faint))
        for place in linkPlaces(n) where place.link == hovered {
            let r = place.rect.insetBy(dx: -pad, dy: 0), corner = max(0, min(radius, r.width / 2, r.height / 2))
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    /// The text at `runs`, each link in its own colour, the words between artists fainter. A link's pass is clipped to the band of its own line (`linkPlaces`), so a
    /// neighbouring line, a line-height away, keeps the text's colour.
    func drawLinked(_ n: PlexampSceneNode, ink: UInt32, _ layout: PlexampTextLayout, _ runs: [(rect: CGRect, align: String)], _ ctx: CGContext) {
        func draw() { for run in runs { layout.draw(in: ctx, rect: run.rect, align: run.align) } }
        let colored = linkPlaces(n).compactMap { place in linkColor(n, place.link).map { (rect: place.rect, color: $0) } }
            + (n.joins.isEmpty ? [] : places(of: n.joins, in: n).map { (rect: $0.rect, color: joinColor(n, ink: ink)) })
        ctx.saveGState()
        if !colored.isEmpty {
            ctx.addRect(ctx.boundingBoxOfClipPath)
            for c in colored { ctx.addRect(c.rect) }
            ctx.clip(using: .evenOdd)
        }
        draw()
        ctx.restoreGState()
        for c in colored {
            ctx.saveGState()
            ctx.clip(to: c.rect)
            ctx.setFillColor(Self.cg(c.color))
            draw()
            ctx.restoreGState()
        }
    }

    /// How far a text with links is into its slide, `elapsed` since its words came: it holds still while the pointer is on it,
    /// and let go waits `pause` and goes on from there.
    func linkedSlide(_ n: PlexampSceneNode, elapsed: Double, pause: Double) -> Double {
        let key = Self.key(n)
        var hold = linkHolds[key].flatMap { $0.text == n.textWords ? $0 : nil } ?? LinkHold(text: n.textWords)
        defer { linkHolds[key] = hold }
        if key == hoveredControl {
            hold.at = hold.at ?? elapsed - hold.behind
            hold.left = nil
        } else if hold.at != nil {
            hold.left = hold.left ?? elapsed
            if elapsed - (hold.left ?? elapsed) >= pause {
                hold.behind = elapsed - (hold.at ?? 0)
                hold.at = nil
            }
        }
        return hold.at ?? elapsed - hold.behind
    }
}
