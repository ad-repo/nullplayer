// Input for an oracle running under Wine (AIMP, Sonique), which takes posted CGEvents only while
// frontmost: raise it first (skills/app-control/scripts/winhelper raise <pid>).
//
//   oracle_poke move|click|rclick|scroll|drag <x> <y> [<lines> | <dx> <dy>]
//
// Points are screen points, top-left origin (Wine's window coordinates). The pointer moves a step
// off the point and back first: a single move can miss a hover. Needs Accessibility permission.
// Build: swiftc -O scripts/oracle_poke.swift -o "$HOME/Library/Application Support/NullPlayer/AIMPOracle/poke"
import CoreGraphics
import Foundation

let a = CommandLine.arguments
func usage() -> Never {
    FileHandle.standardError.write("usage: oracle_poke move|click|rclick|scroll|drag <x> <y> [<lines> | <dx> <dy>]\n".data(using: .utf8)!)
    exit(2)
}
// Every argument is checked before the pointer moves.
guard a.count >= 4, let x = Double(a[2]), let y = Double(a[3]) else { usage() }
let extra = a.dropFirst(4).map { Double($0) }
guard !extra.contains(nil) else { usage() }
switch (a[1], extra.count) {
case ("move", 0), ("click", 0), ("rclick", 0), ("scroll", 0): break
// A scroll count is posted as an Int32: a larger one would trap in the conversion below.
case ("scroll", 1) where (Double(Int32.min)...Double(Int32.max)).contains(extra[0]!): break
case ("drag", 2): break
default: usage()
}
let p = CGPoint(x: x, y: y)
func post(_ type: CGEventType, at q: CGPoint? = nil, button: CGMouseButton = .left) {
    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: q ?? p, mouseButton: button)
    e?.setIntegerValueField(.mouseEventClickState, value: 1)  // without it, no click is synthesised
    e?.post(tap: .cghidEventTap)
}
post(.mouseMoved, at: CGPoint(x: x - 4, y: y - 4)); usleep(200_000)
post(.mouseMoved); usleep(300_000)
switch a[1] {
case "move": break
case "click": post(.leftMouseDown); usleep(90_000); post(.leftMouseUp)
case "rclick": post(.rightMouseDown, button: .right); usleep(90_000); post(.rightMouseUp, button: .right)
case "scroll":
    CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(extra.first.map { $0! } ?? 1),
            wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
case "drag":
    let dx = extra[0]!, dy = extra[1]!
    post(.leftMouseDown); usleep(90_000)
    for i in 1...20 { post(.leftMouseDragged, at: CGPoint(x: x + dx * Double(i) / 20, y: y + dy * Double(i) / 20)); usleep(30_000) }
    post(.leftMouseUp, at: CGPoint(x: x + dx, y: y + dy))
default: break  // checked above
}
