import Foundation

/// Compiles the skin language's tree into closures over a `PlexampMachine`: every name is resolved
/// to its slot here, so evaluation never looks a name up. A name nothing declares is an error naming
/// its line and column, as the spec's engine refuses it.
struct PlexampCompiler {
    let machine: PlexampMachine
    /// The names an evaluation will supply (`item`, `self`, `nodes`, an item program's `i`, `n`…).
    var externals: Set<String>

    private final class Scope {
        var names: [[String: (slot: Int, type: String)]] = [[:]]
        var count = 0
        var peak = 0

        func declare(_ name: String, type: String) -> Int {
            let slot = count
            count += 1
            peak = max(peak, count)
            names[names.count - 1][name] = (slot, type)
            return slot
        }

        func lookup(_ name: String) -> (slot: Int, type: String)? {
            for level in names.reversed() { if let hit = level[name] { return hit } }
            return nil
        }

        func push() { names.append([:]) }
        func pop() {
            let level = names.removeLast()
            count -= level.count
        }
    }

    /// An item program's own functions, found before the skin's; held by the program (`PlexampItemProgram`).
    var helpers: PlexampFunctionTable?

    private var scope = Scope()
    /// How many expressions have been compiled: the difference across a body is what running it costs.
    private var compiledCount = 0

    init(machine: PlexampMachine, externals: Set<String> = []) {
        self.machine = machine
        self.externals = externals
    }

    // MARK: - Programs

    /// Declares a program's globals and compiles its functions. `main` becomes the machine's
    /// per-frame function; handlers are found by name.
    mutating func compileProgram(_ items: [PlexampTopLevel]) throws {
        // Every function is known before any is compiled: a function may call one defined after it (Lucid's
        // `hueish`), as Plexamp's engine takes.
        for case .function(let f) in items { machine.functionSources[f.name] = f }
        for item in items {
            switch item {
            case .declaration(let d):
                try declareGlobals(d)
            case .function(let f):
                guard !f.body.isEmpty || f.returnType == "void" else { continue }
                machine.functions[f.name] = try compileFunction(f)
            }
        }
        machine.mainFunction = machine.functions["main"]
    }

    mutating func declareGlobals(_ d: PlexampDeclaration) throws {
        let qualifier = d.qualifiers.first { ["state", "out", "const", "carry", "uniform"].contains($0) } ?? "state"
        for v in d.variables {
            let size = try v.arraySize.map { try constantInt($0) }
            var initial = PlexampCoercion.defaultValue(d.type, arraySize: size)
            if let e = v.initial {
                let eval = try compile(e)
                initial = PlexampCoercion.coerce(eval(machine, PlexampFrame(count: 0)), to: d.type)
            }
            if let slot = machine.globalSlots[v.name], machine.globals[slot].qualifier == "setting" {
                continue // a setting's key is the listener's
            }
            let slot = machine.declare(v.name, type: d.type, qualifier: qualifier, initial: initial)
            machine.resetGlobal(slot, initial: initial)
        }
    }

    mutating func compileFunction(_ f: PlexampFunction) throws -> PlexampCompiledFunction {
        let saved = scope
        scope = Scope()
        defer { scope = saved }
        for p in f.parameters { _ = scope.declare(p.name, type: p.type) }
        let before = compiledCount
        let body = try compileBlock(f.body, newScope: false)
        return PlexampCompiledFunction(parameterTypes: f.parameters.map(\.type), returnType: f.returnType,
                                       frameSize: scope.peak, cost: 1 + compiledCount - before, body: body)
    }

    /// A node expression, evaluated with no locals of its own.
    mutating func compileExpression(_ e: PlexampExpr) throws -> (PlexampMachine) -> PlexampValue {
        let saved = scope
        scope = Scope()
        defer { scope = saved }
        let eval = try compile(e)
        let size = scope.peak
        return { machine in eval(machine, PlexampFrame(count: size)) }
    }

    private func constantInt(_ e: PlexampExpr) throws -> Int {
        var copy = self
        let v = try copy.compile(e)(machine, PlexampFrame(count: 0))
        let n = v.whole
        guard n > 0, n <= 4096 else { throw PlexampSyntaxError(message: "an array's size is 1 to 4096", position: e.position) }
        return n
    }

    // MARK: - Statements

    private mutating func compileBlock(_ statements: [PlexampStatement], newScope: Bool = true) throws -> PlexampExec {
        if newScope { scope.push() }
        defer { if newScope { scope.pop() } }
        let parts = try statements.map { try compileStatement($0) }
        return { m, f in
            for part in parts {
                let flow = part(m, f)
                if case .normal = flow { continue }
                return flow
            }
            return .normal
        }
    }

    private mutating func compileStatement(_ s: PlexampStatement) throws -> PlexampExec {
        guard PlexampLimits.stackHasRoom() else {
            throw PlexampSyntaxError(message: "the statements are nested too deeply", position: .init(line: 1, column: 1))
        }
        switch s {
        case .block(let list):
            return try compileBlock(list)
        case .declaration(let d):
            var parts: [PlexampExec] = []
            for v in d.variables {
                let size = try v.arraySize.map { try constantInt($0) }
                let initial = try v.initial.map { try compile($0) }
                let slot = scope.declare(v.name, type: d.type)
                let type = d.type
                let fallback = PlexampCoercion.defaultValue(type, arraySize: size)
                parts.append { m, f in
                    f.slots[slot] = initial.map { PlexampCoercion.coerce($0(m, f), to: type) } ?? fallback
                    return .normal
                }
            }
            return { m, f in
                for p in parts { _ = p(m, f) }
                return .normal
            }
        case .expression(let e):
            let eval = try compile(e)
            return { m, f in _ = eval(m, f); return .normal }
        case .branch(let condition, let then, let otherwise):
            let c = try compile(condition)
            let a = try compileStatement(then)
            let b = try otherwise.map { try compileStatement($0) }
            return { m, f in c(m, f).truth ? a(m, f) : (b?(m, f) ?? .normal) }
        case .loop(let initial, let condition, let step, let body, _):
            scope.push()
            defer { scope.pop() }
            let i = try initial.map { try compileStatement($0) }
            let before = compiledCount
            let c = try condition.map { try compile($0) }
            let st = try step.map { try compile($0) }
            let b = try compileStatement(body)
            let cost = 1 + compiledCount - before
            return { m, f in
                _ = i?(m, f)
                var turns = 0
                while turns < 4096, m.spend(cost), c?(m, f).truth ?? true {
                    turns += 1
                    let flow = b(m, f)
                    switch flow {
                    case .breakLoop: return .normal
                    case .result: return flow
                    case .normal, .continueLoop: break
                    }
                    _ = st?(m, f)
                }
                return .normal
            }
        case .breakLoop:
            return { _, _ in .breakLoop }
        case .continueLoop:
            return { _, _ in .continueLoop }
        case .result(let e):
            let eval = try e.map { try compile($0) }
            return { m, f in .result(eval?(m, f) ?? .void) }
        }
    }

    // MARK: - Expressions

    mutating func compile(_ e: PlexampExpr) throws -> PlexampEval {
        guard PlexampLimits.stackHasRoom() else {
            throw PlexampSyntaxError(message: "the expression is nested too deeply", position: e.position)
        }
        compiledCount += 1
        switch e {
        case .number(let v, let isInt, _):
            let value: PlexampValue = isInt ? .int(PlexampValue.whole(v)) : .float(v)
            return { _, _ in value }
        case .bool(let b):
            return { _, _ in .bool(b) }
        case .color(let c):
            return { _, _ in .color(c) }
        case .string(let s):
            return { _, _ in .string(s) }
        case .name(let name, let position):
            return try compileName(name, position)
        case .member(let base, let field, let position):
            if case .name("skin", _) = base {
                guard let constant = PlexampBuiltins.skinConstant(field) else {
                    throw PlexampSyntaxError(message: "skin.\(field) isn't one of the engine's", position: position)
                }
                return { _, _ in .float(constant) }
            }
            if isPlayer(base), !PlexampSkinInputs.dotted.contains(field) {
                guard let slot = PlexampSkinInputs.slots[field], !PlexampSkinInputs.undotted.contains(field) else {
                    throw PlexampSyntaxError(message: "the player has no \(field)", position: position)
                }
                return { m, _ in m.inputs.values[slot] }
            }
            let b = try compile(base)
            return { m, f in PlexampBuiltins.member(b(m, f), field) }
        case .index(let base, let index, _):
            let i = try compile(index)
            if isEngineName(base, "queue") {
                return { m, f in m.queueEntry(i(m, f).whole) }
            }
            if case .member(let owner, let list, _) = base, isEngineName(owner, "lists") {
                return { m, f in m.listEntry(list, i(m, f).whole) }
            }
            let b = try compile(base), type = elementType(base)
            return { m, f in PlexampCoercion.element(PlexampBuiltins.element(b(m, f), i(m, f).whole), of: type) }
        case .call(let callee, let args, let position):
            return try compileCall(callee, args, position)
        case .unary(let op, let operand, _):
            let a = try compile(operand)
            switch op {
            case "-": return { m, f in PlexampOperators.negate(a(m, f)) }
            case "!": return { m, f in .bool(!a(m, f).truth) }
            case "~": return { m, f in .int(~a(m, f).whole) }
            default: return a
            }
        case .binary(let op, let lhs, let rhs, _):
            let a = try compile(lhs), b = try compile(rhs)
            switch op {
            case "&&": return { m, f in .bool(a(m, f).truth && b(m, f).truth) }
            case "||": return { m, f in .bool(a(m, f).truth || b(m, f).truth) }
            default: return { m, f in PlexampOperators.binary(op, a(m, f), b(m, f)) }
            }
        case .ternary(let c, let a, let b):
            let cc = try compile(c), aa = try compile(a), bb = try compile(b)
            return { m, f in cc(m, f).truth ? aa(m, f) : bb(m, f) }
        case .assign(let op, let target, let value, _):
            let lv = try lvalue(target)
            let v = try compile(value)
            if op == "=" {
                return { m, f in
                    let x = v(m, f)
                    lv.set(m, f, x)
                    return lv.get(m, f)
                }
            }
            let binaryOp = String(op.dropLast())
            return { m, f in
                let x = PlexampOperators.binary(binaryOp, lv.get(m, f), v(m, f))
                lv.set(m, f, x)
                return lv.get(m, f)
            }
        case .step(let op, let target, let prefix, _):
            let lv = try lvalue(target)
            let delta: PlexampValue = .int(op == "++" ? 1 : -1)
            return { m, f in
                let old = lv.get(m, f)
                let new = PlexampOperators.binary("+", old, delta)
                lv.set(m, f, new)
                return prefix ? lv.get(m, f) : old
            }
        }
    }

    /// Whether `base` is the engine's own `name` rather than a local or a global the skin declared with that name.
    private func isEngineName(_ base: PlexampExpr, _ name: String) -> Bool {
        guard case .name(name, _) = base, scope.lookup(name) == nil else { return false }
        if case .global(_)? = machine.binding(for: name) { return false }
        return true
    }

    /// Whether `base` is the `player` of a dotted name (`player.playing`, language.md § *Inputs*), not one of the skin's own.
    private func isPlayer(_ base: PlexampExpr) -> Bool {
        guard case .name("player", _) = base, scope.lookup("player") == nil, case .input = machine.binding(for: "player") else { return false }
        return true
    }

    private func compileName(_ name: String, _ position: PlexampSourcePosition) throws -> PlexampEval {
        if let local = scope.lookup(name) {
            let slot = local.slot
            return { _, f in f.slots[slot] }
        }
        let binding = machine.binding(for: name)
        if case .global(let slot) = binding { return { m, _ in m.storage[slot] } }
        if externals.contains(name) {
            return { m, _ in m.externals[name] ?? .void }
        }
        switch binding {
        case .global(let slot): return { m, _ in m.storage[slot] }
        case .input(let slot): return { m, _ in m.inputs.values[slot] }
        case nil:
            if let constant = PlexampBuiltins.namedConstant(name) { return { _, _ in constant } }
            throw PlexampSyntaxError(message: "'\(name)' isn't declared, nor one of the engine's inputs", position: position)
        }
    }

    /// What `base[i]` is: the type `base` was declared with. An input's array, a vector's component and the rest are floats.
    private func elementType(_ base: PlexampExpr) -> String {
        guard case .name(let name, _) = base else { return "float" }
        var type = scope.lookup(name)?.type
        if type == nil, case .global(let slot)? = machine.binding(for: name) { type = machine.globals[slot].type }
        return type.map { ["color", "int", "bool"].contains($0) ? $0 : "float" } ?? "float"
    }

    // MARK: - Assignment targets

    struct LValue {
        var get: PlexampEval
        var set: (PlexampMachine, PlexampFrame, PlexampValue) -> Void
    }

    private mutating func lvalue(_ e: PlexampExpr) throws -> LValue {
        switch e {
        case .name(let name, let position):
            if let local = scope.lookup(name) {
                let slot = local.slot, type = local.type
                return LValue(get: { _, f in f.slots[slot] },
                              set: { _, f, v in f.slots[slot] = Self.store(v, into: f.slots[slot], type: type) })
            }
            guard case .global(let slot) = machine.binding(for: name) else {
                if externals.contains(name) {
                    return LValue(get: { m, _ in m.externals[name] ?? .void }, set: { m, _, v in m.externals[name] = v })
                }
                throw PlexampSyntaxError(message: "'\(name)' can't be changed", position: position)
            }
            let type = machine.globals[slot].type
            return LValue(get: { m, _ in m.storage[slot] },
                          set: { m, _, v in m.storage[slot] = Self.store(v, into: m.storage[slot], type: type) })
        case .member(let base, let field, _):
            let b = try lvalue(base)
            return LValue(get: { m, f in PlexampBuiltins.member(b.get(m, f), field) },
                          set: { m, f, v in b.set(m, f, PlexampBuiltins.setMember(b.get(m, f), field, v)) })
        case .index(let base, let index, _):
            let b = try lvalue(base)
            let i = try compile(index)
            compiledCount += 32 // a store copies its array
            let type = elementType(base)
            return LValue(get: { m, f in PlexampCoercion.element(PlexampBuiltins.element(b.get(m, f), i(m, f).whole), of: type) },
                          set: { m, f, v in b.set(m, f, PlexampBuiltins.setElement(b.get(m, f), i(m, f).whole, PlexampCoercion.coerce(v, to: type))) })
        default:
            throw PlexampSyntaxError(message: "this can't be assigned to", position: e.position)
        }
    }

    /// A store keeps the declared type; an array stays an array of numbers, a record a record.
    private static func store(_ v: PlexampValue, into old: PlexampValue, type: String) -> PlexampValue {
        switch old {
        case .array, .record: return v
        default: return PlexampCoercion.coerce(v, to: type)
        }
    }

    // MARK: - Calls

    private mutating func compileCall(_ callee: PlexampExpr, _ args: [PlexampExpr], _ position: PlexampSourcePosition) throws -> PlexampEval {
        switch callee {
        case .member(.name("skin", _), let name, _):
            return try compileSkinCall(name, args, position)
        case .member(let base, let method, _):
            let b = try compile(base)
            let a = try args.map { try compile($0) }
            return { m, f in PlexampBuiltins.method(b(m, f), method, a.map { $0(m, f) }) }
        case .name(let name, _):
            if scope.lookup(name) == nil {
                if let helpers, let own = helpers.sources[name] {
                    return try compileUserCall(own, args) { [unowned helpers] _ in helpers.compiled[name] }
                }
                if let user = machine.functionSources[name] { return try compileUserCall(user, args) { $0.functions[name] } }
            }
            let a = try args.map { try compile($0) }
            if let builtin = PlexampBuiltins.function(name) {
                return { m, f in builtin(a.map { $0(m, f) }) }
            }
            throw PlexampSyntaxError(message: "'\(name)' isn't a function", position: position)
        default:
            throw PlexampSyntaxError(message: "this can't be called", position: position)
        }
    }

    private mutating func compileUserCall(_ source: PlexampFunction, _ args: [PlexampExpr],
                                          find: @escaping (PlexampMachine) -> PlexampCompiledFunction?) throws -> PlexampEval {
        let a = try args.map { try compile($0) }
        var writeBacks: [(Int, LValue)] = []
        for (i, p) in source.parameters.enumerated() where p.qualifier == "out" || p.qualifier == "inout" {
            guard i < args.count else { continue }
            writeBacks.append((i, try lvalue(args[i])))
        }
        // Functions are compiled in order; a call to one later in the program resolves at run time.
        return { m, f in
            guard let fn = find(m) else { return .void }
            let values = a.map { $0(m, f) }
            if writeBacks.isEmpty { return fn.call(m, values) }
            let (result, frame) = fn.callReturningFrame(m, values)
            for (i, target) in writeBacks { target.set(m, f, frame.slots[i]) }
            return result
        }
    }

    private mutating func compileSkinCall(_ name: String, _ args: [PlexampExpr], _ position: PlexampSourcePosition) throws -> PlexampEval {
        let a = try args.map { try compile($0) }
        if PlexampBuiltins.statefulSkinFunctions.contains(name) {
            let site = machine.newSite()
            return { m, f in PlexampBuiltins.stateful(name, site: site, a.map { $0(m, f) }, machine: m) }
        }
        if let action = PlexampBuiltins.skinAction(name) {
            return { m, f in
                if let act = action(a.map { $0(m, f) }) { m.record(act) }
                return .void
            }
        }
        if name == "art" || name == "artArea" {
            return { m, f in
                let v = a.map { $0(m, f).number } + [0, 0, 0, 0]
                return .color(name == "art" ? m.cover.color(v[0], v[1]) : m.cover.area(v[0], v[1], v[2], v[3]))
            }
        }
        guard let fn = PlexampBuiltins.skinFunction(name) else {
            throw PlexampSyntaxError(message: "skin.\(name) isn't one of the engine's functions", position: position)
        }
        return { m, f in fn(a.map { $0(m, f) }) }
    }
}
