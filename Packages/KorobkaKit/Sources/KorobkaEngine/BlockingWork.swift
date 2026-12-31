import Foundation

/// Long file work that blocks its thread. Runs off the cooperative pool and
/// stops at the next checkpoint when the task is cancelled.
final class BlockingWork: @unchecked Sendable {
    private let lock = NSLock()
    private var isCancelled = false

    static func run<Result: Sendable>(
        _ body: @escaping @Sendable (BlockingWork) throws -> Result
    ) async throws -> Result {
        let work = BlockingWork()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Swift.Result { try body(work) })
                }
            }
        } onCancel: {
            work.lock.withLock { work.isCancelled = true }
        }
    }

    func checkpoint() throws {
        if lock.withLock({ isCancelled }) { throw CancellationError() }
    }
}
