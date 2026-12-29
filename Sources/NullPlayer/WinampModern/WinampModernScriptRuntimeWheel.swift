import Foundation

extension WinampModernScriptRuntime {
    /// Hand the skin a wheel notch at `layout`, where skins bind it, and say whether a script took it.
    ///
    /// Every handler in the skin runs for every notch and decides for itself whether the turn was its
    /// own: Big Bento Modern's ask `isMouseOverRect()`, and the ClassicPro engine's test a flag that
    /// `onEnterArea` set. One the turn was not for calls nothing else, so a turn was taken when a
    /// handler made any other call.
    func dispatchWheel(up: Bool, at layout: WasabiObject) -> Bool {
        var taken = false
        callObserver = { if $0 != "ismouseoverrect" { taken = true } }
        defer { callObserver = nil }
        // `(clicks, lines)`; see `reference/scripting.md` → *The mouse wheel is a layout event*.
        _ = try? dispatch(object: layout, event: up ? "onmousewheelup" : "onmousewheeldown",
                          arguments: [.integer(1), .integer(3)])
        return taken
    }
}
