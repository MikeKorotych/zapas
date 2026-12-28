import Foundation

/// One run of a service's own command-line tool, with a deadline for the whole of it.
///
/// Opened from Finder or at login, the app has almost no environment, so the child gets one built from scratch and
/// inherits nothing. It works in an empty folder: from a real one macOS would ask for access to it.
final class ChildProcess {
    private let process = Process()
    private let input = Pipe(), output = Pipe(), errors = Pipe()
    private let deadline: Date
    private var buffer = Data()
    private var errorTail = Data()
    private var isErrorOpen = true

    /// While nobody is looking, tools are started one after another: together they take a few hundred megabytes and every core.
    static let queue = line(at: .utility)

    /// A line of tools where one waits for another.
    static func line(at quality: QualityOfService) -> OperationQueue {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = quality
        return queue
    }

    static func run<T>(_ executable: URL, _ arguments: [String], timeout: TimeInterval, on queue: OperationQueue = queue, _ talk: @escaping (ChildProcess) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.addOperation {
                continuation.resume(with: Result {
                    let child = try ChildProcess(executable, arguments, timeout: timeout)
                    defer { child.finish() }
                    return try talk(child)
                })
            }
        }
    }

    private init(_ executable: URL, _ arguments: [String], timeout: TimeInterval) throws {
        deadline = Date().addingTimeInterval(timeout)
        process.executableURL = executable
        process.arguments = arguments
        // A tool installed with Node starts the `node` that lies next to it.
        process.environment = Self.environment.merging(["PATH": executable.deletingLastPathComponent().path + ":" + Self.environment["PATH"]!]) { $1 }
        process.currentDirectoryURL = try Self.emptyFolder()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        // A tool that quits early must not take the app down with SIGPIPE.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch {
            throw SourceError.failed(t("Не вдалося запустити \(executable.lastPathComponent)", "Could not start \(executable.lastPathComponent)"))
        }
    }

    static var environment: [String: String] {
        let home = NSHomeDirectory()
        return [
            "HOME": home, "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": "/bin/zsh", "LANG": "en_US.UTF-8",
            "TMPDIR": NSTemporaryDirectory(), "NO_COLOR": "1",
            "PATH": "/opt/homebrew/bin:/usr/local/bin:\(home)/.local/bin:\(home)/.grok/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            // Claude Code: updating itself is not the job of a usage check.
            "DISABLE_AUTOUPDATER": "1",
        ]
    }

    private static func emptyFolder() throws -> URL {
        let folder = Storage.folder.appending(path: "tools", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: Talking

    func send(_ message: [String: Any]) throws {
        let line = try JSONSerialization.data(withJSONObject: message) + Data([10])
        do { try input.fileHandleForWriting.write(contentsOf: line) } catch { throw ended() }
    }

    /// Skips everything the tool says on its own until the answer comes.
    func answer(where isAnswer: ([String: Any]) -> Bool) throws -> [String: Any] {
        while let line = try readLine() {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any], isAnswer(object) else { continue }
            return object
        }
        throw ended()
    }

    /// Everything the tool prints until it quits.
    func wholeOutput() throws -> Data {
        try? input.fileHandleForWriting.close()
        while try readMore() {}
        // The reason of a failure may come a moment after the end of the output.
        let err = errors.fileHandleForReading.fileDescriptor
        var waiting = pollfd(fd: err, events: Int16(POLLIN), revents: 0)
        let limit = min(deadline, Date().addingTimeInterval(2))
        while isErrorOpen, limit.timeIntervalSinceNow > 0, poll(&waiting, 1, 500) > 0 {
            let chunk = Self.read(err)
            isErrorOpen = !chunk.isEmpty
            errorTail = (errorTail + chunk).suffix(2000)
        }
        return buffer
    }

    private func readLine() throws -> Data? {
        while true {
            if let end = buffer.firstIndex(of: 10) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer.removeSubrange(buffer.startIndex...end)
                return line
            }
            guard try readMore() else { return nil }
        }
    }

    /// Waits for more output, but not past the deadline. False when there will be no more.
    private func readMore() throws -> Bool {
        let out = output.fileHandleForReading.fileDescriptor, err = errors.fileHandleForReading.fileDescriptor
        while true {
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else { throw SourceError.failed(t("\(name) не відповів вчасно", "\(name) did not answer in time")) }
            var waiting = [pollfd(fd: out, events: Int16(POLLIN), revents: 0), pollfd(fd: isErrorOpen ? err : -1, events: Int16(POLLIN), revents: 0)]
            guard poll(&waiting, 2, Int32(min(left, 1) * 1000) + 1) > 0 else { continue }
            if waiting[1].revents != 0 {
                let chunk = Self.read(err)
                isErrorOpen = !chunk.isEmpty
                errorTail = (errorTail + chunk).suffix(2000)
            }
            if waiting[0].revents != 0 {
                let chunk = Self.read(out)
                buffer.append(chunk)
                return !chunk.isEmpty
            }
        }
    }

    private static func read(_ descriptor: Int32) -> Data {
        var bytes = [UInt8](repeating: 0, count: 65_536)
        let count = Darwin.read(descriptor, &bytes, bytes.count)
        return count > 0 ? Data(bytes[0..<count]) : Data()
    }

    // MARK: Ending

    var name: String { process.executableURL?.lastPathComponent ?? "CLI" }

    /// The end of what the tool has written to stderr.
    var complaint: String { String(decoding: errorTail, as: UTF8.self) }

    private func ended() -> SourceError {
        meaning(of: complaint) ?? .failed(t("\(name) завершився без відповіді", "\(name) quit without an answer"))
    }

    /// What the tool's own words mean for the user, when that is clear.
    func meaning(of words: String) -> SourceError? {
        let words = words.lowercased()
        // The network goes first: its errors quote addresses like «auth…/token».
        if ["error sending request", "timed out", "connection", "dns error"].contains(where: words.contains) {
            return .failed(t("Немає зв'язку із сервісом", "No connection to the service"))
        }
        if ["unauthorized", "unauthenticated", "not authenticated", "not logged in", "log in", "login", "sign in", "token", "401"].contains(where: words.contains) {
            return .signedOut(t("Потрібно знову увійти в \(name)", "Sign in to \(name) again"))
        }
        return nil
    }

    /// Closing stdin is how these tools are asked to quit. One that does not is stopped.
    private func finish() {
        try? input.fileHandleForWriting.close()
        for step in 0..<3 where process.isRunning {
            if step == 1 { process.terminate() }
            if step == 2 { kill(process.processIdentifier, SIGKILL) }
            let limit = Date().addingTimeInterval(step == 0 ? 3 : 1)
            while process.isRunning, limit.timeIntervalSinceNow > 0 { usleep(20_000) }
        }
    }
}
