import Foundation

extension Track {
    /// The playing track as a player shows it: over a station, the song the station says it is playing, else the
    /// track as it is. Only for the engine's `currentTrack`: a station's row in a playlist keeps its name.
    var asPlaying: Track {
        guard isRadioOrigin, let text = RadioManager.shared.currentMetadataTitle else { return self }
        let song = Self.radioSong(text)
        return titled(song.title, artist: song.artist)
    }

    /// The artist and title in the one text a station sends, split at the first " - " as AIMP 5.40 does: a second
    /// one is part of the title, and a text without one is all title.
    static func radioSong(_ text: String) -> (title: String, artist: String?) {
        guard let dash = text.range(of: " - ") else { return (text, nil) }
        let artist = text[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
        let title = text[dash.upperBound...].trimmingCharacters(in: .whitespaces)
        return artist.isEmpty || title.isEmpty ? (text, nil) : (title, artist)
    }
}
