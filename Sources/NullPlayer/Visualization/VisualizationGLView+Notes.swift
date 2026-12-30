import AppKit

extension VisualizationGLView {
    /// A centred note, or one at the top when `top` is set, so two notes never sit on each other.
    func addNote(_ label: GLViewNoteLabel, top: Bool) {
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            top ? label.topAnchor.constraint(equalTo: topAnchor, constant: 16)
                : label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
}

/// A note over the visualization: casting, or an engine that needs a GPU. Clicks pass through, so
/// the window's right-click menu (engines, presets, the cast) works as before.
class GLViewNoteLabel: NSTextField {
    init() {
        super.init(frame: .zero)
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        alignment = .center
        textColor = NSColor(white: 0.75, alpha: 1)
        font = .systemFont(ofSize: 13)
        lineBreakMode = .byWordWrapping
        maximumNumberOfLines = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
