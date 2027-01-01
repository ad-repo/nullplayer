import CoreGraphics
import CoreText
import Foundation

/// A text's `glyphs` program (`skins.md` § `text`, `language.md` § *Items*): each character drawn on
/// its own, moved by `p.dx`/`p.dy` (points), turned by `p.rotate` (turns) about where it stands on its baseline, and scaled by
/// `p.scale` with its share of the line, at `p.alpha` (measured in Plexamp 5.1.0-beta.6). The program reads `i` and `n` (the
/// character and how many), `c` (its code point), `w` and `wn` (its word and how many words). Delay's readouts are one strip of
/// digits a program slides so one shows.
enum PlexampGlyphs {
    static func draw(_ layout: PlexampTextLayout, words: String, program: PlexampItemProgram, rect: CGRect,
                     align: String, machine: PlexampMachine, in ctx: CGContext,
                     each: (Int) -> Void = { _ in }, color: (Int) -> UInt32? = { _ in nil }) {
        let scalars = Array(words.unicodeScalars)
        // Each character's word, counted as runs of non-spaces.
        var wordOf: [Int] = []
        var word = -1, inWord = false
        for s in scalars {
            let space = s.properties.isWhitespace
            if !space, !inWord { word += 1 }
            inWord = !space
            wordOf.append(max(word, 0))
        }
        let records = program.records(count: scalars.count, size: rect.size, origin: rect.origin, persist: false, machine: machine) { i in
            machine.externals["c"] = .int(Int(scalars[i].value))
            machine.externals["w"] = .float(Double(wordOf[i]))
            machine.externals["wn"] = .float(Double(word + 1))
            each(i)
        }
        // A string index (UTF-16) to the character it starts.
        var characterAt: [Int: Int] = [:]
        var u16 = 0
        for (i, s) in scalars.enumerated() { characterAt[u16] = i; u16 += s.utf16.count }

        ctx.saveGState()
        ctx.textMatrix = .identity
        func number(_ i: Int, _ field: String, _ plain: Double) -> CGFloat {
            CGFloat((i < records.count ? records[i][field]?.number : nil) ?? program.unset(field, plain))
        }
        for (lineIndex, line) in layout.lines.enumerated() {
            var glyphs: [(font: CTFont, glyph: CGGlyph, character: Int, x: CGFloat)] = []
            for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
                let count = CTRunGetGlyphCount(run)
                guard count > 0, let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] else { continue }
                var ids = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                var indices = [CFIndex](repeating: 0, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &ids)
                CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
                CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
                for g in 0..<count { glyphs.append((font as! CTFont, ids[g], characterAt[indices[g]] ?? 0, positions[g].x)) }
            }
            // A scaled glyph takes as much of its line as it is wide, and the line is aligned as it comes out.
            let end = layout.width(of: line)
            var places: [CGFloat] = [], width: CGFloat = 0
            for (g, glyph) in glyphs.enumerated() {
                places.append(width)
                let next = g + 1 < glyphs.count ? min(glyphs[g + 1].x, max(end, glyph.x)) : max(end, glyph.x)
                width += (next - glyph.x) * number(glyph.character, "scale", 1)
            }
            // The line's leading cell padding is part of its width and moves its start, as `PlexampTextLayout.start` has it.
            let lead = PlexampTextLayout.cellInset(of: line), total = lead + width
            let left = (align == "center" ? rect.midX - total / 2 : align == "right" ? rect.maxX - total : rect.minX) + lead
            let baseline = layout.start(of: line, number: lineIndex, in: rect, align: align).y
            for (g, glyph) in glyphs.enumerated() {
                let i = glyph.character, alpha = number(i, "alpha", 1), scale = number(i, "scale", 1)
                guard alpha > 0.002, scale != 0 else { continue }
                ctx.saveGState()
                ctx.setAlpha(alpha)
                if let color = color(i) { ctx.setFillColor(PlexampRenderer.cg(color)) }
                ctx.translateBy(x: left + places[g] + number(i, "dx", 0), y: baseline + number(i, "dy", 0))
                ctx.rotate(by: number(i, "rotate", 0) * 2 * .pi)
                // Glyphs draw y up: flip about the baseline the context is y-down at.
                ctx.scaleBy(x: scale, y: -scale)
                CTFontDrawGlyphs(glyph.font, [glyph.glyph], [.zero], 1, ctx)
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()
    }
}
