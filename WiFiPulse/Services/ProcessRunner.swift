import Foundation
import Synchronization

/// Runs an Apple system tool asynchronously and returns its standard output.
///
/// Security: only tools on `allowed` can run, they're started directly (never through a shell),
/// output is capped at `maxOutput` bytes and a hard timeout kills a hung tool. The output is only
/// ever *parsed as data*: never executed, never written to disk.
/// - Cancelling the calling task terminates the child process.
/// - Every running child is tracked so the app can terminate them all on quit.
enum ProcessRunner {
    struct ExitFailure: Error { let status: Int32 }
    struct NotAllowed: Error {}
    struct TimedOut: Error {}
    struct OutputTooLarge: Error {}

    /// The complete list of programs this app may launch.
    static let allowed: Set<String> = ["/usr/bin/networkQuality"]
    static let maxOutput = 8 * 1024 * 1024

    static func run(_ executable: String, _ arguments: [String], timeout: Duration = .seconds(120)) async throws -> Data {
        guard allowed.contains(executable) else { throw NotAllowed() }
        try Task.checkCancellation()
        let job = Job(executable: executable, arguments: arguments)
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Data?.self) { group in
                group.addTask { try await job.start() }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    return nil
                }
                defer { group.cancelAll() }
                guard let first = try await group.next(), let data = first else {
                    job.terminate()
                    throw TimedOut()
                }
                return data
            }
        } onCancel: {
            job.terminate()
        }
    }

    /// Terminates every child process still running. Called from `applicationWillTerminate`.
    static func terminateAll() {
        for job in registry.withLock({ Array($0.values) }) { job.terminate() }
    }

    fileprivate static let registry = Mutex<[ObjectIdentifier: Job]>([:])
}

/// One child process. `Process`/`Pipe` aren't `Sendable`, so all shared state is behind a mutex.
private final class Job: @unchecked Sendable {
    private let process = Process()
    private let pipe = Pipe()
    private let output = Mutex(Data())
    private let overflowed = Mutex(false)
    /// One reader, one path: output is read in order on this queue until end-of-file.
    private let readQueue = DispatchQueue(label: "WiFiPulse.process-output")

    init(executable: String, arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
    }

    func start() async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            // Finish only when BOTH the output has reached end-of-file and the process has exited,
            // so no chunk can arrive after the result is delivered.
            let done = DispatchGroup()
            done.enter()   // output drained
            done.enter()   // process exited
            process.terminationHandler = { _ in done.leave() }

            do {
                ProcessRunner.registry.withLock { $0[ObjectIdentifier(self)] = self }
                try process.run()
            } catch {
                ProcessRunner.registry.withLock { _ = $0.removeValue(forKey: ObjectIdentifier(self)) }
                continuation.resume(throwing: error)
                return
            }

            // Drain continuously so a large output can never fill the pipe and block the tool.
            readQueue.async { [self] in
                let handle = pipe.fileHandleForReading
                while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
                    let tooBig = output.withLock { buffer -> Bool in
                        buffer.append(chunk)
                        return buffer.count > ProcessRunner.maxOutput
                    }
                    if tooBig {
                        overflowed.withLock { $0 = true }
                        terminate()
                        break
                    }
                }
                done.leave()
            }

            done.notify(queue: readQueue) { [self] in
                ProcessRunner.registry.withLock { _ = $0.removeValue(forKey: ObjectIdentifier(self)) }
                let data = output.withLock { $0 }
                if overflowed.withLock({ $0 }) {
                    continuation.resume(throwing: ProcessRunner.OutputTooLarge())
                } else if process.terminationReason == .uncaughtSignal {
                    continuation.resume(throwing: CancellationError())
                } else if process.terminationStatus != 0 && data.isEmpty {
                    continuation.resume(throwing: ProcessRunner.ExitFailure(status: process.terminationStatus))
                } else {
                    continuation.resume(returning: data)
                }
            }
        }
    }

    func terminate() {
        if process.isRunning { process.terminate() }
    }
}
