import AppKit

/// The skin's tooltip: after the pointer rests on a hint for a moment, a small panel under it.
@MainActor
final class AIMPSkinHoverTip {
    private var text = ""
    /// Where the pointer is while the tip waits to show: it shows there, not where its text began
    /// (one track title over the whole deck showed by the title, not by the key the pointer rested on).
    private var screenPoint = NSPoint.zero
    private var timer: Timer?
    private lazy var label: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .toolTipsFont(ofSize: 0)
        label.textColor = .labelColor
        return label
    }()
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        let box = NSVisualEffectView()
        box.material = .toolTip
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 4
        box.addSubview(label)
        panel.contentView = box
        return panel
    }()

    /// The pointer is over `text` at `screenPoint` ("" for nothing): a new text restarts the wait.
    func point(at text: String, screenPoint: NSPoint) {
        guard text != self.text else {
            if !panel.isVisible { self.screenPoint = screenPoint }
            return
        }
        self.text = text
        self.screenPoint = screenPoint
        timer?.invalidate()
        panel.orderOut(nil)
        guard !text.isEmpty else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.show(at: self.screenPoint)
            }
        }
    }

    private func show(at point: NSPoint) {
        label.stringValue = text
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 12, height: label.frame.height + 6)
        label.setFrameOrigin(NSPoint(x: 6, y: 3))
        // Under the pointer, else above it where the screen ends below; never past its sides.
        var frame = NSRect(x: point.x + 4, y: point.y - size.height - 20, width: size.width, height: size.height)
        if let screen = (NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main)?.visibleFrame {
            if frame.minY < screen.minY { frame.origin.y = point.y + 4 }
            frame.origin.x = max(screen.minX, min(frame.origin.x, screen.maxX - frame.width))
        }
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }
}
