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
    /// records the file as it now is and a rescan does not read it again; then `saveToLibrary`, which
    /// returns false when the library no longer has the row (removed while the editor was open).
    /// A file that cannot be written is listed in an alert, and the library row is still saved.
    /// The alert says what the library did, so it never claims a save that was refused.
    /// `saveButton` stays off while the files are written, so a second click starts no second write.
    @MainActor
    static func save(_ edits: [(url: URL, saved: [String: String], edited: [String: String])],
                     checkbox: NSButton, saveButton: NSButton, saveToLibrary: @escaping @MainActor () -> Bool) {
        FileTags.writeToFile = checkbox.state == .on
        guard checkbox.state == .on else { return report(saved: saveToLibrary(), failures: [], count: edits.count) }
        saveButton.isEnabled = false
        FileTags.write(edits) { failures in
            report(saved: saveToLibrary(), failures: failures, count: edits.count)
        }
    }

    /// Alerts when the library or a file did not take the edit; silent when both did.
    @MainActor
    private static func report(saved: Bool, failures: [String], count: Int) {
        guard let text = alertText(saved: saved, failures: failures, count: count) else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = text.title
        alert.informativeText = text.detail
        alert.runModal()
    }

    /// The alert for a save of `count` items: nil when the library and every file took the edit.
    static func alertText(saved: Bool, failures: [String], count: Int) -> (title: String, detail: String)? {
        guard !failures.isEmpty || !saved else { return nil }
        let list = failures.prefix(5).joined(separator: "\n") + (failures.count > 5 ? "\n…and \(failures.count - 5) more" : "")
        if saved { return ("Tags Not Written to File", "Saved in the library, but not in:\n" + list) }
        // An album save stores the tracks the library still has; it may have none left, so the alert does not
        // claim the others were saved.
        let title = count == 1 ? "Not Saved in the Library" : "Not All Saved in the Library"
        let detail = (count == 1
            ? "It was removed from the library while the editor was open, so the library was not changed."
            : "Tracks removed from the library while the editor was open were not saved; tracks still in the library were.")
            + (failures.isEmpty ? "" : "\n\nThe tags were not written to:\n" + list)
        return (title, detail)
    }
}
