import Foundation

/// A track's lyrics: timed lines (LRC) or plain text, where every `time` is nil.
struct Lyrics: Equatable {
    /// One Enhanced LRC word stamp (`<mm:ss.xx>`): the word starts at `time`.
    struct Word: Equatable {
        let time: TimeInterval
        let text: String
    }

    struct Line: Equatable {
        let time: TimeInterval?
        let text: String
        /// The line's words with their stamps, when the source had Enhanced LRC word stamps.
        var words: [Word] = []

        /// The last word started at `time`; nil before the first.
        func wordIndex(at time: TimeInterval) -> Int? {
            words.lastIndex { $0.time <= time }
        }
    }

    let lines: [Line]

    var isSynced: Bool { lines.first?.time != nil }

    /// Reads LRC (`[mm:ss.xx]` stamps, several on one line, `[offset:±ms]`, Enhanced LRC word
    /// stamps) and treats text with no line stamp at all as plain lyrics.
    static func parse(_ text: String) -> Lyrics {
        var offset: TimeInterval = 0
        var timed: [Line] = []
        var plain: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var stamps: [TimeInterval] = []
            var isHeader = false
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = timestamp(tag) {
                    stamps.append(time)
                } else if tag.contains(":"), tag.first?.isLetter == true {
                    // A header tag ([ar:], [ti:], [offset:], …): the line carries no lyric.
                    isHeader = true
                    let parts = tag.split(separator: ":", maxSplits: 1)
                    if parts[0].lowercased() == "offset", parts.count == 2,
                       let ms = Double(parts[1].trimmingCharacters(in: .whitespaces)) {
                        offset = ms / 1000
                    }
                } else { break }
                rest = rest[rest.index(after: close)...]
            }
            if stamps.isEmpty {
                if !isHeader { plain.append(String(rest)) }
                continue
            }
            let (lineText, words) = splitWords(rest)
            for stamp in stamps { timed.append(Line(time: stamp, text: lineText, words: words)) }
        }
        if timed.isEmpty {
            // Plain lyrics keep their stanza breaks, but not the blank lines around them.
            let first = plain.firstIndex { !$0.isEmpty } ?? plain.endIndex
            let last = plain.lastIndex { !$0.isEmpty } ?? -1
            return Lyrics(lines: first <= last ? plain[first...last].map { Line(time: nil, text: $0) } : [])
        }
        // A positive [offset:] shows the lyrics that many milliseconds sooner.
        let sorted = timed.enumerated().sorted { ($0.element.time!, $0.offset) < ($1.element.time!, $1.offset) }.map(\.element)
        return Lyrics(lines: sorted).shifted(by: -offset)
    }

    /// The line playing at `time`: the last line started by then. Nil before the first line and
    /// for plain lyrics.
    func lineIndex(at time: TimeInterval) -> Int? {
        guard isSynced else { return nil }
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time! <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// Every stamp moved by `delta`, none below zero.
    func shifted(by delta: TimeInterval) -> Lyrics {
        guard delta != 0 else { return self }
        return Lyrics(lines: lines.map { line in
            Line(time: line.time.map { max(0, $0 + delta) }, text: line.text,
                 words: line.words.map { Word(time: max(0, $0.time + delta), text: $0.text) })
        })
    }

    /// The lines from `start` up to `end`, timed from `start`: one cue track's share of lyrics
    /// timed against its whole source file. Plain lyrics come back whole.
    func clipped(from start: TimeInterval, to end: TimeInterval?) -> Lyrics {
        guard isSynced else { return self }
        let kept = lines.filter { $0.time! >= start && $0.time! < (end ?? .infinity) }
        return Lyrics(lines: kept).shifted(by: -start)
    }

    /// The lyrics written back as LRC, word stamps included; plain lyrics as plain text.
    var lrcText: String {
        lines.map { line in
            guard let time = line.time else { return line.text }
            let body = line.words.isEmpty ? line.text
                : line.words.map { "<\(Self.format($0.time))>\($0.text)" }.joined()
            return "[\(Self.format(time))]\(body)"
        }.joined(separator: "\n") + "\n"
    }

    // MARK: - Parsing helpers

    /// `mm:ss`, `mm:ss.xx` or `mm:ss:xx` in seconds; nil for anything else.
    private static func timestamp(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isNumber || $0 == "." } }),
              let minutes = Double(parts[0]),
              let seconds = Double(parts.count == 3 ? "\(parts[1]).\(parts[2])" : String(parts[1]))
        else { return nil }
        return minutes * 60 + seconds
    }

    /// The line's text without its `<mm:ss.xx>` word stamps, and the words they start. With
    /// words, the text is exactly the words joined, so a word's place in it is the sum before it.
    private static func splitWords(_ text: Substring) -> (String, [Word]) {
        var words: [Word] = []
        var lead = Substring("")
        var start: TimeInterval?
        var rest = text
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">"),
              let time = timestamp(rest[rest.index(after: open)..<close]) {
            if let start { words.append(Word(time: start, text: String(rest[..<open]))) } else { lead = rest[..<open] }
            start = time
            rest = rest[rest.index(after: close)...]
        }
        guard let start else { return (text.trimmingCharacters(in: .whitespaces), []) }
        words.append(Word(time: start, text: String(rest)))
        words[0] = Word(time: words[0].time, text: String((lead + words[0].text).drop { $0.isWhitespace }))
        let last = words.count - 1
        words[last] = Word(time: words[last].time,
                           text: words[last].text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression))
        words.removeAll { $0.text.isEmpty }
        return (words.map(\.text).joined(), words)
    }

    private static func format(_ time: TimeInterval) -> String {
        let hundredths = Int((time * 100).rounded())
        return String(format: "%02d:%02d.%02d", hundredths / 6000, hundredths / 100 % 60, hundredths % 100)
    }
}
