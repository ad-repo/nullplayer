// What a screen reader sees of the running NullPlayer's Plexamp window: every labelled button with its frame, or a press of one.
//   swiftc -O -o /tmp/ax skills/plexamp-skin-guide/scripts/ax_buttons.swift; /tmp/ax <pid> ["label to press"]
import AppKit
let pid = pid_t(CommandLine.arguments[1])!, want = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
func get(_ e: AXUIElement, _ k: String) -> Any? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
var done = false
func walk(_ e: AXUIElement, _ depth: Int) {
    let label = (get(e, "AXDescription") as? String) ?? (get(e, "AXTitle") as? String) ?? ""
    var f = CGRect.zero; if let v = get(e, "AXFrame") { AXValueGetValue(v as! AXValue, .cgRect, &f) }
    if get(e, "AXRole") as? String == "AXButton", !label.isEmpty {
        if want == nil { print(label.prefix(70), Int(f.minX), Int(f.minY), Int(f.width), Int(f.height)) }
        else if label == want, !done { done = true; print("press", AXUIElementPerformAction(e, "AXPress" as CFString).rawValue) }
    }
    if depth < 6, let c = get(e, "AXChildren") as? [AXUIElement] { c.forEach { walk($0, depth + 1) } }
}
let app = AXUIElementCreateApplication(pid)
for w in (get(app, "AXWindows") as? [AXUIElement]) ?? [] where (get(w, "AXTitle") as? String)?.contains("Plexamp") == true { walk(w, 0) }
