import Foundation

/// A compiled skin program and its storage: the `state`, `out` and `const` variables, the settings
/// and the published node geometry, kept from frame to frame. One machine runs a skin's `main()`, its
/// handlers and every expression of its tree, which all read the same names.
final class PlexampMachine {
    /// Where a free name lives once compiled.
    enum Binding {
        case global(Int)
        case input(Int)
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
    /// An entry of one of the library's lists (`lists.shelf[i]`).
    var listEntry: (String, Int) -> PlexampValue = { _, _ in .record([:]) }
    /// The cover, for `skin.art` and `skin.artArea`.
    var cover = PlexampCoverSampler(nil)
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

    /// The variables to keep through a restart: those a key has set (skins.md § *Actions*), or that were kept before.
    private var keptNames: Set<String> = []
    /// Each kept variable's value now, which the program may have changed since.
    var kept: [String: Double] { Dictionary(uniqueKeysWithValues: keptNames.map { ($0, self[$0].number) }) }

    /// Sets a variable and keeps it. Only a `state` or a setting can be kept: false for any other, which stays as it is.
    @discardableResult
    func keep(_ name: String, _ value: Double) -> Bool {
        guard let slot = globalSlots[name], ["state", "setting"].contains(globals[slot].qualifier) else { return false }
        self[name] = .float(PlexampValue.clean(value))
        keptNames.insert(name)
        return true
    }

    func forget(_ name: String) { keptNames.remove(name) }

    /// The operations taken since the frame, or the handler, began (`PlexampLimits.operations`).
    private(set) var operations = 0
    /// The most any frame took so far, for the tests that keep the limit clear of real skins.
    var mostOperations: Int { max(most, operations) }
    private var most = 0
    private var allowance = PlexampLimits.operations

    /// Takes `cost` operations from the frame's; false once they are spent: a loop then ends and a call answers nothing.
    /// A skin that spends them all once has far fewer from its next frame on, or every frame would hold the app up as long.
    func spend(_ cost: Int) -> Bool {
        operations += cost
        guard operations > allowance else { return true }
        if allowance > PlexampLimits.operationsOnceExhausted {
            NSLog("PlexampSkin: a frame's program ran past %d operations and was cut short", allowance)
            allowance = PlexampLimits.operationsOnceExhausted
        }
        return false
    }

    func record(_ action: PlexampAction) { actions.append(action) }

    func takeActions() -> [PlexampAction] {
        defer { actions.removeAll() }
        return actions
    }

    /// Starts a frame: every stateful call starts again from its site's first cell. An `out` variable keeps its
    /// value until the program sets it again, as a `state` one does: language.md's own `oneAlbum` is set only on the
    /// frames `queueVersion` changes, and Lucid's `ink` only as its colours do.
    func beginFrame() {
        most = mostOperations; operations = 0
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
        most = mostOperations; operations = 0
        _ = handler.call(self, arguments)
        return true
    }
}

/// Functions kept apart from the skin's own: an item program's helpers.
final class PlexampFunctionTable {
    var sources: [String: PlexampFunction] = [:]
    var compiled: [String: PlexampCompiledFunction] = [:]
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
    var returnType: String
    var frameSize: Int
    /// The operations its body holds, spent at each call.
    var cost: Int
    var body: PlexampExec

    /// Calls it with `arguments`.
    func call(_ machine: PlexampMachine, _ arguments: [PlexampValue]) -> PlexampValue {
        callReturningFrame(machine, arguments).0
    }

    /// Calls it and hands back its frame too: an `out`/`inout` parameter's value is in its slot. Past the frame's
    /// operations, or with the stack nearly full (a function calling itself), it does nothing.
    func callReturningFrame(_ machine: PlexampMachine, _ arguments: [PlexampValue]) -> (PlexampValue, PlexampFrame) {
        let frame = PlexampFrame(count: max(frameSize, arguments.count))
        for (i, a) in arguments.enumerated() where i < parameterTypes.count {
            frame.slots[i] = PlexampCoercion.coerce(a, to: parameterTypes[i])
        }
        guard machine.spend(cost), PlexampLimits.stackHasRoom(160 * 1_024) else { return (.void, frame) }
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
        case "Particle", "Glyph", "WarpPoint", "Tap", "Drag", "Pinch": return .record([:])
        case "Node": return .node(-1)
        default:
            if let n = vectorWidth(type) { return .vector(.zero, n) }
            return .void
        }
    }

    /// An array's element, kept as a number, as its declared type: a `color` one is its packed colour again.
    static func element(_ value: PlexampValue, of type: String) -> PlexampValue {
        switch type {
        case "color": return .color(UInt32(PlexampValue.clean(value.number).clamped(0, Double(UInt32.max))))
        // As it was stored, past the limit a cast to `int` has.
        case "int": return .int(value.whole)
        case "bool": return coerce(value, to: type)
        default: return value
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
