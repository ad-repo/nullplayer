import AppKit

/// A track's cover as pixels, for a skin family that draws album art itself (WMP's two built-in
/// album-art images). One source is chosen by the track: a local file's own artwork
/// (`LocalArtwork`); for a remote track, its server's artwork if it has one, otherwise an http(s)
/// `artworkThumb`. If that source has none or its fetch fails, the result is nil; no other source
/// is tried, but for a local file's online lookup where the caller asks for it. The skin sees the
/// pixels, never a file path, server token or track.
enum TrackArtworkLoader {
    /// `size`: the pixels a server is asked for. 300 suits a small cover; a family drawing the cover
    /// large (Plexamp's full-screen players) asks for more. `online`: for the playing track only, look a local
    /// file's cover up online when it has none (`LocalArtwork.imageOrWeb`).
    static func loadArtwork(for track: Track, size: Int = 300, online: Bool = false) async -> CGImage? {
        if track.url.isFileURL {
            return await (online ? LocalArtwork.imageOrWeb(for: track) : LocalArtwork.image(for: track.url)).flatMap(cgImage)
        }
        let remoteURL: URL?
        if let serverURL = track.serverArtworkURL(size: size) {
            remoteURL = serverURL
        } else if let value = track.artworkThumb, let url = URL(string: value),
                  ["http", "https"].contains(url.scheme?.lowercased()) {
            remoteURL = url
        } else {
            remoteURL = nil
        }
        guard let remoteURL,
              let (data, response) = try? await URLSession.shared.data(from: remoteURL),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = NSImage(data: data) else { return nil }
        return cgImage(from: image)
    }

    private static func cgImage(from image: NSImage) -> CGImage? {
        image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}
