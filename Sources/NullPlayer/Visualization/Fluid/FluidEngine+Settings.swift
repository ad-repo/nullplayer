import AppKit

/// NullPlayer-Fluid's palette presets, the Custom colours and the view's menu item (the
/// `fluid-vis` skill). Main thread, apart from the lock: the render thread reads the palette too.
/// The panel that edits these is `FluidSettingsWindow.swift`.
extension FluidEngine {
    // MARK: - Palettes (presets)

    var presetCount: Int { FluidPalette.all.count }
    var presetIndex: Int? { lock.withLock { palette } }

    func presetName(at index: Int) -> String {
        FluidPalette.all.indices.contains(index) ? FluidPalette.all[index].name : ""
    }

    func selectPreset(at index: Int, hardCut: Bool) {
        guard FluidPalette.all.indices.contains(index) else { return }
        select { _ in index }
    }

    func stepPreset(forward: Bool, hardCut: Bool) {
        select { ($0 + (forward ? 1 : presetCount - 1)) % presetCount }
    }

    func randomPreset(hardCut: Bool) {
        select { current in
            var index = current
            while index == current { index = Int.random(in: 0..<presetCount) }
            return index
        }
    }

    /// Picks the palette from the current one under one lock.
    /// The audio and render threads take this lock, so the preference is written after it.
    private func select(_ pick: (_ current: Int) -> Int) {
        let picked = lock.withLock {
            palette = pick(palette)
            return palette
        }
        UserDefaults.standard.set(picked, forKey: Self.paletteKey)
        NotificationCenter.default.post(name: Self.settingsChanged, object: nil)
    }

    // MARK: - Settings (main thread)

    /// The palette this view shows, resolved.
    var paletteColors: [SIMD3<Float>] {
        lock.withLock { FluidPalette.colors(at: palette, custom: customColors) }
    }

    /// The Custom palette's colours as saved, or its defaults.
    static var savedCustomColors: [SIMD3<Float>] {
        let defaults = FluidPalette.all[FluidPalette.customIndex].colors
        guard let saved = UserDefaults.standard.array(forKey: customColorsKey) as? [Double],
              saved.count == defaults.count * 3 else { return defaults }
        return defaults.indices.map { SIMD3(Float(saved[$0 * 3]), Float(saved[$0 * 3 + 1]), Float(saved[$0 * 3 + 2])) }
    }

    /// Writes the Custom colours. The caller posts `settingsChanged`.
    static func saveCustomColors(_ colors: [SIMD3<Float>]) {
        UserDefaults.standard.set(colors.flatMap { [Double($0.x), Double($0.y), Double($0.z)] }, forKey: customColorsKey)
    }

    /// Sets one colour of this view's palette. A preset is first copied into Custom, so editing
    /// any palette edits Custom. The palette change posts `settingsChanged` once, for both.
    func setColor(_ color: SIMD3<Float>, slot: Int) {
        var colors = paletteColors
        guard colors.indices.contains(slot) else { return }
        colors[slot] = color
        Self.saveCustomColors(colors)
        selectPreset(at: FluidPalette.customIndex, hardCut: false)
    }

    func addMenuItems(to menu: NSMenu) {
        let item = NSMenuItem(title: "Fluid Settings…", action: #selector(settingsAction(_:)), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    @objc private func settingsAction(_ sender: NSMenuItem) {
        FluidSettingsWindowController.shared.show(for: self)
    }
}
