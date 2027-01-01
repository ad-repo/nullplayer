import Foundation

/// A name in a text that opens its page (skins.md § *Links*).
// ponytail: `{year}` and `{albumYear}`'s year stay plain, as the spec has one without a page: NullPlayer has none of a year's
// albums. `{artist}` is one link, as from a host without credits, so `joinOpacity`'s words between artists never come up.
struct PlexampTextLink: Equatable {
    /// Which field it is, as a `glyphs` program's `link` has it (measured in Plexamp 5.1.0-beta.6: 3 and 5 are the years).
    /// `playingFrom`'s number wasn't measured: Plexamp names a playlist only, and playing one there would replace the listener's queue.
    enum Field: UInt32 {
        case title = 1, album = 2, albumYear = 4, artist = 6, playingFrom = 7

        var action: PlexampAction {
            switch self {
            case .artist: return .showArtist
            case .playingFrom: return .showPlayingFrom
            case .title, .album, .albumYear: return .showAlbum
            }
        }
    }

    let field: Field
    /// Its place in the text's words, in UTF-16.
    let range: Range<Int>

    /// Private-use characters that stand round a link while its template is filled: one for each field, then the end.
    private static let marks: UInt32 = 0xF0000, end = "\u{F00FF}"

    /// `fields` with the ones that open a page marked; `playingFrom`: whether what the queue plays from has one, as a station hasn't.
    static func marking(_ fields: [String: String], playingFrom: Bool) -> [String: String] {
        func marked(_ words: String?, _ field: Field) -> String {
            guard let words, !words.isEmpty, let mark = Unicode.Scalar(marks + field.rawValue) else { return words ?? "" }
            return String(Character(mark)) + words + end
        }
        var out = fields
        out["title"] = marked(fields["title"], .title)
        out["artist"] = marked(fields["artist"], .artist)
        out["album"] = marked(fields["album"], .album)
        if playingFrom { out["playingFrom.title"] = marked(fields["playingFrom.title"], .playingFrom) }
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
        return (String(words), links)
    }
}

extension PlexampNode {
    /// Whether its text has `links`: `true`, or how they look.
    var hasLinks: Bool { properties["links"] as? Bool == true || properties["links"] is [String: Any] }
}

extension PlexampSceneNode {
    /// Which of its links holds its words' character `i`, as a `glyphs` program counts them.
    func link(ofCharacter i: Int) -> Int? {
        guard !links.isEmpty else { return nil }
        let at = textWords.unicodeScalars.prefix(i).reduce(0) { $0 + $1.utf16.count }
        return links.firstIndex { $0.range.contains(at) }
    }

    /// Gives a `glyphs` program its `link` and `linkHovered` for character `i`.
    func readLink(_ i: Int, hovered: Int?, _ machine: PlexampMachine) {
        let link = link(ofCharacter: i)
        machine.externals["link"] = .int(link.map { Int(links[$0].field.rawValue) } ?? 0)
        machine.externals["linkHovered"] = .float(link != nil && link == hovered ? 1 : 0)
    }
}
