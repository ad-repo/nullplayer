import AppKit

/// Revealing a track in the media library, for a skin's Go to Artist and Go to Album.
extension WindowManager {
    /// Opens the library, if it isn't open, on a track's artist, or on its album under the artist.
    func showInMediaLibrary(_ track: Track, album: Bool) {
        bringUpMediaLibrary()
        plexBrowserWindowController?.reveal(track, album: album)
    }

    /// The same, on one of a track's several artists.
    func showInMediaLibrary(artist: String, of track: Track) {
        bringUpMediaLibrary()
        plexBrowserWindowController?.reveal(artist: artist, of: track)
    }

    /// The same, on the playlist the queue was loaded from.
    func showInMediaLibrary(_ playlist: QueuePlaylist) {
        bringUpMediaLibrary()
        plexBrowserWindowController?.reveal(playlist)
    }

    private func bringUpMediaLibrary() {
        if !isMediaLibraryVisible { showMediaLibrary() }
        plexBrowserWindowController?.window?.orderFront(nil)
    }
}
