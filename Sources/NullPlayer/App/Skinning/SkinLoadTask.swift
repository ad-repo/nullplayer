import Foundation

/// The one skin load a window runs at a time: starting one cancels the one before, and a cancelled
/// load never finishes, neither with its value nor with an error its work threw after the cancel.
final class SkinLoadTask {
    private var task: Task<Void, Never>?
    /// The loader a load puts up, nil for none (a test's window shows none).
    private let loader: SkinLoadingOverlay?
    /// How long the loader may show while a load runs, nil for not at all: a load off the
    /// main thread is not covered by the overlay's synchronous `run` the `.wal` switch uses, and a
    /// load that hangs must not leave the loader up for good.
    private let loaderLimit: TimeInterval?
    /// The latest load's claim on the loader, released when that load ends or a newer one replaces it.
    private var loaderHold: SkinLoadingOverlay.Hold?

    init(loader: SkinLoadingOverlay? = .shared, showsLoaderForAtMost loaderLimit: TimeInterval? = nil) {
        self.loader = loader
        self.loaderLimit = loaderLimit
    }

    func cancel() {
        task?.cancel()
        task = nil
        loaderHold?.release()
        loaderHold = nil
    }

    func run<Value>(_ work: @escaping () async throws -> Value, done: @escaping @MainActor (Value) -> Void,
                    failed: @escaping @MainActor (Error) -> Void) {
        task?.cancel()
        // Taken before the last is released, so the loader does not drop out between two loads.
        let hold = loaderLimit.flatMap { loader?.hold(atMost: $0) }
        loaderHold?.release()
        loaderHold = hold
        task = Task { @MainActor in
            do {
                let value = try await work()
                try Task.checkCancellation()
                done(value)
                // Released after `done`, which may start a load of its own: that one's claim is not this one's.
                hold?.release()
            } catch {
                guard !(error is CancellationError), !Task.isCancelled else { return }
                // Before `failed`, which may put up an alert.
                hold?.release()
                failed(error)
            }
        }
    }
}
