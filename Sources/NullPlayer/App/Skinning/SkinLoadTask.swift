import Foundation

/// The one skin load a window runs at a time: starting one cancels the one before, and a cancelled
/// load never finishes, neither with its value nor with an error its work threw after the cancel.
final class SkinLoadTask {
    private var task: Task<Void, Never>?
    /// Whether `SkinLoadingOverlay` shows while a load runs: a load off the main thread is not
    /// covered by the overlay's synchronous `run` the `.wal` switch uses.
    private let showsLoader: Bool
    private var loaderShown = false
    /// Which `run` is the latest, so a `done` that started another load leaves the loader up.
    private var generation = 0

    init(showsLoader: Bool = false) {
        self.showsLoader = showsLoader
    }

    func cancel() {
        task?.cancel()
        task = nil
        setLoaderShown(false)
    }

    func run<Value>(_ work: @escaping () async throws -> Value, done: @escaping @MainActor (Value) -> Void,
                    failed: @escaping @MainActor (Error) -> Void) {
        task?.cancel()
        generation += 1
        let current = generation
        setLoaderShown(true)
        task = Task { @MainActor in
            do {
                let value = try await work()
                try Task.checkCancellation()
                done(value)
                if self.generation == current { self.setLoaderShown(false) }
            } catch {
                guard !(error is CancellationError), !Task.isCancelled else { return }
                // Before `failed`, which may put up an alert.
                self.setLoaderShown(false)
                failed(error)
            }
        }
    }

    private func setLoaderShown(_ shown: Bool) {
        guard showsLoader, shown != loaderShown else { return }
        loaderShown = shown
        shown ? SkinLoadingOverlay.shared.show() : SkinLoadingOverlay.shared.hide()
    }
}
