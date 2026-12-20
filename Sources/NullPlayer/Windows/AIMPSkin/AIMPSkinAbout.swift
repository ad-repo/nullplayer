import AppKit

/// The loaded skin's own credits: the name, author, description and preview its file carries
/// (`AIMPSkinArchive`), which AIMP 5.40 shows in its skin picker, not in its About box. So the skin's
/// About key stays NullPlayer's About, as AIMP's stays AIMP's, and the author's credits get an entry of
/// their own in the context menu, as a `.wal` skin's About page does (`buildWinampModernHelpMenu`).
struct AIMPSkinAbout: Equatable {
    let name: String
    let author: String
    let about: String
    let preview: Data?

    /// Nil when the skin credits no one: no author and no description (a bare name is no credit).
    init?(name: String, author: String, about: String, preview: Data?) {
        let trimmed = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        (self.name, self.author, self.about, self.preview) = (trimmed(name), trimmed(author), trimmed(about), preview)
        guard !self.author.isEmpty || !self.about.isEmpty else { return nil }
    }

    init?(_ archive: AIMPSkinArchive) {
        self.init(name: archive.name, author: archive.author, about: archive.about, preview: archive.preview)
    }

    /// The alert's body: who made it, then what they wrote about it.
    var text: String {
        [author.isEmpty ? nil : "by \(author)", about.isEmpty ? nil : about].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// "About This Skin…", or nil when the skin credits no one.
    @MainActor static func menuItem(for archive: AIMPSkinArchive) -> NSMenuItem? {
        guard let credits = AIMPSkinAbout(archive) else { return nil }
        return ClosureMenuItem(title: "About This Skin…") { credits.show() }
    }

    /// The previews measured are a few hundred pixels wide; a wider one is scaled down to this.
    private static let previewWidth: CGFloat = 360

    @MainActor private func show() {
        let alert = NSAlert()
        alert.messageText = name.isEmpty ? "About This Skin" : name
        alert.informativeText = text
        if let data = preview, let image = NSImage(data: data), image.size.width > 0 {
            let scale = min(1, Self.previewWidth / image.size.width)
            let view = NSImageView(frame: NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale))
            view.image = image
            view.imageScaling = .scaleProportionallyDown
            alert.accessoryView = view
        }
        alert.runModal()
    }
}
