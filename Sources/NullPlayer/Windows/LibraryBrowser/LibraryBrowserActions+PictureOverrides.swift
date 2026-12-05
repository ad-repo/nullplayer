import AppKit
import NullPlayerCore
import UniformTypeIdentifiers

/// A row whose picture the user can override: an artist (local or a server's), a YouTube channel or
/// a radio station.
struct PictureOverrideSubject {
    /// Its `PictureOverrides` id.
    let id: String
    /// Its name, for prompts and the online search.
    let name: String
    /// What it is, for the menu titles: "Artist", "Channel" or "Station".
    let noun: String
    /// Whether Find … Image Online applies: the search is for artists, which a station is not.
    let searchesOnline: Bool
}

extension LibraryBrowserItem.ItemType {
    /// The row as a picture-override subject; nil for every row that has none, and for a server
    /// artist with no server.
    func pictureOverrideSubject(serverId: String?) -> PictureOverrideSubject? {
        func artist(_ id: String, _ name: String) -> PictureOverrideSubject {
            PictureOverrideSubject(id: id, name: name, noun: "Artist", searchesOnline: true)
        }
        func server(_ source: String, _ artistId: String, _ name: String) -> PictureOverrideSubject? {
            serverId.map { artist("\(source):\($0):\(artistId)", name) }
        }
        switch self {
        case .localArtist(let a): return artist(a.name, a.name)
        case .artist(let a): return server("plex", a.id, a.title)
        case .subsonicArtist(let a): return server("subsonic", a.id, a.name)
        case .jellyfinArtist(let a): return server("jellyfin", a.id, a.name)
        case .embyArtist(let a): return server("emby", a.id, a.name)
        case .youtubeChannel(let channel):
            return PictureOverrideSubject(id: "youtube:\(channel.id)", name: channel.title, noun: "Channel", searchesOnline: true)
        case .radioStation(let station):
            return PictureOverrideSubject(id: "radio:\(station.url.absoluteString)", name: station.name, noun: "Station",
                                          searchesOnline: false)
        default: return nil
        }
    }
}

/// Set … Image…, Find … Image Online and Remove … Image Override, on every row with a
/// `PictureOverrideSubject`.
extension LibraryBrowserActions {

    /// The picture-override items, after a separator; nothing for a row that has none.
    func addPictureOverrideItems(for item: LibraryBrowserItem, to menu: NSMenu) {
        guard let subject = item.type.pictureOverrideSubject(serverId: model.currentSource.serverId) else { return }
        menu.addItem(.separator())
        menu.addItem(menuItem("Set \(subject.noun) Image...") { [unowned self] in choosePicture(subject) })
        if subject.searchesOnline {
            menu.addItem(menuItem("Find \(subject.noun) Image Online") { [unowned self] in findPictureOnline(subject) })
        }
        if PictureOverrides.has(subject.id) {
            menu.addItem(menuItem("Remove \(subject.noun) Image Override") { [unowned self] in setPicture(nil, for: subject.id) })
        }
    }

    private func choosePicture(_ subject: PictureOverrideSubject) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        panel.message = "Select an image for \(subject.name)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), setPicture(data, for: subject.id) else {
            Self.warn("Couldn't Set \(subject.noun) Image", "\(url.lastPathComponent) is not an image NullPlayer can read.")
            return
        }
    }

    private func findPictureOnline(_ subject: PictureOverrideSubject) {
        Task { [weak self] in
            let images = await LibraryArtwork.webArtistImages(artist: subject.name)
            guard !images.isEmpty else {
                Self.warn("No \(subject.noun) Image Found", "No picture of \(subject.name) was found online.")
                return
            }
            guard let data = ArtistImagePicker.choose(from: images, for: subject.name) else { return }
            self?.setPicture(data, for: subject.id)
        }
    }

    /// Set or remove a row's picture and redraw the rows: their art is keyed by it, so the redraw
    /// loads the new picture.
    @discardableResult
    private func setPicture(_ data: Data?, for id: String) -> Bool {
        guard PictureOverrides.set(data, for: id) else { return false }
        model.onChange?(.rows)
        return true
    }
}
