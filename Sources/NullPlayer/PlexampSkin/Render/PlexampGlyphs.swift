import CoreGraphics
import CoreText
import Foundation

/// A text's `glyphs` program (`skins.md` § `text`, `language.md` § *Items*): each character drawn on
/// its own, moved by `p.dx`/`p.dy` (points), turned by `p.rotate` (turns) and scaled by `p.scale` about
/// its middle, at `p.alpha`. The program reads `i` and `n` (the character and how many), `c` (its code
/// point), `w` and `wn` (its word and how many words). Delay's readouts are one strip of digits a
/// program slides so one shows.
enum PlexampGlyphs {
    static func draw(_ layout: PlexampTextLayout, words: String, program: PlexampItemProgram, rect: CGRect,
                     align: String, machine: PlexampMachine, in ctx: CGContext) {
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
        }
        // A string index (UTF-16) to the character it starts.
        var characterAt: [Int: Int] = [:]
        var u16 = 0
        for (i, s) in scalars.enumerated() { characterAt[u16] = i; u16 += s.utf16.count }

        ctx.saveGState()
        ctx.textMatrix = .identity
        for (lineIndex, line) in layout.lines.enumerated() {
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
            var x0 = rect.minX
            if align == "center" { x0 = rect.midX - width / 2 } else if align == "right" { x0 = rect.maxX - width }
            let baseline = rect.minY + CGFloat(lineIndex) * layout.lineHeight + layout.firstBaseline
            for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
                let count = CTRunGetGlyphCount(run)
                guard count > 0, let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] else { continue }
                let ctFont = font as! CTFont
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                var advances = [CGSize](repeating: .zero, count: count)
                var indices = [CFIndex](repeating: 0, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
                CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
                CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
                CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
                for g in 0..<count {
                    let i = characterAt[indices[g]] ?? 0
                    let f = i < records.count ? records[i] : [:]
                    let alpha = f["alpha"]?.number ?? 1
                    guard alpha > 0.002 else { continue }
                    let dx = CGFloat(f["dx"]?.number ?? 0), dy = CGFloat(f["dy"]?.number ?? 0)
                    let rotate = CGFloat(f["rotate"]?.number ?? 0), scale = CGFloat(f["scale"]?.number ?? 1)
                    let origin = CGPoint(x: x0 + positions[g].x + dx, y: baseline + dy)
                    let middle = CGPoint(x: origin.x + advances[g].width / 2, y: origin.y - layout.ascent / 2)
                    ctx.saveGState()
                    ctx.setAlpha(CGFloat(alpha))
                    ctx.translateBy(x: middle.x, y: middle.y)
                    if rotate != 0 { ctx.rotate(by: rotate * 2 * .pi) }
                    if scale != 1 { ctx.scaleBy(x: scale, y: scale) }
                    // Glyphs draw y up: flip about the baseline the context is y-down at.
                    ctx.translateBy(x: origin.x - middle.x, y: origin.y - middle.y)
                    ctx.scaleBy(x: 1, y: -1)
                    var glyph = glyphs[g]
                    var at = CGPoint.zero
                    CTFontDrawGlyphs(ctFont, &glyph, &at, 1, ctx)
                    ctx.restoreGState()
                }
            }
        }
        ctx.restoreGState()
    }
}
