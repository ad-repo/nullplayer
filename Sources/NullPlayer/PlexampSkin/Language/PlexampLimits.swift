import Foundation

/// What keeps a skin's own code from taking the app down: how much a frame may work out, and how deep anything may
/// nest. A skin past a load limit is refused; one past a frame's is cut short for that frame.
enum PlexampLimits {
    /// Operations (compiled expressions run) a frame, or a handler, may take. The heaviest frame measured is Lucid's as a
    /// cover arrives, which it reads all over: 13.2 million. The next skin's is 2.1 million.
    static let operations = 60_000_000
    /// What a frame of a skin that has run past them once may take after.
    static let operationsOnceExhausted = 500_000
    /// The tallest an expression's tree may be, whatever thread it is freed or run on.
    static let expressionHeight = 256

    /// Whether this thread's stack still has `bytes` left. The language's recursion (parsing, compiling, a function
    /// calling itself) asks before going deeper: a skin loads and draws on threads with 512 KB.
    static func stackHasRoom(_ bytes: Int = 96 * 1_024) -> Bool {
        let thread = pthread_self()
        var here: UInt8 = 0
        let address = withUnsafePointer(to: &here) { Int(bitPattern: $0) }
        let bottom = Int(bitPattern: pthread_get_stackaddr_np(thread)) - pthread_get_stacksize_np(thread)
        return address - bottom > bytes
    }
}
