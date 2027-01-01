import Foundation

/// A skin's machine, as the skin declares it: its settings (each a `state float` the skin needn't
/// declare), the geometry its `as` nodes publish (`<name>X`… and `nodes.<name>`), its `library` and
/// its `program` (`skins.md` § `program`, `settings`, `as`).
enum PlexampSkinProgram {
    /// The names every evaluation of a skin may supply: the tree's (`nodes`, `item`, `self`) and an
    /// item program's own inputs, which the program's functions read when an item program calls them
    /// (`language.md` § *Inputs*). A program's own variable of the same name wins.
    static let externals: Set<String> = ["nodes", "item", "self", "i", "n", "x", "y", "rad", "ang", "nw", "nh",
                                         "nx", "ny", "w", "wn", "c", "link", "linkHovered",
                                         "wordProgress", "wordAge", "wordRel", "letterProgress", "letterAge"]

    static func makeMachine(program: String?, library: String?, settings: [PlexampSkinSetting], published: [String]) throws -> PlexampMachine {
        let machine = PlexampMachine()
        for s in settings {
            machine.declare(s.key, type: "float", qualifier: "setting", initial: .float(s.initial))
        }
        for name in published {
            for suffix in ["X", "Y", "W", "H"] {
                machine.declare(name + suffix, type: "float", qualifier: "published", initial: .float(0))
            }
        }
        var compiler = PlexampCompiler(machine: machine, externals: externals)
        if let library, !library.isEmpty { try compiler.compileProgram(PlexampParser.program(library)) }
        if let program, !program.isEmpty { try compiler.compileProgram(PlexampParser.program(program)) }
        return machine
    }

    /// One node expression (`"=…"` without its `=`), compiled against the skin's machine.
    static func compileExpression(_ source: String, machine: PlexampMachine) throws -> (PlexampMachine) -> PlexampValue {
        var compiler = PlexampCompiler(machine: machine, externals: externals)
        return try compiler.compileExpression(PlexampParser.expression(source))
    }
}
