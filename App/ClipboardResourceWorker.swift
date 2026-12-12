import Foundation

/// Resource work never runs inline on the UI executor. A small shared budget
/// allows icons and image previews to overlap without unbounded decode memory.
enum ClipboardResourceWorker {
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.sleepworks.r1.preview-resources"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()
    static func prepare<Value: Sendable>(_ operation: @escaping @Sendable () -> Value) async throws -> Value {
        let request = Request<Value>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard request.install(continuation) else { return }
                queue.addOperation {
                    guard request.isPending else { return }
                    let value = autoreleasepool(invoking: operation)
                    request.finish(.success(value))
                }
            }
        } onCancel: {
            request.finish(.failure(CancellationError()))
        }
    }

    /// Cancellation may precede registration or race a decoder's completion.
    /// Exactly one path resumes the waiter; queued obsolete work is skipped.
    private final class Request<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var finished = false
        private var continuation: CheckedContinuation<Value, any Error>?
        var isPending: Bool {
            lock.lock(); defer { lock.unlock() }
            return !finished
        }
        func install(_ continuation: CheckedContinuation<Value, any Error>) -> Bool {
            lock.lock()
            if finished {
                lock.unlock()
                continuation.resume(throwing: CancellationError())
                return false
            }
            self.continuation = continuation
            lock.unlock()
            return true
        }
        func finish(_ result: Result<Value, any Error>) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            let continuation = self.continuation
            self.continuation = nil
            lock.unlock()
            continuation?.resume(with: result)
        }
    }
}
