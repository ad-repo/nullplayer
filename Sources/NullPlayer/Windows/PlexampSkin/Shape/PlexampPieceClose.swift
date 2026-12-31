import AppKit

/// The ✕ on a corner of the Scatter's piece under the pointer. One is enough, as the pointer is on one piece at a time.
final class PlexampPieceClose: NSButton {
    static let size: CGFloat = 20
    var piece = 0

    init(target: AnyObject, action: Selector) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.size, height: Self.size))
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
        self.target = target
        self.action = action
        isBordered = false
        contentTintColor = .white
        toolTip = "Close this piece"
        setAccessibilityLabel("Close this piece")
        wantsLayer = true
        layer?.backgroundColor = CGColor(gray: 0.12, alpha: 0.9)
        layer?.cornerRadius = Self.size / 2
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension PlexampSkinMainView {
    /// Puts the ✕ on the piece under `point`; nil hides it.
    func placePieceClose(_ point: NSPoint?) {
        // Half of it is off its piece, and the pointer has to get there.
        if let point, !pieceClose.isHidden, pieceClose.frame.contains(point) { return }
        pieceClose.isHidden = true
        guard let point, case .idle = gesture, let scatter = motion as? PlexampScatter,
              let piece = shown?.meshes.top(at: point).flatMap({ scatter.piece(ofMesh: $0.grip.mesh) }), let corner = scatter.closeCorner(piece) else { return }
        if pieceClose.superview == nil { addSubview(pieceClose) }
        pieceClose.piece = piece
        pieceClose.setFrameOrigin(NSPoint(x: corner.x - PlexampPieceClose.size / 2, y: corner.y - PlexampPieceClose.size / 2))
        pieceClose.isHidden = false
    }

    @objc func closePiece() {
        placePieceClose(nil)
        guard let scatter = motion as? PlexampScatter else { return }
        scatter.close(pieceClose.piece)
        scatter.keep()
        areEdgesStale = true
        changeRoom { scatter.makeRoom(spare: 0) }
        drawFrame()
    }
}
