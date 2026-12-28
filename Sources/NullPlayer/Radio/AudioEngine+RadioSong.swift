import Foundation

extension AudioEngine {
    /// The song the playing radio station names; nil for any other track, and while the station names none.
    var radioSong: String? {
        currentTrack?.isRadioOrigin == true ? RadioManager.shared.currentMetadataTitle : nil
    }

    /// `currentTrack` as a player shows it: over a station, the song the station says it is playing.
    var playingTrack: Track? {
        guard let radioSong else { return currentTrack }
        return currentTrack?.playing(radioSong)
    }
}

extension Track {
    /// This station's track under the song it plays, with no album: a station's is its genre, not the song's album.
    func playing(_ text: String) -> Track {
        let song = Self.radioSong(text)
        return titled(song.title, artist: song.artist, album: nil)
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
