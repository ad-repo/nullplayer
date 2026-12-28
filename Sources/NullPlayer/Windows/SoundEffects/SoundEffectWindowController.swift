import AppKit

/// One sound effect's own window (#1167), opened from Playback ▸ Effects ▸ DSP: its switch, its
/// presets, and a row per setting — label, typed value, stepper, slider — over the whole range rather
/// than the menu's old fixed steps. A plain macOS window in every skin family, like a DAW's plug-in
/// panel: it is not skinned and not in the docked window stack, so Compact Mode, the Mini Player and
/// skin switches leave it alone. Everything it changes goes through `SoundEffectsController`, and
/// it re-reads that on `.soundEffectsDidChange`, so a skin's knob or the menu moves its controls too.
final class SoundEffectWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    private static var controllers: [SoundEffect: SoundEffectWindowController] = [:]

    /// The windows open now.
    static var openWindows: [NSWindow] { controllers.values.filter(\.isOpen).compactMap(\.window) }

    /// The windows open now and where, by `SoundEffect.rawValue`: what Save State on Quit keeps.
    static var savedFrames: [String: String] {
        var frames: [String: String] = [:]
        for (effect, controller) in controllers where controller.isOpen {
            if let window = controller.window { frames[effect.rawValue] = NSStringFromRect(window.frame) }
        }
        return frames
    }

    /// Reopens the windows `savedFrames` recorded, in a fixed order.
    static func restore(_ frames: [String: String]) {
        for (name, frame) in frames.sorted(by: { $0.key < $1.key }) {
            guard let effect = SoundEffect(rawValue: name) else { continue }
            show(effect, at: NSRectFromString(frame))
        }
    }

    /// Opens `effect`'s window, at `frame`'s origin when it is restored there and that is on a screen.
    static func show(_ effect: SoundEffect, at frame: NSRect? = nil) {
        let controller = controllers[effect] ?? SoundEffectWindowController(effect: effect)
        controllers[effect] = controller
        if let frame, let window = controller.window,
           NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
            window.setFrameOrigin(frame.origin)
        }
        if !controller.isOpen { controller.observeModel() }
        controller.isOpen = true
        controller.refresh()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        // No value field is focused on open: a click puts the cursor where the user wants it.
        controller.window?.makeFirstResponder(nil)
    }

    private struct Row {
        let parameter: SoundEffectParameter
        let field: NSTextField
        let stepper: NSStepper
        let slider: NSSlider
    }

    private let effect: SoundEffect
    private var effects: SoundEffectsController { WindowManager.shared.audioEngine.soundEffectsController }
    /// Open until its close button: a hidden app's windows are not visible, but still open.
    private var isOpen = false
    private var rows: [Row] = []
    /// The text each value field last showed, by parameter id: a field whose text still matches is
    /// the window's to update, focused or not; one that differs holds typing not yet entered.
    private var shownText: [String: String] = [:]
    private let onButton = NSButton(checkboxWithTitle: "On", target: nil, action: nil)
    private let presetPopup = NSPopUpButton()
    private let saveButton = NSButton(title: "Save…", target: nil, action: nil)
    private let deleteButton = NSButton(title: "Delete", target: nil, action: nil)
    private var roomPopup: NSPopUpButton?
    /// The user's preset last picked or saved here, by name: which one Delete means when two saved
    /// presets hold the same values. `userPresetNow` still checks the values are the preset's.
    private var selectedPreset: String?
    private let castingNote = NSTextField(labelWithString: "Not available while casting")

    private init(effect: SoundEffect) {
        self.effect = effect
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = effect.title
        window.isReleasedWhenClosed = false
        window.setAccessibilityIdentifier("SoundEffectWindow.\(effect.rawValue)")
        super.init(window: window)
        window.delegate = self
        buildContent()
        window.center()
        // Four windows opened in a row step down and across instead of stacking exactly.
        let offset = CGFloat(SoundEffect.allCases.firstIndex(of: effect) ?? 0) * 24
        window.setFrameOrigin(NSPoint(x: window.frame.minX + offset, y: window.frame.minY - offset))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// What the window re-reads on: the model, and a cast starting or ending.
    private static let modelNotifications = [Notification.Name.soundEffectsDidChange, CastManager.sessionDidChangeNotification,
                                             CastManager.playbackStateDidChangeNotification]

    /// Re-reads the model only while open: a closed window is not refreshed on every save or drag.
    private func observeModel() {
        for name in Self.modelNotifications {
            NotificationCenter.default.addObserver(self, selector: #selector(modelDidChange), name: name, object: nil)
        }
    }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil) // enters a value still being typed
        isOpen = false
        // Only its own: `removeObserver(self)` would also drop any NSWindowController registered.
        for name in Self.modelNotifications {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
    }

    // MARK: - Content

    private func buildContent() {
        guard let window else { return }
        onButton.target = self
        onButton.action = #selector(onToggled)
        presetPopup.target = self
        presetPopup.action = #selector(presetPicked)
        saveButton.target = self
        saveButton.action = #selector(savePreset)
        deleteButton.target = self
        deleteButton.action = #selector(deletePreset)
        identify(onButton, "on")
        identify(presetPopup, "preset")
        identify(saveButton, "savePreset")
        identify(deleteButton, "deletePreset")
        castingNote.textColor = .secondaryLabelColor

        let header = NSStackView(views: [onButton, presetPopup, saveButton, deleteButton])
        header.spacing = 8
        presetPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true

        var gridRows: [[NSView]] = []
        for parameter in effect.parameters {
            let row = makeRow(parameter)
            rows.append(row)
            gridRows.append([label(parameter.title), row.field, label(parameter.unit), row.stepper, row.slider])
        }
        if effect == .reverb {
            let popup = NSPopUpButton()
            popup.addItems(withTitles: ReverbRoom.allCases.map(\.title))
            popup.target = self
            popup.action = #selector(roomPicked)
            identify(popup, "room")
            roomPopup = popup
            gridRows.append([label("Room"), popup, NSGridCell.emptyContentView, NSGridCell.emptyContentView,
                             NSGridCell.emptyContentView])
        }
        let grid = NSGridView(views: gridRows)
        grid.rowSpacing = 10
        grid.columnSpacing = 6
        grid.column(at: 0).xPlacement = .trailing
        if roomPopup != nil { // the room's popup spans the value, stepper and slider columns
            grid.mergeCells(inHorizontalRange: NSRange(location: 1, length: grid.numberOfColumns - 1),
                            verticalRange: NSRange(location: grid.numberOfRows - 1, length: 1))
        }
        for index in 0..<grid.numberOfRows { grid.row(at: index).yPlacement = .center }

        let separator = NSBox()
        separator.boxType = .separator
        let stack = NSStackView(views: [header, separator, grid, castingNote])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The margins are the container's: a leading-aligned stack leaves its own right inset out
        // of its fitting width, and the sliders ran off the window's edge.
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            separator.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        window.contentView = content
        castingNote.isHidden = true
        fitWindow()
    }

    /// The window to its content, its top-left corner kept: the casting note comes and goes.
    private func fitWindow() {
        guard let window, let content = window.contentView else { return }
        let size = content.fittingSize
        guard size != window.contentLayoutRect.size else { return }
        let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setContentSize(size)
        window.setFrameTopLeftPoint(topLeft)
    }

    private func makeRow(_ parameter: SoundEffectParameter) -> Row {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = parameter.fractionDigits
        formatter.maximumFractionDigits = parameter.fractionDigits
        formatter.isLenient = true
        let field = NSTextField()
        field.formatter = formatter
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: 64).isActive = true
        field.target = self
        field.action = #selector(typed(_:))
        field.delegate = self // leaving the field enters its value too: the action is Return's alone
        field.isAutomaticTextCompletionEnabled = false // a number has no words to complete

        let stepper = NSStepper()
        stepper.minValue = parameter.range.lowerBound
        stepper.maxValue = parameter.range.upperBound
        stepper.increment = parameter.step
        stepper.valueWraps = false
        stepper.autorepeat = true
        stepper.target = self
        stepper.action = #selector(stepped(_:))

        let slider = NSSlider(value: 0, minValue: parameter.sliderRange.lowerBound,
                              maxValue: parameter.sliderRange.upperBound, target: self, action: #selector(slid(_:)))
        slider.isContinuous = true
        slider.widthAnchor.constraint(equalToConstant: 200).isActive = true

        for (control, part) in [(field as NSControl, "field"), (stepper, "stepper"), (slider, "slider")] {
            identify(control, "\(parameter.id).\(part)")
        }
        field.setAccessibilityLabel(parameter.title)
        slider.setAccessibilityLabel(parameter.title)
        stepper.setAccessibilityLabel(parameter.title)
        return Row(parameter: parameter, field: field, stepper: stepper, slider: slider)
    }

    private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private func identify(_ view: NSView, _ part: String) {
        view.setAccessibilityIdentifier("SoundEffectWindow.\(effect.rawValue).\(part)")
    }

    // MARK: - Reading the model

    @objc private func modelDidChange() { refresh() }

    private func refresh() {
        let settings = effects.settings
        onButton.state = settings.on.contains(effect) ? .on : .off
        for row in rows {
            let value = row.parameter.value(in: settings)
            let text = row.field.formatter?.string(for: value as NSNumber) ?? ""
            if let editor = row.field.currentEditor(), editor.string != shownText[row.parameter.id] {
                // Typed but not entered: the user's text stays under the cursor.
            } else {
                row.field.abortEditing() // nothing typed to lose; a focused field would show stale text
                row.field.objectValue = value as NSNumber
                shownText[row.parameter.id] = text
            }
            row.stepper.doubleValue = value
            row.slider.doubleValue = row.parameter.sliderPosition(value)
        }
        roomPopup?.selectItem(at: ReverbRoom.allCases.firstIndex(of: settings.reverbRoom) ?? 0)
        rebuildPresetPopup()

        let casting = isCasting
        var controls: [NSControl] = [onButton, presetPopup, saveButton]
        controls += rows.flatMap { [$0.field, $0.stepper, $0.slider] as [NSControl] }
        if let roomPopup { controls.append(roomPopup) }
        for control in controls { control.isEnabled = !casting }
        deleteButton.isEnabled = !casting && userPresetNow() != nil
        if castingNote.isHidden == casting {
            castingNote.isHidden = !casting
            fitWindow()
        }
    }

    private var isCasting: Bool { WindowManager.shared.audioEngine.soundEffectsUnavailable }

    /// The preset the popup shows as chosen: the one last picked or saved, while the values still match
    /// it (found by name, so a preset whose values equal another's keeps its own name), else the first
    /// that matches. Nil while the values are custom.
    private func shownPreset() -> SoundEffectPreset? {
        if let selectedPreset,
           let preset = effects.presetStore.presets(for: effect).first(where: { $0.name == selectedPreset }),
           effects.settings.matches(effect, preset.settings) { return preset }
        return effects.currentPreset(of: effect)
    }

    /// The user's preset the popup shows: the only preset Delete may remove.
    private func userPresetNow() -> SoundEffectPreset? {
        guard let preset = shownPreset(), effects.presetStore.isUserPreset(preset.name, of: effect) else { return nil }
        return preset
    }

    /// The built-in presets, a line, the user's own; "Custom" on top while the values match none.
    /// The one shown is `shownPreset`.
    private func rebuildPresetPopup() {
        let menu = NSMenu()
        let shown = shownPreset()
        if shown == nil { menu.addItem(withTitle: "Custom", action: nil, keyEquivalent: "") }
        for preset in effect.factoryPresets { menu.addItem(presetItem(preset.name)) }
        let user = effects.presetStore.presets(for: effect).dropFirst(effect.factoryPresets.count)
        if !user.isEmpty {
            menu.addItem(.separator())
            for preset in user { menu.addItem(presetItem(preset.name)) }
        }
        presetPopup.menu = menu
        if let shown, let item = menu.items.first(where: { $0.representedObject as? String == shown.name }) {
            presetPopup.select(item)
        } else {
            presetPopup.selectItem(at: 0)
        }
    }

    private func presetItem(_ name: String) -> NSMenuItem {
        let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        item.representedObject = name
        return item
    }

    // MARK: - Writing it

    @objc private func onToggled() { effects.setOn(effect, onButton.state == .on) }

    @objc private func slid(_ sender: NSSlider) {
        guard let row = rows.first(where: { $0.slider === sender }) else { return }
        set(row, row.parameter.value(atSliderPosition: sender.doubleValue), dragging: true)
    }

    @objc private func stepped(_ sender: NSStepper) {
        guard let row = rows.first(where: { $0.stepper === sender }) else { return }
        set(row, sender.doubleValue, dragging: false)
    }

    @objc private func typed(_ sender: NSTextField) {
        guard let row = rows.first(where: { $0.field === sender }) else { return }
        // A cast that started while the user typed stops the write, as it greys the field.
        guard !isCasting, let number = sender.objectValue as? NSNumber else { refresh(); return }
        // Entered: the edit ends, and the refresh shows the value as set, clamped to its range.
        sender.abortEditing()
        set(row, number.doubleValue, dragging: false)
    }

    /// Tab, a click elsewhere or the window closing enters what was typed, as Return does. Text the user
    /// did not change is left alone: it is rounded, and writing it back would reshape the effect.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField,
              let row = rows.first(where: { $0.field === field }),
              field.stringValue != shownText[row.parameter.id] else { return }
        typed(field)
    }

    /// A slider drag saves once it settles; a click or an entered value saves at once, as the guide says.
    private func set(_ row: Row, _ value: Double, dragging: Bool) {
        let parameter = row.parameter
        let change: (inout SoundEffectSettings) -> Void = { parameter.set(value, in: &$0) }
        if dragging { effects.adjust(change) } else { effects.update(change) }
        refresh()
    }

    @objc private func roomPicked() {
        guard let index = roomPopup?.indexOfSelectedItem, ReverbRoom.allCases.indices.contains(index) else { return }
        effects.update { $0.reverbRoom = ReverbRoom.allCases[index] }
    }

    @objc private func presetPicked() {
        guard let name = presetPopup.selectedItem?.representedObject as? String,
              let preset = effects.presetStore.presets(for: effect).first(where: { $0.name == name }) else { return }
        window?.makeFirstResponder(nil) // a value still being typed is entered first, so the preset wins
        selectedPreset = preset.name
        effects.applyPreset(preset, to: effect)
        // Unchanged values announce nothing, so the window refreshes itself: Delete follows the pick.
        refresh()
    }

    @objc private func savePreset() {
        guard let window else { return }
        // A value still being typed is entered first: a click on a button does not end the edit.
        window.makeFirstResponder(nil)
        // The sheet saves the values the window shows: a change still waiting for its refresh (an AIMP
        // knob's, during playback) is shown first, so the snapshot below is what the user sees.
        refresh()
        let alert = NSAlert()
        alert.messageText = "Save \(effect.title) Preset"
        alert.informativeText = "Saves the values shown now under a name of your own."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = "Preset name"
        if let current = userPresetNow() { field.stringValue = current.name }
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        // The values the user agreed to save, not whatever is live when they confirm: a client can
        // change the effect while the sheet is up.
        let agreed = effects.settings
        alert.beginSheetModal(for: window) { [weak self] response in
            // Checked again at commit: a cast that started while the sheet was up stops the save.
            guard let self, response == .alertFirstButtonReturn, !self.isCasting else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if self.effects.presetStore.savePreset(named: name, for: self.effect, values: agreed) {
                // The store announced the save before this preset was the selected one.
                self.selectedPreset = name
                self.refresh()
            } else {
                let refusal = NSAlert()
                refusal.messageText = "Choose another name"
                refusal.informativeText = "A preset needs a name, and the built-in presets cannot be replaced."
                refusal.beginSheetModal(for: window)
            }
        }
    }

    @objc private func deletePreset() {
        guard let window, let current = userPresetNow() else { return }
        let alert = NSAlert()
        alert.messageText = "Delete the preset “\(current.name)”?"
        alert.informativeText = "The effect keeps its values; only the saved preset goes."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            // Checked again at commit: a cast that started while the sheet was up stops the delete.
            guard let self, response == .alertFirstButtonReturn, !self.isCasting else { return }
            self.effects.presetStore.deletePreset(named: current.name, for: self.effect)
        }
    }
}
