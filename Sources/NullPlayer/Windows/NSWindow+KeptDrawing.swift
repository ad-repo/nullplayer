import AppKit

/// Windows that must go on drawing though nobody can see them (`WindowStandIn.begin(keepsDrawing:)`).
///
/// Some 25 views, in every skin family, stop their clocks when their window's `occlusionState` loses `.visible`, as it does
/// behind another app's windows, whatever its alpha, and can at alpha 0. Answering `.visible` here, for these windows only, reaches them all.
enum KeptDrawing {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var windows: Set<ObjectIdentifier> = []

    static func begin(_ kept: [NSWindow]) {
        _ = override
        lock.withLock { windows = Set(kept.map(ObjectIdentifier.init)) }
        announce(kept)
    }

    static func end(_ kept: [NSWindow]) {
        lock.withLock { windows = [] }
        announce(kept)
    }

    /// The views look at the state only when told it changed.
    private static func announce(_ kept: [NSWindow]) {
        for window in kept { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window) }
    }

    /// Once, and for good: with no window kept it answers as AppKit does.
    private static let override: Void = {
        let selector = #selector(getter: NSWindow.occlusionState)
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return }
        typealias Getter = @convention(c) (NSWindow, Selector) -> UInt
        let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        let answer: @convention(block) (NSWindow) -> UInt = { window in
            let state = original(window, selector)
            let isKept = lock.withLock { windows.contains(ObjectIdentifier(window)) }
            return isKept ? state | NSWindow.OcclusionState.visible.rawValue : state
        }
        method_setImplementation(method, imp_implementationWithBlock(answer))
    }()
}
