import AppKit

/// The loaded skin's own credits: the name, author, description and preview its file carries
/// (`AIMPSkinArchive`), which AIMP 5.40 shows in its skin picker, not in its About box. So the skin's
/// About key stays NullPlayer's About, as AIMP's stays AIMP's, and the author's credits get an entry of
/// their own in the context menu, as a `.wal` skin's About page does (`buildWinampModernHelpMenu`).
enum AIMPSkinAbout {
    /// "About This Skin…", or nil when the skin credits no one: no author and no description (a bare
    /// name is no credit).
    @MainActor static func menuItem(for archive: AIMPSkinArchive) -> NSMenuItem? {
        guard !archive.author.isEmpty || !archive.about.isEmpty else { return nil }
        return ClosureMenuItem(title: "About This Skin…") { show(archive) }
    }

    /// The previews measured are a few hundred pixels wide; a larger one is scaled down to fit this box.
    private static let previewWidth: CGFloat = 360
    private static let previewHeight: CGFloat = 360

    /// The alert's body: who made it, then what they wrote about it.
    private static func text(_ archive: AIMPSkinArchive) -> String {
        [archive.author.isEmpty ? nil : "by \(archive.author)", archive.about.isEmpty ? nil : archive.about]
            .compactMap { $0 }
            .joined(separator: "\n\n")
    }

    @MainActor private static func show(_ archive: AIMPSkinArchive) {
        let alert = NSAlert()
        alert.messageText = archive.name.isEmpty ? "About This Skin" : archive.name
        alert.informativeText = text(archive)
        if let view = previewView(archive.preview) { alert.accessoryView = view }
        alert.runModal()
    }

    /// The preview as a view, or nil when it is not a bitmap within the skin's pixel budget
    /// (`AIMPSkinPolicy.decodedPixels`, checked on the header before any pixel is decoded).
    @MainActor private static func previewView(_ data: Data?) -> NSView? {
        guard let data, let header = try? AIMPSkinBitmap.header(data, name: "preview.bmp"),
              header.width * header.height <= AIMPSkinPolicy.decodedPixels,
              let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, previewWidth / image.size.width, previewHeight / image.size.height)
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale))
        view.image = image
        view.imageScaling = .scaleProportionallyDown
        return view
    }
}
