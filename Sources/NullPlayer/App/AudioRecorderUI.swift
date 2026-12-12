import AppKit

/// What the user sees of `AudioRecorder`: its settings menu, and what came of a recording (an alert,
/// or the tag dialog with its Add to Library checkbox).
@MainActor
enum AudioRecorderUI {
    private static let addToLibraryKey = "recording.addToLibrary"

    /// Shows what came of a press of Record (`AudioRecorder.toggle(gain:report:)`'s `report`).
    static func present(_ event: AudioRecorder.Event) {
        switch event {
        case .notStarted(let reason): alert("Recording Not Started", reason)
        case .keptAsCAF(let caf):
            alert("Recording Kept as CAF", "It could not be encoded (is ffmpeg installed?), so it is still at \(caf.path).")
        case .failed(let caf, let status):
            alert("Recording Incomplete", "Writing failed (Core Audio error \(status)), so it stopped early. What was written is still at \(caf.path).")
        case .encoded(let file):
            // The checkbox's setting is kept when the tags are saved, and a ticked file joins the library.
            let addToLibrary = NSButton(checkboxWithTitle: "Add to Library", target: nil, action: nil)
            addToLibrary.state = UserDefaults.standard.bool(forKey: addToLibraryKey) ? .on : .off
            RipTagsPanel(file: file, jobID: "recording", accessory: addToLibrary) { saved in
                let adds = addToLibrary.state == .on
                UserDefaults.standard.set(adds, forKey: addToLibraryKey)
                if adds { MediaLibrary.shared.addTracks(urls: [saved]) }
            }.show()
        }
    }

    private static func alert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    /// Recording ▸: the file type, the effects and their strength, and the folder, each set
    /// before a recording.
    static func settingsMenuItem() -> NSMenuItem {
        let submenu = NSMenu()
        let format = RecordingFormat.saved
        let types = NSMenu()
        for codec in RecordingFormat.Codec.allCases {
            let item = ClosureMenuItem(title: codec.title) { RecordingFormat.saved = RecordingFormat(codec: codec, kbps: format.kbps) }
            item.state = codec == format.codec ? .on : .off
            types.addItem(item)
        }
        submenu.addItem(submenuItem("File Type", types))
        // A lossless type has no bitrate: the item stays, greyed out, with no submenu.
        let bitrates = NSMenu()
        for kbps in format.codec.bitrates {
            let item = ClosureMenuItem(title: "\(kbps) kbps") { RecordingFormat.saved = RecordingFormat(codec: format.codec, kbps: kbps) }
            item.state = kbps == format.kbps ? .on : .off
            bitrates.addItem(item)
        }
        submenu.addItem(format.kbps == nil ? NSMenuItem(title: "Bitrate", action: nil, keyEquivalent: "")
                                           : submenuItem("Bitrate", bitrates))
        submenu.addItem(.separator())
        let effects = RecordingEffects.saved
        let cassette = levelsMenu(effects.cassette) { level in RecordingEffects.update { $0.cassette = level } }
        cassette.addItem(.separator())
        let hiss = ClosureMenuItem(title: "Tape Hiss") { RecordingEffects.update { $0.tapeHiss.toggle() } }
        hiss.state = effects.tapeHiss ? .on : .off
        let wobble = ClosureMenuItem(title: "Wow & Flutter") { RecordingEffects.update { $0.wowAndFlutter.toggle() } }
        wobble.state = effects.wowAndFlutter ? .on : .off
        cassette.addItem(hiss)
        cassette.addItem(wobble)
        submenu.addItem(submenuItem("Cassette Effect", cassette))
        submenu.addItem(submenuItem("Remove Hiss", levelsMenu(effects.removeHiss) { level in
            RecordingEffects.update { $0.removeHiss = level }
        }))
        submenu.addItem(.separator())
        submenu.addItem(ClosureMenuItem(title: "Save To: \(AudioRecorder.folder.lastPathComponent)…") { chooseFolder() })
        return submenuItem("Recording", submenu)
    }

    private static func levelsMenu(_ current: RecordingEffects.Level,
                                   choose: @escaping @MainActor (RecordingEffects.Level) -> Void) -> NSMenu {
        let menu = NSMenu()
        for level in RecordingEffects.Level.allCases {
            let item = ClosureMenuItem(title: level.title) { choose(level) }
            item.state = level == current ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private static func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Save Recordings To"
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = AudioRecorder.folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        AudioRecorder.folder = url
    }
}
