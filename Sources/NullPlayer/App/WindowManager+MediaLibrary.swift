import AppKit

/// Revealing a track in the media library, for a skin's Go to Artist and Go to Album.
extension WindowManager {
    /// Opens the library, if it isn't open, on a track's artist, or on its album under the artist.
    func showInMediaLibrary(_ track: Track, album: Bool) {
        if !isMediaLibraryVisible { showMediaLibrary() }
        plexBrowserWindowController?.window?.orderFront(nil)
        plexBrowserWindowController?.reveal(track, album: album)
    }
}
