import CoreGraphics
import Foundation
// paclick <x> <y> [scroll dy [dx] | drag x y [x y ...]]: a click (or a scroll, or a drag on through each point) at a
// screen point, posted only when that point is on
// Plexamp's frontmost window, so nothing lands in another app.
let x = Double(CommandLine.arguments[1])!, y = Double(CommandLine.arguments[2])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
func refuseUnlessOnPlexamp(_ p: CGPoint) {
    let top = list.first { w in
        guard (w[kCGWindowLayer as String] as? Int) == 0, let b = w[kCGWindowBounds as String] as? [String: Double] else { return false }
        return CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!).contains(p)
    }
    guard let owner = top?[kCGWindowOwnerName as String] as? String, owner == "Plexamp" else {
        print("paclick: refused: (\(p.x),\(p.y)) is on \(top?[kCGWindowOwnerName as String] ?? "nothing"), not Plexamp"); exit(1)
    }
}
let p = CGPoint(x: x, y: y)
refuseUnlessOnPlexamp(p)
// A drag's moves to each of its points: 20, or PACLICK_STEPS.
let steps = max(1, Int(ProcessInfo.processInfo.environment["PACLICK_STEPS"] ?? "") ?? 20)
// Every point of a drag checked before the button goes down.
var path: [CGPoint] = []
if CommandLine.arguments.count > 3, CommandLine.arguments[3] == "drag" {
    let words = CommandLine.arguments.dropFirst(4), ends = words.compactMap(Double.init).filter(\.isFinite)
    guard !ends.isEmpty, ends.count == words.count, ends.count % 2 == 0 else { print("paclick: refused: a drag takes x y pairs"); exit(1) }
    for i in stride(from: 0, to: ends.count, by: 2) {
        let from = path.last ?? p
        path += (1...steps).map { CGPoint(x: from.x + (ends[i] - from.x) * Double($0) / Double(steps), y: from.y + (ends[i + 1] - from.y) * Double($0) / Double(steps)) }
    }
    path.forEach(refuseUnlessOnPlexamp)
}
if CommandLine.arguments.count > 4, CommandLine.arguments[3] == "scroll" {
    for _ in 0..<(ProcessInfo.processInfo.environment["PACLICK_STEPS"] == nil ? 1 : steps) {
        let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(CommandLine.arguments[4])!,
                        wheel2: CommandLine.arguments.count > 5 ? Int32(CommandLine.arguments[5])! : 0, wheel3: 0)!
        e.location = p; e.post(tap: .cghidEventTap)
        usleep(12_000)
    }
    exit(0)
}
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap)
usleep(80_000)
let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)!
down.setIntegerValueField(.mouseEventClickState, value: 1); down.post(tap: .cghidEventTap)
usleep(60_000)
for point in path {
    CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left)!.post(tap: .cghidEventTap)
    usleep(12_000)
}
let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: path.last ?? p, mouseButton: .left)!
up.setIntegerValueField(.mouseEventClickState, value: 1); up.post(tap: .cghidEventTap)
print("paclick: clicked (\(x),\(y))")
