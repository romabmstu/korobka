import Foundation
import KorobkaCore

struct ToolResult: Sendable {
    /// Exit status of the last stage, or of the first stage that failed.
    let status: Int32
    let output: String
    let errorOutput: String

    /// Messages of both streams, one per line. The progress line is redrawn
    /// with backspaces; those become line breaks.
    var messages: String {
        String((output + "\n" + errorOutput).map { $0 == "\u{8}" || $0 == "\r" ? "\n" : $0 })
    }
}

/// Runs command-line tools without a shell, optionally piping one into the next.
struct ToolRunner: Sendable {
    struct Stage: Sendable {
        let executable: URL
        let arguments: [String]
    }

    typealias ProgressHandler = @Sendable (EngineProgress) -> Void

    /// - Parameter password: written to the first stage's standard input.
    func run(
        _ stages: [Stage],
        in folder: String? = nil,
        password: String? = nil,
        onProgress: ProgressHandler? = nil
    ) async throws -> ToolResult {
        try Task.checkCancellation()
        let job = Job(stages: stages, folder: folder, password: password, onProgress: onProgress)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // The job blocks on pipes, so it must stay off the cooperative pool.
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result { try job.execute() })
                }
            }
        } onCancel: {
            job.cancel()
        }
    }
}

/// One run of one or more processes. Everything mutable is behind the lock.
private final class Job: @unchecked Sendable {
    private let stages: [ToolRunner.Stage]
    private let folder: String?
    private let password: String?
    private let onProgress: ToolRunner.ProgressHandler?

    private let lock = NSLock()
    private var processes: [Process] = []
    private var isCancelled = false

    /// A listing of a million files fits; anything larger is not a listing.
    private static let maximumOutput = 512 * 1024 * 1024

    init(stages: [ToolRunner.Stage], folder: String?, password: String?, onProgress: ToolRunner.ProgressHandler?) {
        self.stages = stages
        self.folder = folder
        self.password = password
        self.onProgress = onProgress
    }

    func execute() throws -> ToolResult {
        let input = password == nil ? nil : Pipe()
        let output = Collector(onProgress: onProgress)
        let errors = Collector(onProgress: onProgress)
        var readers: [(Pipe, Collector)] = []
        var previous: Pipe?
        var prepared: [Process] = []

        for (index, stage) in stages.enumerated() {
            let process = Process()
            process.executableURL = stage.executable
            process.arguments = stage.arguments
            process.environment = [
                "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "LC_ALL": Self.utf8Locale, "HOME": NSHomeDirectory(),
            ]
            if let folder { process.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true) }

            if let previous {
                process.standardInput = previous
            } else if let input {
                process.standardInput = input
            } else {
                process.standardInput = FileHandle.nullDevice
            }

            let standardOutput = Pipe()
            process.standardOutput = standardOutput
            if index == stages.count - 1 { readers.append((standardOutput, output)) }
            previous = standardOutput

            let standardError = Pipe()
            process.standardError = standardError
            readers.append((standardError, errors))
            prepared.append(process)
        }

        try launch(prepared)

        let group = DispatchGroup()
        for (pipe, collector) in readers {
            DispatchQueue.global(qos: .userInitiated).async(group: group) {
                collector.drain(pipe.fileHandleForReading, limit: Self.maximumOutput)
            }
        }
        if let input, let password { Self.send(password + "\n", to: input.fileHandleForWriting) }
        group.wait()
        prepared.forEach { $0.waitUntilExit() }

        if lock.withLock({ isCancelled }) { throw CancellationError() }
        let failed = prepared.first { $0.terminationStatus != 0 }
        return ToolResult(status: failed?.terminationStatus ?? 0, output: output.text, errorOutput: errors.text)
    }

    func cancel() {
        let running = lock.withLock {
            isCancelled = true
            return processes.filter(\.isRunning)
        }
        running.forEach { $0.terminate() }
        // The engine finishes its current block first; do not wait forever.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            for process in running where process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private func launch(_ prepared: [Process]) throws {
        try lock.withLock {
            if isCancelled { throw CancellationError() }
            for process in prepared {
                do {
                    try process.run()
                    processes.append(process)
                } catch {
                    processes.forEach { $0.terminate() }
                    throw ArchiveError.engineMissing
                }
            }
        }
    }

    private static func send(_ text: String, to handle: FileHandle) {
        let descriptor = handle.fileDescriptor
        #if canImport(Darwin)
            // The tool may exit without asking for a password; writing to the
            // closed pipe must not kill Korobka with SIGPIPE.
            _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
        #else
            signal(SIGPIPE, SIG_IGN)
        #endif
        let bytes = Array(text.utf8)
        var sent = 0
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            guard count > 0 else { break }
            sent += count
        }
        try? handle.close()
    }

    #if canImport(Darwin)
        private static let utf8Locale = "en_US.UTF-8"
    #else
        private static let utf8Locale = "C.UTF-8"
    #endif
}

/// Reads one stream to its end on a background thread.
private final class Collector: @unchecked Sendable {
    private let onProgress: ToolRunner.ProgressHandler?
    private let lock = NSLock()
    private var data = Data()

    init(onProgress: ToolRunner.ProgressHandler?) {
        self.onProgress = onProgress
    }

    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }

    func drain(_ handle: FileHandle, limit: Int) {
        var parser = ProgressParser()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = read(handle.fileDescriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            let chunk = Data(buffer[..<count])
            lock.withLock { if data.count + count <= limit { data.append(chunk) } }
            if let onProgress, let progress = parser.consume(chunk) { onProgress(progress) }
        }
        try? handle.close()
    }
}
