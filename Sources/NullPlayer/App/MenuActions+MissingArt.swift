import AppKit
import UniformTypeIdentifiers

extension MenuActions {
    @objc func useDefaultMissingArt() {
        Task { @MainActor in
            guard await MissingArtPlaceholder.set(nil) else {
                return LibraryBrowserActions.warn("Couldn't Restore the Default CD", "Your image could not be deleted.")
            }
        }
    }

    @objc func chooseMissingArtImage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        panel.message = "Select an image to show for missing album art"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            let data = await Task.detached { try? Data(contentsOf: url) }.value
            guard let data, await MissingArtPlaceholder.set(data) else {
                return LibraryBrowserActions.warn(
                    "Couldn't Set the Missing Album Art Image",
                    "\(url.lastPathComponent) is not an image NullPlayer can read, or could not be saved.")
            }
        }
    }
}
