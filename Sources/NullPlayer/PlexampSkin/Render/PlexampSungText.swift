import CoreGraphics
import CoreText
import Foundation

/// A text drawn as it is sung (language.md § *Lyrics*): its `color`, with what has been sung in its `sung` colour over it, and its
/// words moved by `eachWord` or its letters by `glyphs`.
struct PlexampSungText {
    let node: PlexampSceneNode
    let sung: [PlexampLyricsMoment.Sung]
    let machine: PlexampMachine
    let ink: UInt32
    /// The `sung` colour, how it comes (`sweep`, `word` or `line`) and how wide the sweep's edge is.
    private let sungInk: UInt32
    private let by: String
    private let soft: Double
    /// Each UTF-16 place of the text to the word it is in, a space to the one before it.
    private let wordAt: [Int]

    init(_ n: PlexampSceneNode, _ sung: [PlexampLyricsMoment.Sung], ink: UInt32, sungInk plain: UInt32?, machine: PlexampMachine) {
        (node, self.sung, self.machine, self.ink) = (n, sung, machine, ink)
        let spec = n.node.properties["sung"] as? [String: Any] ?? [:]
        func value(_ key: String) -> PlexampValue? { spec[key].flatMap { n.node.value("sung." + key, raw: $0, machine: machine) } }
        sungInk = value("color").flatMap(PlexampNode.color) ?? plain ?? ink
        by = spec["by"] as? String ?? "sweep"
        // ponytail: a sweep edge of 1,000 points is wider than any line; the bound keeps the strips to at most that many.
        soft = min(1_000, max(0, value("soft")?.numeral ?? 0))
        let text = n.shownText
        var at = [Int](repeating: 0, count: text.utf16.count + 1)
        for (i, word) in sung.enumerated() {
            for k in word.range.lowerBound.utf16Offset(in: text)..<at.count { at[k] = i }
        }
        wordAt = at
    }

    func draw(_ layout: PlexampTextLayout, in rect: CGRect, align: String, _ ctx: CGContext) {
        guard !sung.isEmpty else { return layout.draw(in: ctx, rect: rect, align: align) }
        if let source = node.node.properties["glyphs"] as? String, let program = node.node.itemProgram(source, machine: machine) {
            return drawLetters(layout, program, in: rect, align: align, ctx)
        }
        var records: [[String: PlexampValue]] = []
        if let source = node.node.properties["eachWord"] as? String, let program = node.node.itemProgram(source, machine: machine) {
            records = program.records(count: sung.count, size: rect.size, origin: rect.origin, persist: false, machine: machine) { readWord($0) }
            // A field it sets for some words only is 0 in the others: a colour, clear.
            for field in ["alpha", "scale", "lit", "color"] where program.unset(field, 1) == 0 {
                for i in records.indices where records[i][field] == nil { records[i][field] = field == "color" ? .color(0) : .float(0) }
            }
        }
        ctx.saveGState()
        ctx.textMatrix = .identity
        var words: [Int: [Piece]] = [:]
        for (i, line) in layout.lines.enumerated() {
            let start = layout.start(of: line, number: i, in: rect, align: align)
            for (word, letters) in letters(of: line) { words[word, default: []].append(Piece(letters, at: start)) }
        }
        for (word, pieces) in words.sorted(by: { $0.key < $1.key }) {
            draw(pieces, word: word, record: records.indices.contains(word) ? records[word] : [:], layout, ctx)
        }
        ctx.restoreGState()
    }

    // MARK: - Words

    /// A font's glyphs, each where its line puts it.
    private struct Letters {
        var font: CTFont
        var glyphs: [CGGlyph] = []
        var places: [CGPoint] = []
        var end: CGFloat = 0
        var isMirrored = false
    }

    /// A line's glyphs by the word they are in.
    private func letters(of line: CTLine) -> [(word: Int, [Letters])] {
        var words: [(word: Int, [Letters])] = []
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0, let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] else { continue }
            let all = CFRange(location: 0, length: 0)
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count), indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, all, &glyphs); CTRunGetPositions(run, all, &places)
            CTRunGetAdvances(run, all, &advances); CTRunGetStringIndices(run, all, &indices)
            var isNew = true
            for g in 0..<count {
                let word = wordAt.indices.contains(indices[g]) ? wordAt[indices[g]] : 0
                if words.last?.word != word { words.append((word, [])) ; isNew = true }
                if isNew { words[words.count - 1].1.append(Letters(font: font as! CTFont, isMirrored: CTRunGetStatus(run).contains(.rightToLeft))); isNew = false }
                let w = words.count - 1, l = words[w].1.count - 1
                words[w].1[l].glyphs.append(glyphs[g]); words[w].1[l].places.append(places[g])
                // The space after a word isn't swept.
                let isSpace = advances[g].width > 0 && CTFontGetBoundingRectsForGlyphs(font as! CTFont, .default, [glyphs[g]], nil, 1).isEmpty
                if !isSpace { words[w].1[l].end = places[g].x + advances[g].width }
            }
        }
        return words
    }

    /// What of a word is on one line: a stamp of several words, or a whole line of a song timed by the line, may take more than one.
    private struct Piece {
        let letters: [Letters]
        let start: CGPoint
        let left: CGFloat, right: CGFloat

        init(_ letters: [Letters], at start: CGPoint) {
            (self.letters, self.start) = (letters, start)
            let first = letters.first?.places.first?.x ?? 0
            left = start.x + first
            right = start.x + max(first, letters.map(\.end).max() ?? first)
        }
    }

    /// A word about its own middle, as its `eachWord` record has it. On several lines it is swept along each at once.
    private func draw(_ pieces: [Piece], word: Int, record: [String: PlexampValue], _ layout: PlexampTextLayout, _ ctx: CGContext) {
        let alpha = record["alpha"]?.number ?? 1
        guard alpha > 0.002, let first = pieces.first, let last = pieces.last else { return }
        let middle = CGPoint(x: ((pieces.map(\.left).min() ?? 0) + (pieces.map(\.right).max() ?? 0)) / 2,
                             y: (first.start.y + last.start.y + layout.lineHeight) / 2 - layout.firstBaseline)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setAlpha(CGFloat(alpha))
        ctx.translateBy(x: middle.x + CGFloat(record["dx"]?.number ?? 0), y: middle.y + CGFloat(record["dy"]?.number ?? 0))
        ctx.rotate(by: CGFloat(record["rotate"]?.number ?? 0) * 2 * .pi)
        let scale = CGFloat(record["scale"]?.number ?? 1)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -middle.x, y: -middle.y)
        let plain = record["color"].flatMap(PlexampNode.color) ?? ink
        let lit = record["lit"]?.number ?? lit(word)
        for piece in pieces { sweep(piece, lit: lit, plain: plain, layout, ctx) }
    }

    private func sweep(_ piece: Piece, lit: Double, plain: UInt32, _ layout: PlexampTextLayout, _ ctx: CGContext) {
        func paint(_ color: UInt32) {
            ctx.saveGState()
            ctx.translateBy(x: piece.start.x, y: piece.start.y)
            ctx.scaleBy(x: 1, y: -1)
            ctx.setFillColor(PlexampRenderer.cg(color))
            for l in piece.letters { CTFontDrawGlyphs(l.font, l.glyphs, l.places, l.glyphs.count, ctx) }
            ctx.restoreGState()
        }
        if lit <= 0 || plain == sungInk { return paint(plain) }
        if lit >= 1 { return paint(sungInk) }
        // Cut into strips that meet on whole pixels, so each is painted once. The clip reaches the face's ascent and descent,
        // not only the line's spacing, which a large face in a tight line doesn't fill.
        let face = piece.letters.first.map { CTFontGetAscent($0.font) + CTFontGetDescent($0.font) } ?? 0
        let reach = max(layout.lineHeight * 2, face)
        // Hebrew and Arabic light up from their right: the same strips, turned about the word's middle.
        let isMirrored = piece.letters.first?.isMirrored ?? false
        func strip(_ a: CGFloat, _ b: CGFloat, _ color: UInt32) {
            let (from, to) = isMirrored ? (piece.left + piece.right - b, piece.left + piece.right - a) : (a, b)
            ctx.saveGState()
            ctx.setShouldAntialias(false)
            ctx.clip(to: CGRect(x: from, y: piece.start.y - reach, width: to - from, height: reach * 2))
            ctx.setShouldAntialias(true)
            paint(color)
            ctx.restoreGState()
        }
        let soft = CGFloat(soft), edge = piece.left - soft + CGFloat(lit) * (piece.right - piece.left + soft), steps = Int(soft.rounded(.up))
        strip(piece.left - reach, edge, sungInk)
        for s in 0..<steps {
            let share = CGFloat(steps)
            strip(edge + soft * CGFloat(s) / share, edge + soft * CGFloat(s + 1) / share, PlexampColor.mixOk(sungInk, plain, (Double(s) + 0.5) / Double(steps)))
        }
        strip(edge + soft, piece.right + reach, plain)
    }

    /// How much of a word is in the `sung` colour.
    private func lit(_ word: Int) -> Double {
        switch by {
        case "word": return sung[word].age >= 0 ? 1 : 0
        case "line": return sung[0].age >= 0 ? 1 : 0
        default: return sung[word].lit
        }
    }

    private func readWord(_ i: Int) {
        machine.externals["wordProgress"] = .float(sung[i].progress)
        machine.externals["wordAge"] = .float(sung[i].age)
        machine.externals["wordRel"] = .int(sung[i].rel)
    }

    // MARK: - Letters

    /// Letter by letter, each with its share of its word's time.
    private func drawLetters(_ layout: PlexampTextLayout, _ program: PlexampItemProgram, in rect: CGRect, align: String, _ ctx: CGContext) {
        let text = node.shownText
        // Each character's word, and its place in it.
        var words: [Int] = [], shares: [(progress: Double, age: Double)] = [], u16 = 0
        for s in text.unicodeScalars {
            let w = wordAt[u16], word = sung[w]
            let length = max(1, text[word.range].unicodeScalars.count)
            let k = min(length - 1, max(0, text.unicodeScalars.distance(from: word.range.lowerBound, to: String.Index(utf16Offset: u16, in: text))))
            words.append(w)
            shares.append(word.letter(k, of: length))
            u16 += s.utf16.count
        }
        PlexampGlyphs.draw(layout, words: text, program: program, rect: rect, align: align, machine: machine, in: ctx,
                           each: { i in
                               readWord(words[i])
                               machine.externals["letterProgress"] = .float(shares[i].progress)
                               machine.externals["letterAge"] = .float(shares[i].age)
                           },
                           color: { i in
                               let lit = by == "sweep" ? shares[i].progress : lit(words[i])
                               return lit <= 0 ? ink : lit >= 1 ? sungInk : PlexampColor.mixOk(ink, sungInk, lit)
                           })
    }
}
