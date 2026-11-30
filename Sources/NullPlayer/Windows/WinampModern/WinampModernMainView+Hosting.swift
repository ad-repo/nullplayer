import AppKit

/// The window layer for a `WinampModernMainView` that does not own its window: a cube face shares
/// one window with five others (`Windows/Cube/`). With a hosting set, the view hands its title-bar
/// drags here instead of moving its window, ignores its resize handles (the cube's size comes from
/// its menu), leaves the window's style mask and shadow alone, and asks here whether it is the
/// active one. Nil — every `.wal` window — keeps
/// the view's own window behaviour unchanged.
protocol WinampModernViewHosting: AnyObject {
    /// Whether this view is the one its window is serving: the front cube face.
    func hostedViewIsActive(_ view: WinampModernMainView) -> Bool
    /// A view that is never hidden, whose display link paces the hosted view's frames: the view
    /// itself is hidden while the cube turns, and AppKit never fires a hidden view's link.
    var displayLinkSource: NSView { get }
    /// Whether this view puts the shared library browser and visualization engine
    /// (`WinampModernHostedSurfaces`) in its holders: only the front face does. The one leaving the
    /// front is told to let go (`WinampModernMainView.releaseSharedSurfaces`).
    func mountsSharedSurfaces(_ view: WinampModernMainView) -> Bool
    /// A window drag began, at a point in window coordinates.
    func hostedView(_ view: WinampModernMainView, beganDragAt point: NSPoint)
    func hostedView(_ view: WinampModernMainView, draggedTo point: NSPoint)
    func hostedViewEndedDrag(_ view: WinampModernMainView)
    /// Whether the hosted view may switch to `layoutID`. The host decides: a cube face never shades,
    /// because its size is the cube's and a shade layout is a strip.
    func allowsLayout(_ layoutID: String) -> Bool
}

extension WinampModernMainView {
    /// Where this scene's holder of `kind` is, in view points, or nil when the scene shows none: where
    /// a cube draws the shared library on a face it is not mounted in.
    func holderRect(of kind: WinampModernComponentKind) -> NSRect? {
        let holders = renderer.componentHolders()
        let id = kind == .visualization ? engineHolderID(among: holders)
            : holders.first { $0.kind == kind }?.object.stableID
        return holders.first { $0.object.stableID == id }.map { viewRect(fromSkin: $0.frame) }
    }

    /// The visualization holder the engine fills; the scene's other vis boxes are analyzers (BB9).
    func engineHolderID(among holders: [WinampModernComponentHolder]) -> WasabiObjectID? {
        WinampModernVisualizationHolder.engineHolder(
            among: holders,
            inVisualizationWindow: WinampModernContainerTopology.kind(of: renderer.container) == .visualization)
    }

    /// Whether this view takes the library browser and visualization engine into its holders. A
    /// `.wal` view always does; a cube face only while it is the front one, so the others never hold
    /// them, and the front gives them up as it leaves (`releaseSharedSurfaces`).
    var mountsSharedSurfaces: Bool { viewHosting?.mountsSharedSurfaces(self) ?? true }

    /// Whether this view may switch to `layoutID`. A `.wal` view may switch to any; its host may refuse
    /// (a cube face refuses shade). Asked by every route: the shade button (`SWITCH`), a script's
    /// `switchToLayout`, and the layout remembered from `.wal` mode.
    func allowsLayout(_ layoutID: String) -> Bool {
        viewHosting?.allowsLayout(layoutID) ?? true
    }

    /// Which of `activealpha`/`inactivealpha` the scene paints at.
    var windowIsActive: Bool {
        if let viewHosting { return viewHosting.hostedViewIsActive(self) && window?.isKeyWindow != false }
        return window?.isKeyWindow ?? true
    }
}
