import AppKit
import UniformTypeIdentifiers

extension MenuActions {
    @MainActor @objc func useDefaultMissingArt() {
        let change = MissingArtPlaceholder.queue { await MissingArtPlaceholder.set(nil) }
        Task { @MainActor in
            guard await change.value else {
                return LibraryBrowserActions.warn("Couldn't Restore the Default CD", "Your image could not be deleted.")
            }
        }
    }

    @MainActor @objc func chooseMissingArtImage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        panel.message = "Select an image to show for missing album art"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let change = MissingArtPlaceholder.queue {
            let data = await Task.detached { try? Data(contentsOf: url) }.value
            guard let data else { return false }
            return await MissingArtPlaceholder.set(data)
        }
        Task { @MainActor in
            guard await change.value else {
                return LibraryBrowserActions.warn(
                    "Couldn't Set the Missing Album Art Image",
                    "\(url.lastPathComponent) is not an image NullPlayer can read, or could not be saved.")
            }
        }
    }
}
