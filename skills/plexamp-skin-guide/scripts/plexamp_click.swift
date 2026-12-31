import CoreGraphics
import Foundation
// paclick <x> <y> [scroll dy | drag x y [x y ...]]: a click (or a scroll, or a drag on through each point) at a
// screen point, posted only when that point is on
// Plexamp's frontmost window, so nothing lands in another app.
let x = Double(CommandLine.arguments[1])!, y = Double(CommandLine.arguments[2])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
let top = list.first { w in
    guard (w[kCGWindowLayer as String] as? Int) == 0, let b = w[kCGWindowBounds as String] as? [String: Double] else { return false }
    return CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!).contains(CGPoint(x: x, y: y))
}
guard let owner = top?[kCGWindowOwnerName as String] as? String, owner == "Plexamp" else {
    print("paclick: refused: (\(x),\(y)) is on \(top?[kCGWindowOwnerName as String] ?? "nothing"), not Plexamp"); exit(1)
}
let p = CGPoint(x: x, y: y)
if CommandLine.arguments.count > 4, CommandLine.arguments[3] == "scroll" {
    let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(CommandLine.arguments[4])!, wheel2: 0, wheel3: 0)!
    e.location = p; e.post(tap: .cghidEventTap); exit(0)
}
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap)
usleep(80_000)
let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)!
down.setIntegerValueField(.mouseEventClickState, value: 1); down.post(tap: .cghidEventTap)
usleep(60_000)
var last = p
if CommandLine.arguments.count > 5, CommandLine.arguments[3] == "drag" {
    let ends = CommandLine.arguments.dropFirst(4).map { Double($0)! }
    for i in stride(from: 0, to: ends.count - 1, by: 2) {
        let from = last, to = CGPoint(x: ends[i], y: ends[i + 1])
        for k in 1...20 {
            last = CGPoint(x: from.x + (to.x - from.x) * Double(k) / 20, y: from.y + (to.y - from.y) * Double(k) / 20)
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: last, mouseButton: .left)!.post(tap: .cghidEventTap)
            usleep(12_000)
        }
    }
}
let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: last, mouseButton: .left)!
up.setIntegerValueField(.mouseEventClickState, value: 1); up.post(tap: .cghidEventTap)
print("paclick: clicked (\(x),\(y))")
