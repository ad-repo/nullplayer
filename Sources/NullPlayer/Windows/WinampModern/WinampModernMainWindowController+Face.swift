import AppKit

/// The window a `.wal` skin is drawn in when it is one face of the cube (`Windows/Cube/`).
///
/// A face is a whole `WinampModernMainWindowController` — its own loaded skin, scripts, host,
/// surface coordinator and ClassicPro tab strip — built with
/// `init(faceHosting:consumerID:surfaces:)`. It owns no window: its player view is installed in the
/// cube's window, its canvas size is the cube's to give, and it builds no auxiliary containers and
/// no hosted windows. Every gate on
/// `faceHosting` in the controller is one of those three differences.
protocol WinampModernFaceHosting: WinampModernViewHosting {
    /// Put a freshly loaded skin's player view in the hosting window.
    func install(_ view: WinampModernMainView, of face: WinampModernMainWindowController)
    /// The skin's canvas changed size: a layout switch, a script's resize, the content fit.
    func face(_ face: WinampModernMainWindowController, canvasSizeDidChange size: NSSize)
}
