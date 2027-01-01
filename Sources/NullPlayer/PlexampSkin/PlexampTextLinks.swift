import Foundation

/// A name in a text that opens its page (skins.md § *Links*).
// ponytail: `{year}` and `{albumYear}`'s year stay plain, as the spec has one without a page: NullPlayer has none of a year's
// albums. `{artist}` is one link, as from a host without credits, so `joinOpacity`'s words between artists never come up.
struct PlexampTextLink: Equatable {
    /// Which field it is, as a `glyphs` program's `link` has it (measured in Plexamp 5.1.0-beta.6: 3 and 5 are the years).
    enum Field: UInt32 {
        case title = 1, album = 2, albumYear = 4, artist = 6

        var action: PlexampAction { self == .artist ? .showArtist : .showAlbum }
    }

    let field: Field
    /// Its place in the text's words, in UTF-16.
    let range: Range<Int>

    /// Private-use characters that stand round a link while its template is filled: one for each field, then the end.
    private static let marks: UInt32 = 0xF0000, end = "\u{F00FF}"

    /// `fields` with the ones that open a page marked.
    static func marking(_ fields: [String: String]) -> [String: String] {
        func marked(_ words: String?, _ field: Field) -> String {
            guard let words, !words.isEmpty, let mark = Unicode.Scalar(marks + field.rawValue) else { return words ?? "" }
            return String(Character(mark)) + words + end
        }
        var out = fields
        out["title"] = marked(fields["title"], .title)
        out["artist"] = marked(fields["artist"], .artist)
        out["album"] = marked(fields["album"], .album)
        if let album = fields["album"], !album.isEmpty, let both = fields["albumYear"], both.hasPrefix(album) {
            out["albumYear"] = marked(album, .albumYear) + both.dropFirst(album.count)
        }
        return out
    }

    /// The words of a text filled from marked fields, and the links in them.
    static func split(_ marked: String) -> (words: String, links: [PlexampTextLink]) {
        var words = String.UnicodeScalarView(), links: [PlexampTextLink] = [], length = 0
        var open: (field: Field, start: Int)?
        for c in marked.unicodeScalars {
            if c.value > marks, let field = Field(rawValue: c.value - marks) {
                open = (field, length)
            } else if String(c) == end {
                if let open { links.append(.init(field: open.field, range: open.start..<length)) }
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
        let lead = scalars[..<first].reduce(0) { $0 + $1.utf16.count }, kept = scalars[first..<last].reduce(0) { $0 + $1.utf16.count }
        let trimmed = links.compactMap { link -> PlexampTextLink? in
            let start = min(max(link.range.lowerBound - lead, 0), kept), end = min(max(link.range.upperBound - lead, 0), kept)
            return start < end ? PlexampTextLink(field: link.field, range: start..<end) : nil
        }
        return (String(String.UnicodeScalarView(scalars[first..<last])), trimmed)
    }
}

extension PlexampNode {
    /// Whether its text has `links`: `true`, or how they look.
    var hasLinks: Bool { properties["links"] as? Bool == true || properties["links"] is [String: Any] }
}

extension PlexampSceneNode {
    /// Which of its links holds each of its words' characters, as a `glyphs` program counts them (by scalar), in one pass.
    func linkOfCharacters() -> [Int?] {
        guard !links.isEmpty else { return [] }
        var at = 0
        return textWords.unicodeScalars.map { scalar in
            defer { at += scalar.utf16.count }
            return links.firstIndex { $0.range.contains(at) }
        }
    }

    /// Gives a `glyphs` program its `link` and `linkHovered` for a character, with the link `linkOfCharacters` found for it.
    func readLink(_ link: Int?, hovered: Int?, _ machine: PlexampMachine) {
        machine.externals["link"] = .int(link.map { Int(links[$0].field.rawValue) } ?? 0)
        machine.externals["linkHovered"] = .float(link != nil && link == hovered ? 1 : 0)
    }
}
