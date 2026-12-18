import AppKit

/// The Write Tags to File checkbox every library tag panel carries (Edit Tags, Edit Album Tags,
/// movies and episodes), and the one save path they share.
enum WriteTagsToFile {
    static func checkbox() -> NSButton {
        let box = NSButton(checkboxWithTitle: "Write tags to file", target: nil, action: nil)
        box.state = FileTags.writeToFile ? .on : .off
        box.toolTip = "Also save your changes into the file itself, where other apps read them. "
            + "Off, they are saved in NullPlayer's library only."
        return box
    }

    /// With the box ticked, brings each file in line with its edit first, so the library
    /// records the file as it now is and a rescan does not read it again; then `saveToLibrary`.
    /// A file that cannot be written is listed in an alert, and its library row is still saved.
    /// `saveButton` stays off while the files are written, so a second click starts no second write.
    @MainActor
    static func save(_ edits: [(url: URL, saved: [String: String], edited: [String: String])],
                     checkbox: NSButton, saveButton: NSButton, saveToLibrary: @escaping @MainActor () -> Void) {
        FileTags.writeToFile = checkbox.state == .on
        guard checkbox.state == .on else { return saveToLibrary() }
        saveButton.isEnabled = false
        FileTags.write(edits) { failures in
            saveToLibrary()
            guard !failures.isEmpty else { return }
            let alert = NSAlert()
            alert.messageText = "Tags Not Written to File"
            alert.informativeText = "Saved in the library, but not in:\n" + failures.prefix(5).joined(separator: "\n")
                + (failures.count > 5 ? "\n…and \(failures.count - 5) more" : "")
            alert.alertStyle = .warning
            alert.runModal()
        }
    }
}
