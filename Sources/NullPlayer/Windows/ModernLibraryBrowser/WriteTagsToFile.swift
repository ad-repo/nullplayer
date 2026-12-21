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

    /// One library row's save, rebased when it runs: only the fields the form changed from `loaded` go
    /// onto the library's row as it is then (`TagEditable.withTagFields`), so another save of the same
    /// file, a rating, or a rescan made since the panel opened is not undone in the file or the library.
    struct Edit {
        let url: URL
        /// The file's delta inputs: `now` is the library's tags as they are now, except that a field this edit
        /// cleared is taken as the panel loaded it, so a clear another save already stored still removes the
        /// file's value; `edited` is the row with this edit applied.
        let rebased: () -> (now: [String: String], edited: [String: String])
        /// Stores the edit on the library's row as it is when `update` runs; false when the library did not take it.
        let commit: () -> Bool

        /// `find` and `update` run off the main thread, so they must be thread-safe (`MediaLibrary`'s are).
        /// `update` hands the library's current row to the rebase and stores the result in the same step, so a
        /// change to that row made in between (a rating, say) is never written back over.
        init<Row: TagEditable>(loaded: Row, edited: Row, find: @escaping (URL) -> Row?,
                               update: @escaping (URL, (Row) -> Row) -> Bool) {
            url = edited.url
            // A row removed since the panel opened rebases onto what the panel loaded; `update` then refuses it.
            func rebase(_ now: Row) -> Row { now.withTagFields(of: edited, changedFrom: loaded) }
            let loadedTags = loaded.fileTags, editedTags = edited.fileTags
            let cleared = loadedTags.filter { key, value in !value.isEmpty && editedTags[key, default: ""].isEmpty }
            rebased = { let now = find(edited.url) ?? loaded; return (now.fileTags.merging(cleared) { $1 }, rebase(now).fileTags) }
            commit = { update(edited.url, rebase) }
        }
    }

    /// Saves each edit, then calls `done` on the main thread with whether the library took every
    /// edit and a line per file that could not be written; `saveButton` stays off meanwhile, so a second
    /// click starts no second save. A file that cannot be written is listed in an alert, and the library
    /// row is still saved. The alert says what the library did, so it never claims a save that was refused.
    @MainActor
    static func save(_ edits: [Edit], checkbox: NSButton, saveButton: NSButton, done: @escaping @MainActor () -> Void) {
        FileTags.writeToFile = checkbox.state == .on
        saveButton.isEnabled = false
        run(edits, writeToFile: checkbox.state == .on) { saved, failures in
            done()
            report(saved: saved, failures: failures, count: edits.count)
        }
    }

    /// Every save runs on this one serial queue, so saves commit in the order they were submitted, whichever
    /// panel or file they came from: an older unchecked save cannot take a file lock after a newer one.
    private static let saveQueue = DispatchQueue(label: "WriteTagsToFile.save", qos: .userInitiated)

    /// The save off the main thread. Each edit runs whole under its file's lock (`FileTags.withFileLock`):
    /// rebase, file write (when `writeToFile`), library commit. So two saves of one file reach the file
    /// and the library in the same order, and the later one is rebased onto the earlier one in both.
    /// The file goes first so the commit records its new signature and the watcher's rescan skips it.
    static func run(_ edits: [Edit], writeToFile: Bool, done: @escaping @MainActor (Bool, [String]) -> Void) {
        saveQueue.async {
            var saved = true
            var failures: [String] = []
            for edit in edits {
                FileTags.withFileLock(edit.url) {
                    if writeToFile {
                        let tags = edit.rebased()
                        do { try FileTags.update(edit.url, saved: tags.now, edited: tags.edited) } catch {
                            failures.append("\(edit.url.lastPathComponent): \(error.localizedDescription)")
                        }
                    }
                    saved = edit.commit() && saved
                }
            }
            Task { @MainActor in done(saved, failures) }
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
        // The library refuses a row removed while the editor was open, and loses one its database fails to
        // store. An album save may have had every track refused, so the alert does not claim the others were saved.
        let title = count == 1 ? "Not Saved in the Library" : "Not All Saved in the Library"
        let detail = (count == 1
            ? "The library did not take the edit: it was removed while the editor was open, or the library could not be written."
            : "Tracks removed from the library while the editor was open, or that the library could not write, were not saved.")
            + (failures.isEmpty ? "" : "\n\nThe tags were not written to:\n" + list)
        return (title, detail)
    }
}
