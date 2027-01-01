import Foundation

/// A name in a text that opens its page (skins.md § *Links*).
// ponytail: `{year}` and `{albumYear}`'s year stay plain, as the spec has one without a page: NullPlayer has none of a year's
// albums.
struct PlexampTextLink: Equatable {
    /// Which field it is, as a `glyphs` program's `link` has it (measured in Plexamp 5.1.0-beta.6: 3 and 5 are the years).
    /// `playingFrom`'s number wasn't measured: Plexamp names a playlist only, and playing one there would replace the listener's queue.
    enum Field: UInt32 {
        case title = 1, album = 2, albumYear = 4, artist = 6, playingFrom = 7
        /// One artist of several, and the words between two of them, which are no link.
        case credit = 8, join = 9

        /// A credited artist is the artist's field. Plexamp's number for the second one wasn't measured.
        var number: Int { Int((self == .credit ? .artist : self).rawValue) }
    }

    let field: Field
    /// Its place in the text's words, in UTF-16.
    let range: Range<Int>
    /// Its words, as shown.
    var words = ""

    var action: PlexampAction {
        switch field {
        // `split` makes no link of a join.
        case .artist, .join: return .showArtist
        case .credit: return .showCredit(words)
        case .playingFrom: return .showPlayingFrom
        case .title, .album, .albumYear: return .showAlbum
        }
    }

    /// Private-use characters that stand round a link while its template is filled: one for each field, then the end.
    private static let marks: UInt32 = 0xF0000, end = "\u{F00FF}"

    /// `fields` with the ones that open a page marked; `playingFrom`: whether what the queue plays from has one, as a station hasn't.
    /// `credits`: the artists the track's source lists, if it does; without them `{artist}` is one link, as the spec has it.
    static func marking(_ fields: [String: String], playingFrom: Bool, credits: [String] = []) -> [String: String] {
        func marked(_ words: String?, _ field: Field) -> String {
            guard let words, !words.isEmpty, let mark = Unicode.Scalar(marks + field.rawValue) else { return words ?? "" }
            return String(Character(mark)) + words + end
        }
        var out = fields
        out["title"] = marked(fields["title"], .title)
        if let line = fields["artist"], let names = places(of: credits, in: line) {
            var at = line.startIndex, text = ""
            for name in names {
                text += (at == line.startIndex ? String(line[at..<name.lowerBound]) : marked(String(line[at..<name.lowerBound]), .join)) + marked(String(line[name]), .credit)
                at = name.upperBound
            }
            out["artist"] = text + line[at...]
        } else {
            out["artist"] = marked(fields["artist"], .artist)
        }
        out["album"] = marked(fields["album"], .album)
        if playingFrom { out["playingFrom.title"] = marked(fields["playingFrom.title"], .playingFrom) }
        if let album = fields["album"], !album.isEmpty, let both = fields["albumYear"], both.hasPrefix(album) {
            out["albumYear"] = marked(album, .albumYear) + both.dropFirst(album.count)
        }
        return out
    }

    /// Where each of several artists stands in `line`, in order; nil unless all of them do.
    private static func places(of names: [String], in line: String) -> [Range<String.Index>]? {
        guard names.count > 1 else { return nil }
        var at = line.startIndex, found: [Range<String.Index>] = []
        for name in names {
            guard let place = line.range(of: name, options: .caseInsensitive, range: at..<line.endIndex) else { return nil }
            found.append(place)
            at = place.upperBound
        }
        return found
    }

    /// The artists as one line: `artist` as it is, or for a source that gives it as the first of its `credits` alone, all of them.
    static func line(_ artist: String, credits: [String]) -> String {
        guard credits.count > 1, credits[0] == artist else { return artist }
        return credits.dropLast().joined(separator: ", ") + " & " + credits[credits.count - 1]
    }

    /// The words of a text filled from marked fields, the links in them, and the words between credited artists.
    static func split(_ marked: String) -> (words: String, links: [PlexampTextLink], joins: [Range<Int>]) {
        var words = String.UnicodeScalarView(), links: [PlexampTextLink] = [], joins: [Range<Int>] = [], length = 0
        var open: (field: Field, start: Int)?
        for c in marked.unicodeScalars {
            if c.value > marks, let field = Field(rawValue: c.value - marks) {
                open = (field, length)
            } else if String(c) == end {
                if let open, open.field == .join {
                    joins.append(open.start..<length)
                } else if let open {
                    links.append(.init(field: open.field, range: open.start..<length, words: (String(words) as NSString).substring(from: open.start)))
                }
                open = nil
            } else {
                words.append(c)
                length += c.utf16.count
            }
        }
        // Plexamp drops the spaces at both ends of a text; the marks kept them from the trim of the filled text, so the links move with them.
        let scalars = Array(String(words).unicodeScalars), space = CharacterSet.whitespacesAndNewlines
        let first = scalars.firstIndex { !space.contains($0) } ?? scalars.count
        let last = scalars.lastIndex { !space.contains($0) }.map { $0 + 1 } ?? first
        let lead = scalars[..<first].reduce(0) { $0 + $1.utf16.count }, size = scalars[first..<last].reduce(0) { $0 + $1.utf16.count }
        func kept(_ r: Range<Int>) -> Range<Int>? {
            let start = min(max(r.lowerBound - lead, 0), size), stop = min(max(r.upperBound - lead, 0), size)
            return start < stop ? start..<stop : nil
        }
        let trimmed = links.compactMap { link in kept(link.range).map { PlexampTextLink(field: link.field, range: $0, words: link.words) } }
        return (String(String.UnicodeScalarView(scalars[first..<last])), trimmed, joins.compactMap(kept))
    }
}

extension PlexampNode {
    /// Whether its text has `links`: `true`, or how they look.
    var hasLinks: Bool { properties["links"] as? Bool == true || properties["links"] is [String: Any] }
}

extension PlexampSceneNode {
    /// Which of its links holds each of its words' characters, as a `glyphs` program counts them (by scalar), in one pass.
    func linkOfCharacters() -> [Int?] { places(of: links.map(\.range)) }

    /// The same for any `ranges` of its words.
    func places(of ranges: [Range<Int>]) -> [Int?] {
        guard !ranges.isEmpty else { return [] }
        var at = 0
        return textWords.unicodeScalars.map { scalar in
            defer { at += scalar.utf16.count }
            return ranges.firstIndex { $0.contains(at) }
        }
    }

    /// Gives a `glyphs` program its `link` and `linkHovered` for a character, with the link `linkOfCharacters` found for it.
    func readLink(_ link: Int?, hovered: Int?, _ machine: PlexampMachine) {
        machine.externals["link"] = .int(link.map { links[$0].field.number } ?? 0)
        machine.externals["linkHovered"] = .float(link != nil && link == hovered ? 1 : 0)
    }
}
