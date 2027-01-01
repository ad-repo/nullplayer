import Foundation

/// The playing track's timed lyrics as a skin reads them (language.md § *Lyrics*), made from the app's own (`Lyrics`): every
/// line and word with the time it is sung over, and a rest of five seconds or more as a line of its own.
struct PlexampLyrics: Equatable {
    struct Word: Equatable {
        var text: String
        var start: Double, end: Double
    }
    struct Line: Equatable {
        var text: String
        var start: Double, end: Double
        /// Empty in a song timed by the line, whose lines light whole.
        var words: [Word] = []
        var isRest = false
    }

    let lines: [Line]
    /// What `of: words` lists: every word, or in a song timed by the line every line (as Plexamp 5.1.0-beta.6 has it).
    let words: [Line]

    private static let rest = 5.0
    /// A rest's three dots, lit in turn.
    private static func rest(from start: Double, to end: Double) -> Line {
        let third = (end - start) / 3
        return Line(text: "• • •", start: start, end: end,
                    words: (0..<3).map { Word(text: "•", start: start + Double($0) * third, end: start + Double($0 + 1) * third) }, isRest: true)
    }

    /// Nil for lyrics with no times. `duration`: where the last line ends, 0 when it isn't known.
    init?(_ lyrics: Lyrics, duration: Double) {
        let timed = lyrics.timedLines
        guard timed.contains(where: { !$0.text.isEmpty }) else { return nil }
        var lines: [Line] = []
        for (i, line) in timed.enumerated() {
            let next = i + 1 < timed.count ? timed[i + 1].time : duration > line.time ? duration : line.time + Self.rest
            guard !line.text.trimmingCharacters(in: .whitespaces).isEmpty else {
                // An empty line says the one before it is over: a rest if it lasts.
                if next - line.time >= Self.rest, i + 1 < timed.count { lines.append(Self.rest(from: line.time, to: next)) }
                continue
            }
            let words = Self.words(of: line, until: next)
            let end = words.last?.end ?? next
            lines.append(Line(text: line.text, start: line.time, end: end, words: words))
            if !words.isEmpty, next - end >= Self.rest, i + 1 < timed.count { lines.append(Self.rest(from: end, to: next)) }
        }
        // A song timed by the word rests before its first line too. One timed by the line doesn't (measured in Plexamp).
        if let first = lines.first, !first.words.isEmpty, !first.isRest, first.start >= Self.rest { lines.insert(Self.rest(from: 0, to: first.start), at: 0) }
        self.lines = lines
        words = lines.flatMap { line in
            line.words.isEmpty ? [line] : line.words.map { Line(text: $0.text, start: $0.start, end: $0.end, words: [$0], isRest: line.isRest) }
        }
    }

    /// The line's stamps as words, each until the next. A stamp may cover part of a word or several, and goes as written.
    // ponytail: LRC doesn't say when the last word ends; taken as long as the line's others, and at least 0.4 s.
    private static func words(of line: Lyrics.TimedLine, until next: Double) -> [Word] {
        let stamps = line.words
        guard let first = stamps.first, let last = stamps.last else { return [] }
        let usual = stamps.count > 1 ? (last.time - first.time) / Double(stamps.count - 1) : 1
        return stamps.enumerated().map { i, w in
            let end = i + 1 < stamps.count ? stamps[i + 1].time : min(next, w.time + max(0.4, usual * 1.5))
            return Word(text: w.text.trimmingCharacters(in: .whitespaces), start: w.time, end: max(end, w.time))
        }.filter { !$0.text.isEmpty }
    }

    /// The last of `list` begun by `time`; -1 before the first.
    static func index(in list: [Line], at time: Double) -> Int { (list.lastIndex { $0.start <= time }) ?? -1 }

    static func progress(_ start: Double, _ end: Double, at time: Double) -> Double {
        time < start ? 0 : end <= start ? 1 : min(1, (time - start) / (end - start))
    }
}

/// The lyrics at one moment of the song, for a frame.
struct PlexampLyricsMoment {
    let lyrics: PlexampLyrics
    let time: Double
    let line: Int, word: Int
    /// The track the lyrics were found for: a press on a line goes to that track's time only (`PlexampLyricEntry.seekTime`).
    let track: UUID?

    init(_ lyrics: PlexampLyrics, at time: Double, track: UUID? = nil) {
        self.lyrics = lyrics
        self.time = time
        self.track = track
        line = PlexampLyrics.index(in: lyrics.lines, at: time)
        word = PlexampLyrics.index(in: lyrics.words, at: time)
    }

    /// `of` of a repeat: its entries and which is being sung.
    func list(_ of: String) -> (entries: [PlexampLyrics.Line], current: Int) { of == "words" ? (lyrics.words, word) : (lyrics.lines, line) }

    func text(_ index: Int) -> String { lyrics.lines.indices.contains(index) ? lyrics.lines[index].text : "" }

    /// An entry as `item` reads it.
    func record(_ index: Int, of: String, drawnAt drawn: Int, count: Int) -> PlexampValue {
        let (entries, current) = list(of), e = entries[index], rel = index - current
        return .record([
            "text": .string(e.text), "progress": .float(PlexampLyrics.progress(e.start, e.end, at: time)), "age": .float(time - e.start),
            "gap": .bool(e.isRest), "rel": .int(rel), "at": .float(Double(rel)), "current": .bool(rel == 0), "played": .bool(rel < 0),
            "index": .int(drawn), "count": .int(count),
        ])
    }

    /// One word of a text and how it is being sung.
    struct Sung {
        var range: Range<String.Index>
        var start: Double, end: Double
        var progress: Double, age: Double
        /// Words from the one being sung, in its line.
        var rel: Int
        /// A song timed by the line has each line as one word, lit whole as it starts (measured in Plexamp 5.1.0-beta.6).
        var isWholeLine = false
        var lit: Double { isWholeLine ? (age >= 0 ? 1 : 0) : progress }

        /// The numbers of its `k`th letter of `n`, which has its share of the word's time.
        func letter(_ k: Int, of n: Int) -> (progress: Double, age: Double) {
            guard !isWholeLine else { return (lit, age) }
            let share = (end - start) / Double(n)
            return (min(1, max(0, progress * Double(n) - Double(k))), age - Double(k) * share)
        }
    }

    /// The words of `shown` (what a text shows of `line`, in whatever case) as they are sung.
    func sung(_ line: PlexampLyrics.Line, in shown: String) -> [Sung] {
        guard !line.words.isEmpty else {
            return [Sung(range: shown.startIndex..<shown.endIndex, start: line.start, end: line.end,
                         progress: PlexampLyrics.progress(line.start, line.end, at: time), age: time - line.start, rel: 0, isWholeLine: true)]
        }
        let now = line.words.lastIndex { $0.start <= time } ?? -1
        var from = shown.startIndex
        return line.words.enumerated().compactMap { i, w in
            guard let range = shown.range(of: w.text, options: .caseInsensitive, range: from..<shown.endIndex) else { return nil }
            from = range.upperBound
            return Sung(range: range, start: w.start, end: w.end, progress: PlexampLyrics.progress(w.start, w.end, at: time), age: time - w.start, rel: i - now)
        }
    }
}

/// The ready-made view (`"type": "lyrics"`), which is a list a skin could write itself.
enum PlexampLyricsView {
    /// Where it holds the line being sung, how its lines fade and its colours: measured in Plexamp 5.1.0-beta.6.
    static func expand(_ node: [String: Any]) -> [String: Any] {
        var item: [String: Any] = ["type": "text", "text": "{item.text}", "lines": 12, "size": 26, "weight": 700, "color": "#73ffffff", "sung": "#ffffff",
                                   "opacity": "=browsing ? (item.current ? 1.0 : 0.7) : abs(item.at) < 1.0 ? mix(1.0, 0.49, abs(item.at)) : max(0.0, 0.62 - 0.13 * abs(item.at))",
                                   "style": ["paddingTop": node["gap"] ?? 9, "paddingBottom": node["gap"] ?? 9]]
        for key in ["size", "weight", "font", "color", "sung", "align", "wrap"] { if let v = node[key] { item[key] = v } }
        var list = node
        for key in ["size", "weight", "font", "color", "sung", "align", "wrap", "gap"] { list[key] = nil }
        list["type"] = "repeat"; list["of"] = "lyrics"; list["browse"] = true; list["item"] = item
        list["from"] = node["from"] ?? "start"
        list["animate"] = node["animate"] ?? ["seconds": 0.5]
        list["anchor"] = node["anchor"] ?? 0.38
        list["ends"] = node["ends"] ?? 0
        return list
    }
}
