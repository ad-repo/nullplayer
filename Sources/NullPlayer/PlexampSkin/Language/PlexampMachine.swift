import Foundation

/// What a handler asked the player for (`language.md` § *Events and actions*).
enum PlexampAction: Equatable {
    case play, pause, toggle, next, previous, nextAlbum, shuffle, repeatMode
    case seek(Double)
    case setVolume(Double)
    case haptic(String)
}

/// A compiled skin program and its storage: the `state`, `out` and `const` variables, the settings
/// and the published node geometry, kept from frame to frame. One machine runs a skin's `main()`, its
/// handlers and every expression of its tree, which all read the same names.
final class PlexampMachine {
    /// Where a free name lives once compiled.
    enum Binding {
        case global(Int)
        case input(Int)
        /// Supplied by the caller per evaluation: `item`, `self`, `nodes`, an item program's `i`…
        case external(String)
    }

    struct Global {
        var name: String
        var type: String
        var qualifier: String
        var initial: PlexampValue
    }

    private(set) var globals: [Global] = []
    var storage: [PlexampValue] = []
    private(set) var globalSlots: [String: Int] = [:]
    var functions: [String: PlexampCompiledFunction] = [:]
    var functionSources: [String: PlexampFunction] = [:]

    var inputs = PlexampSkinInputs()
    /// The names an evaluation supplies (`item`, `self`, `nodes`, `i`, `n`, `x`…).
    var externals: [String: PlexampValue] = [:]
    /// A queue entry by its position from 0 (`queue[i]`), for the program.
    var queueEntry: (Int) -> PlexampValue = { _ in .record([:]) }
    /// The cover's colour at u, v and over a rectangle (`skin.art`, `skin.artArea`).
    var artSample: (Double, Double, Double, Double) -> UInt32 = { _, _, _, _ in 0xFF00_0000 }
    private(set) var actions: [PlexampAction] = []

    /// Each stateful call (`skin.ease` and the rest) has a site; each call in a frame takes the next
    /// cell of its site, so a call in a loop keeps one per turn (`language.md` § *The engine's functions*).
    final class Site {
        var cells: [SIMD4<Double>] = []
        var used = 0
    }
    private(set) var sites: [Site] = []
    var mainFunction: PlexampCompiledFunction?

    @discardableResult
    func declare(_ name: String, type: String, qualifier: String, initial: PlexampValue) -> Int {
        if let slot = globalSlots[name] { return slot }
        let slot = globals.count
        globals.append(Global(name: name, type: type, qualifier: qualifier, initial: initial))
        storage.append(initial)
        globalSlots[name] = slot
        return slot
    }

    func resetGlobal(_ slot: Int, initial: PlexampValue) {
        globals[slot].initial = initial
        storage[slot] = initial
    }

    func binding(for name: String) -> Binding? {
        if let slot = globalSlots[name] { return .global(slot) }
        if let slot = PlexampSkinInputs.slots[name] { return .input(slot) }
        return nil
    }

    func newSite() -> Site {
        let site = Site()
        sites.append(site)
        return site
    }

    subscript(_ name: String) -> PlexampValue {
        get { globalSlots[name].map { storage[$0] } ?? inputs[name] }
        set { if let slot = globalSlots[name] { storage[slot] = PlexampCoercion.coerce(newValue, to: globals[slot].type) } }
    }

    func record(_ action: PlexampAction) { actions.append(action) }

    func takeActions() -> [PlexampAction] {
        defer { actions.removeAll() }
        return actions
    }

    /// Starts a frame: `out` variables are worked out afresh, and every stateful call starts again
    /// from its site's first cell.
    func beginFrame() {
        for (slot, g) in globals.enumerated() where g.qualifier == "out" { storage[slot] = g.initial }
        for site in sites { site.used = 0 }
    }

    /// Runs `main()`, if the program has one.
    func runMain() {
        guard let main = mainFunction else { return }
        _ = main.call(self, [])
    }

    /// Runs a handler (`onTap`…) with its arguments; false when the program has none.
    @discardableResult
    func runHandler(_ name: String, _ arguments: [PlexampValue]) -> Bool {
        guard let handler = functions[name] else { return false }
        _ = handler.call(self, arguments)
        return true
    }
}

/// One evaluation's locals: a function call's arguments and its own variables, by slot.
final class PlexampFrame {
    var slots: [PlexampValue]
    init(count: Int) { slots = Array(repeating: .void, count: count) }
}

enum PlexampFlow {
    case normal, breakLoop, continueLoop, result(PlexampValue)
}

typealias PlexampEval = (PlexampMachine, PlexampFrame) -> PlexampValue
typealias PlexampExec = (PlexampMachine, PlexampFrame) -> PlexampFlow

struct PlexampCompiledFunction {
    var parameterTypes: [String]
    var outParameters: [Int]
    var returnType: String
    var frameSize: Int
    var body: PlexampExec

    /// Calls it with `arguments`; an `out`/`inout` parameter's value comes back in `outs`.
    func call(_ machine: PlexampMachine, _ arguments: [PlexampValue]) -> PlexampValue {
        callReturningFrame(machine, arguments).0
    }

    func callReturningFrame(_ machine: PlexampMachine, _ arguments: [PlexampValue]) -> (PlexampValue, PlexampFrame) {
        let frame = PlexampFrame(count: max(frameSize, arguments.count))
        for (i, a) in arguments.enumerated() where i < parameterTypes.count {
            frame.slots[i] = PlexampCoercion.coerce(a, to: parameterTypes[i])
        }
        if case .result(let v) = body(machine, frame) {
            return (PlexampCoercion.coerce(v, to: returnType), frame)
        }
        return (.void, frame)
    }
}

/// A value stored into a declared type. A whole-number literal stands for a float; anything else
/// keeps its kind where the language would refuse it, rather than failing at run time.
enum PlexampCoercion {
    static func vectorWidth(_ type: String) -> Int? {
        guard let last = type.last, let n = Int(String(last)), (2...4).contains(n),
              type.hasPrefix("float") || type.hasPrefix("half") || type.hasPrefix("int") || type.hasPrefix("bool"),
              !type.contains("x") else { return nil }
        return n
    }

    static func defaultValue(_ type: String, arraySize: Int? = nil) -> PlexampValue {
        if let n = arraySize { return .array(Array(repeating: 0, count: n)) }
        switch type {
        case "float", "half": return .float(0)
        case "int": return .int(0)
        case "bool": return .bool(false)
        case "color": return .color(0)
        case "string": return .string("")
        case "Particle", "Glyph", "WarpPoint", "Tap", "Drag": return .record([:])
        case "Node": return .node(-1)
        default:
            if let n = vectorWidth(type) { return .vector(.zero, n) }
            return .void
        }
    }

    static func coerce(_ value: PlexampValue, to type: String) -> PlexampValue {
        switch type {
        case "float", "half":
            if case .float = value { return value }
            return .float(value.number)
        case "int":
            if case .int = value { return value }
            return .int(Int(PlexampValue.clean(value.number).clamped(-2e9, 2e9)))
        case "bool":
            if case .bool = value { return value }
            return .bool(value.truth)
        case "color":
            switch value {
            case .color: return value
            case .vector(let v, 4): return .color(PlexampColor.pack(v))
            case .vector(let v, 3): return .color(PlexampColor.pack(SIMD4(v.x, v.y, v.z, 1)))
            default: return value
            }
        case "string":
            if case .string = value { return value }
            return .string(value.text)
        default:
            if let n = vectorWidth(type) {
                if case .vector(_, n) = value { return value }
                return .vector(value.components(n), n)
            }
            return value
        }
    }
}
