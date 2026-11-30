import AppKit

/// The app's own content a skin hosts in its holders: the library browser and the visualization
/// engine. One of each, served to every holder that asks, and moved between holders rather than
/// duplicated (`WinampModernVisualizationHolder`).
///
/// A `.wal` skin's bridge makes its own, so each skin load has its own browser and engine. The cube
/// makes one and hands it to all six faces (`WinampModernMainWindowController.init(faceHosting:…)`):
/// the content is the cube's, so there is one library fetch, one OpenGL engine and one spectrum
/// consumer, and only the face in front mounts them (`WinampModernViewHosting.mountsSharedSurfaces`).
final class WinampModernHostedSurfaces {
    /// The content scale the library uses before a scene pushes it a resolved one (UI Size × Text Size).
    var contentScaleFallback: (() -> CGFloat)?
    /// How the library asks for the server-link sheet, since it has no classic controller.
    var linkSheetPresenter: (() -> Void)?
    private(set) var library: WinampModernLibrarySurface?
    private(set) var visualization: WinampModernVisualizationSurface?

    @MainActor
    func makeLibrary() -> WinampModernLibrarySurface? {
        if let library { return library }
        let surface = WinampModernLibrarySurfaceView(
            frame: NSRect(x: 0, y: 0, width: 400, height: 300),
            contentScaleFallback: { [weak self] in self?.contentScaleFallback?() ?? 1 },
            presentLinkSheet: { [weak self] in self?.linkSheetPresenter?() })
        library = surface
        return surface
    }

    func makeVisualization() -> WinampModernVisualizationSurface? {
        if let visualization { return visualization }
        guard let surface = WinampModernVisualizationSurfaceView(
            surfaceFrame: NSRect(x: 0, y: 0, width: 320, height: 240)) else { return nil }
        visualization = surface
        return surface
    }

    /// Tear the library down and drop it; safe to call twice.
    func releaseLibrary() {
        library?.prepareForUITeardown()
        library = nil
    }

    /// Stop the engine and drop it; safe to call twice.
    func releaseVisualization() {
        visualization?.prepareForUITeardown()
        visualization = nil
    }
}
