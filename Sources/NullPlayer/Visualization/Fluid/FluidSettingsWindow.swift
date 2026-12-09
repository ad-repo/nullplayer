import AppKit

/// NullPlayer-Fluid's settings in one small panel (the `fluid-vis` skill): finish, palette, the
/// palette's colours and intensity. Opened from a Fluid view's context menu.
///
/// The palette and its colours belong to the view that opened the panel (presets are per view).
/// Editing a colour of a preset copies it into Custom first, so there is nothing to set up before
/// changing a colour. Finish and intensity are global preferences: written here, picked up by
/// every engine from `FluidEngine.settingsChanged`.
final class FluidSettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = FluidSettingsWindowController()

    private weak var engine: FluidEngine?
    /// The palette the wells last showed, so a palette change repaints even an active well.
    private var renderedPalette: Int?
    private let finish = NSSegmentedControl(labels: FluidFinish.allCases.map(\.look.title),
                                            trackingMode: .selectOne, target: nil, action: nil)
    private let palette = NSPopUpButton()
    private let wells: [NSColorWell] = (0..<8).map { _ in NSColorWell() }
    private let intensity = NSSegmentedControl(labels: FluidIntensity.allCases.map(\.look.title),
                                               trackingMode: .selectOne, target: nil, action: nil)
    private let colorLabels = [NSTextField(labelWithString: "Palette:"), NSTextField(labelWithString: "Colors:")]

    private init() {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow],
                            backing: .buffered, defer: true)
        panel.title = "Fluid Settings"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.delegate = self
        buildContent()
        NotificationCenter.default.addObserver(forName: FluidEngine.settingsChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(for engine: FluidEngine) {
        self.engine = engine
        refresh()
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
    }

    private func buildContent() {
        finish.target = self
        finish.action = #selector(finishChanged)
        intensity.target = self
        intensity.action = #selector(intensityChanged)
        palette.addItems(withTitles: FluidPalette.all.map(\.name))
        palette.target = self
        palette.action = #selector(paletteChanged)
        for well in wells {
            well.target = self
            well.action = #selector(colorChanged(_:))
            well.widthAnchor.constraint(equalToConstant: 34).isActive = true
            well.heightAnchor.constraint(equalToConstant: 22).isActive = true
        }
        let swatches = NSStackView(views: wells)
        swatches.spacing = 4

        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        let grid = NSGridView(views: [
            [label("Finish:"), finish],
            [colorLabels[0], palette],
            [colorLabels[1], swatches],
            [label("Intensity:"), intensity],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
        ])
        window?.contentView = content
    }

    /// Shows the current settings. A well the colour panel is editing is left alone on a same-palette
    /// refresh, so the panel is not pushed back at the user mid-drag; a palette change repaints it.
    private func refresh() {
        let currentFinish = FluidFinish.saved
        let currentIntensity = FluidIntensity.saved
        finish.selectedSegment = currentFinish.rawValue
        intensity.selectedSegment = currentIntensity.rawValue

        let colors = engine?.paletteColors ?? []
        let paletteIndex = engine?.presetIndex ?? -1
        let paletteChanged = paletteIndex != renderedPalette
        renderedPalette = paletteIndex
        palette.selectItem(at: paletteIndex)
        for (slot, well) in wells.enumerated() {
            well.isHidden = slot >= colors.count
            guard slot < colors.count, paletteChanged || !well.isActive else { continue }
            let c = colors[slot]
            well.color = NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
        }
        // The metals are silver whatever the palette.
        let colorsApply = currentFinish.look.usesColours && engine != nil
        palette.isEnabled = colorsApply
        wells.forEach { $0.isEnabled = colorsApply }
        colorLabels.forEach { $0.textColor = colorsApply ? .labelColor : .disabledControlTextColor }
    }

    @objc private func finishChanged() {
        UserDefaults.standard.set(finish.selectedSegment, forKey: FluidEngine.finishKey)
        NotificationCenter.default.post(name: FluidEngine.settingsChanged, object: nil)
    }

    @objc private func intensityChanged() {
        UserDefaults.standard.set(intensity.selectedSegment, forKey: FluidEngine.intensityKey)
        NotificationCenter.default.post(name: FluidEngine.settingsChanged, object: nil)
    }

    @objc private func paletteChanged() {
        engine?.selectPreset(at: palette.indexOfSelectedItem, hardCut: false)
    }

    @objc private func colorChanged(_ well: NSColorWell) {
        guard let slot = wells.firstIndex(of: well), let rgb = well.color.usingColorSpace(.sRGB) else { return }
        engine?.setColor(SIMD3(Float(rgb.redComponent), Float(rgb.greenComponent), Float(rgb.blueComponent)), slot: slot)
    }

    func windowWillClose(_ notification: Notification) {
        wells.forEach { $0.deactivate() }
    }
}
