import AppKit

/// The content of an AIMP skin window: the skin's view, whose translucent pixels show what lies
/// behind the window as they are, unblurred, as AIMP shows them (Crysis 2 Nanosuite's grey glass
/// band over the desktop, ad-repo/nullplayer#855).
final class AIMPSkinWindowContent: NSView {
    let skin: AIMPSkinMainView

    init(skin: AIMPSkinMainView) {
        self.skin = skin
        super.init(frame: skin.frame)
        skin.frame = bounds
        skin.autoresizingMask = [.width, .height]
        addSubview(skin)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The skin's soft-shadow margin: the window docks by what its visible edges leave (`DockingInsetProviding`).
    var dockingInsets: NSEdgeInsets { skin.dockingInsets }

    /// Clicks are the skin's alone: where it lets one through (a transparent pixel) the window does too.
    override func hitTest(_ point: NSPoint) -> NSView? {
        skin.hitTest(convert(point, from: superview))
    }
}

extension AIMPSkinWindowContent: DockingInsetProviding {}
