import AppKit

/// Which menu rows show or hide a window. The menu builders tag them, and the MCP `window` tool
/// reads the same tag, so the two never disagree about what a window row is.
enum WindowToggleItem {
    /// "WIN" in ASCII.
    static let tag = 0x57494E

    static func isWindowToggle(_ item: NSMenuItem) -> Bool { item.tag == tag }
}
