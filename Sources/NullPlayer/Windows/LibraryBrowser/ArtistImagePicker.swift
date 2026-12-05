import AppKit

/// Find Artist Image Online's review step: every same-named Deezer artist's picture as a tile with
/// its album and fan counts. The user clicks the right one and confirms, or cancels; nothing is
/// saved until they confirm.
@MainActor
final class ArtistImagePicker: NSObject {
    private let images: [LibraryArtwork.WebArtistImage]
    private var tiles: [NSButton] = []
    private var selected = 0

    private init(_ images: [LibraryArtwork.WebArtistImage]) {
        self.images = images
    }

    /// The picture the user chose for `artist`, or nil when they cancelled. `noun` names what the
    /// picture is for: "Artist" or "Channel".
    static func choose(from images: [LibraryArtwork.WebArtistImage], for artist: String, noun: String) -> Data? {
        ArtistImagePicker(images).run(artist, noun: noun.lowercased())
    }

    private func run(_ artist: String, noun: String) -> Data? {
        let side: CGFloat = images.count == 1 ? 240 : 128
        let row = NSStackView(views: images.indices.map { tile(at: $0, side: side) })
        row.spacing = 12
        row.alignment = .top
        row.frame.size = row.fittingSize
        updateSelection()

        let alert = NSAlert()
        alert.alertStyle = .informational
        if images.count == 1 {
            alert.messageText = "Use This Picture for \(artist)?"
            alert.informativeText = "Found online. It replaces the \(noun)'s current picture."
        } else {
            alert.messageText = "Choose a Picture for \(artist)"
            alert.informativeText = "\(images.count) artists online are named \(artist). Click the right one; it replaces the \(noun)'s current picture."
        }
        alert.accessoryView = row
        alert.addButton(withTitle: "Use Image")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? images[selected].data : nil
    }

    private func tile(at index: Int, side: CGFloat) -> NSView {
        let image = images[index]
        let button = NSButton(image: NSImage(data: image.data) ?? NSImage(), target: self, action: #selector(select(_:)))
        button.isBordered = false
        button.imageScaling = .scaleProportionallyUpOrDown
        button.wantsLayer = true
        button.layer?.borderWidth = 3
        button.layer?.cornerRadius = 4
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: side),
                                     button.heightAnchor.constraint(equalToConstant: side)])
        tiles.append(button)

        let albums = image.albums == 1 ? "1 album" : "\(image.albums) albums"
        let label = NSTextField(labelWithString: "\(albums) · \(image.fans.formatted()) fans")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        let column = NSStackView(views: [button, label])
        column.orientation = .vertical
        column.spacing = 4
        return column
    }

    @objc private func select(_ sender: NSButton) {
        selected = tiles.firstIndex(of: sender) ?? selected
        updateSelection()
    }

    private func updateSelection() {
        for (index, tile) in tiles.enumerated() {
            tile.layer?.borderColor = (index == selected ? NSColor.controlAccentColor : .clear).cgColor
        }
    }
}
