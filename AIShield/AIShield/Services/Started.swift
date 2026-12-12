import Foundation

/// Starts work now and awaits its result later: `async let`, on an ordinary Task.
///
/// The app doesn't use `async let`. TestFlight build 1.0.0 (2) aborted inside the Swift
/// concurrency runtime (`asyncLet_finish_after_task_completion` → `_swift_task_dealloc_specific`)
/// while finishing the `async let`s in `DNSDeepDiveRunner.observe`, in the optimized Release
/// build only; Debug builds never showed it. A Task's storage lives on the heap rather than
/// the parent task's stack allocator, so this pattern can't hit that failure.
struct Started<T: Sendable>: Sendable {
    private let task: Task<T, Never>

    init(_ work: @escaping @Sendable () async -> T) {
        task = Task(operation: work)
    }

    /// The result. Cancelling the awaiting task cancels the work too.
    var value: T {
        get async {
            await withTaskCancellationHandler { await task.value } onCancel: { [task] in task.cancel() }
        }
    }
}
