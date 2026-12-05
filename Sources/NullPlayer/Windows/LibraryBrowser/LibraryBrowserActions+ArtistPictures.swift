import AppKit
import NullPlayerCore
import UniformTypeIdentifiers

extension LibraryBrowserItem.ItemType {
    /// The artist a row is: their `ArtistPictures` id (a local artist by name, a server's by server
    /// and artist id) and the name to search for online. Nil for every other row, and for a server
    /// row with no server.
    func artistPictureSubject(serverId: String?) -> (id: String, name: String)? {
        func server(_ source: String, _ artistId: String, _ name: String) -> (id: String, name: String)? {
            serverId.map { ("\(source):\($0):\(artistId)", name) }
        }
        switch self {
        case .localArtist(let artist): return (artist.name, artist.name)
        case .artist(let artist): return server("plex", artist.id, artist.title)
        case .subsonicArtist(let artist): return server("subsonic", artist.id, artist.name)
        case .jellyfinArtist(let artist): return server("jellyfin", artist.id, artist.name)
        case .embyArtist(let artist): return server("emby", artist.id, artist.name)
        default: return nil
        }
    }
}

/// Set Artist Image…, Find Artist Image Online and Remove Artist Image Override, on local and server artist
/// rows alike.
extension LibraryBrowserActions {

    /// The artist picture items, after a separator, for an artist row; nothing for any other row.
    func addArtistPictureItems(for item: LibraryBrowserItem, to menu: NSMenu) {
        guard let subject = item.type.artistPictureSubject(serverId: model.currentSource.serverId) else { return }
        menu.addItem(.separator())
        menu.addItem(menuItem("Set Artist Image...") { [unowned self] in chooseArtistImage(subject) })
        menu.addItem(menuItem("Find Artist Image Online") { [unowned self] in findArtistImageOnline(subject) })
        if ArtistPictures.has(subject.id) {
            menu.addItem(menuItem("Remove Artist Image Override") { [unowned self] in setArtistImage(nil, for: subject.id) })
        }
    }

    private func chooseArtistImage(_ subject: (id: String, name: String)) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        panel.message = "Select an image for \(subject.name)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), setArtistImage(data, for: subject.id) else {
            Self.warn("Couldn't Set Artist Image", "\(url.lastPathComponent) is not an image NullPlayer can read.")
            return
        }
    }

    private func findArtistImageOnline(_ subject: (id: String, name: String)) {
        Task { [weak self] in
            let images = await LibraryArtwork.webArtistImages(artist: subject.name)
            guard !images.isEmpty else {
                Self.warn("No Artist Image Found", "No picture of \(subject.name) was found online.")
                return
            }
            guard let data = ArtistImagePicker.choose(from: images, for: subject.name) else { return }
            self?.setArtistImage(data, for: subject.id)
        }
    }

    /// Set or remove an artist's picture and redraw the rows: their art is keyed by it, so the
    /// redraw loads the new picture.
    @discardableResult
    private func setArtistImage(_ data: Data?, for id: String) -> Bool {
        guard ArtistPictures.set(data, for: id) else { return false }
        model.onChange?(.rows)
        return true
    }
}
