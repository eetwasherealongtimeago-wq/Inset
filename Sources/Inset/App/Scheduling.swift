import Foundation

/// Runs `body` on the main actor after `seconds`. Returns the task so it can be cancelled.
@MainActor
@discardableResult
func runLater(_ seconds: Double, _ body: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    Task { @MainActor in
        if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
        guard !Task.isCancelled else { return }
        body()
    }
}

/// Coalesces repeated requests: only the last scheduled body runs.
@MainActor
final class Debouncer {
    private var task: Task<Void, Never>?

    func schedule(after seconds: Double, _ body: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = runLater(seconds, body)
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    var isPending: Bool { task != nil && !(task!.isCancelled) }
}
