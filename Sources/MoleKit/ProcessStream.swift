import Foundation

/// Spawns a child process in its own session (setsid) and streams stdout/stderr
/// line-by-line. Because the child leads a new process group, `cancel()` can
/// kill the whole tree with `kill(-pid, ...)`.
public final class ProcessStream: @unchecked Sendable {
    public enum StreamError: Error { case spawnFailed(Int32), alreadyRunning }

    public private(set) var isRunning = false
    public private(set) var pid: pid_t = -1

    public var onLine: ((String) -> Void)?
    public var onStderrLine: ((String) -> Void)?
    public var onExit: ((Int32) -> Void)?

    private let lock = NSLock()
    private var outHandle: FileHandle?
    private var errHandle: FileHandle?
    private var outBuffer = Data()
    private var errBuffer = Data()

    public init() {}

    public func start(executable: String, arguments: [String], environment: [String: String]? = nil) throws {
        lock.lock()
        if isRunning { lock.unlock(); throw StreamError.alreadyRunning }
        outBuffer = Data()
        errBuffer = Data()
        lock.unlock()

        var outFds = [Int32](repeating: 0, count: 2)
        var errFds = [Int32](repeating: 0, count: 2)
        guard pipe(&outFds) == 0, pipe(&errFds) == 0 else {
            throw StreamError.spawnFailed(errno)
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, outFds[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, errFds[1], STDERR_FILENO)

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        var flags: Int16 = Int16(POSIX_SPAWN_SETSID)
        posix_spawnattr_setflags(&attr, flags)

        let argv: [String] = [executable] + arguments
        var cArgs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        defer { cArgs.forEach { free($0) } }

        var envp: [UnsafeMutablePointer<CChar>?]?
        var ownedEnv: [UnsafeMutablePointer<CChar>?] = []
        defer { ownedEnv.forEach { free($0) } }
        // posix_spawn with a NULL envp gives the child an EMPTY environment,
        // which makes the mo bash script abort on unbound $HOME. Always pass
        // the current environment unless an explicit one is provided.
        let effectiveEnv = environment ?? ProcessInfo.processInfo.environment
        envp = effectiveEnv.map { key, value in
            let item = strdup("\(key)=\(value)")
            ownedEnv.append(item)
            return item
        } + [nil]

        var spawned: pid_t = 0
        var rc: Int32 = -1
        cArgs.withUnsafeBufferPointer { argBuf in
            if let envp {
                envp.withUnsafeBufferPointer { envBuf in
                    rc = posix_spawn(&spawned, executable, &actions, &attr, argBuf.baseAddress, envBuf.baseAddress)
                }
            } else {
                rc = posix_spawn(&spawned, executable, &actions, &attr, argBuf.baseAddress, nil)
            }
        }
        posix_spawn_file_actions_destroy(&actions)
        posix_spawnattr_destroy(&attr)

        close(outFds[1])
        close(errFds[1])
        guard rc == 0 else {
            close(outFds[0])
            close(errFds[0])
            throw StreamError.spawnFailed(rc)
        }

        pid = spawned
        isRunning = true

        let out = FileHandle(fileDescriptor: outFds[0], closeOnDealloc: true)
        let err = FileHandle(fileDescriptor: errFds[0], closeOnDealloc: true)
        outHandle = out
        errHandle = err

        out.readabilityHandler = { [weak self] handle in
            self?.ingest(handle: handle, which: .out)
        }
        err.readabilityHandler = { [weak self] handle in
            self?.ingest(handle: handle, which: .err)
        }

        // Reap the child on a dedicated thread so onExit fires once.
        let childPid = spawned
        Thread {
            var status: Int32 = 0
            _ = waitpid(childPid, &status, 0)
            let code: Int32
            if status & 0x80 != 0 {
                code = -Int32(status & 0x7f)
            } else {
                code = (status >> 8) & 0xff
            }
            let self_ = self
            self_.outHandle?.readabilityHandler = nil
            self_.errHandle?.readabilityHandler = nil
            self_.lock.lock()
            self_.isRunning = false
            self_.lock.unlock()
            self_.onExit?(code)
        }.start()
    }

    private enum Which { case out, err }

    private func ingest(handle: FileHandle, which: Which) {
        let chunk = handle.availableData
        guard !chunk.isEmpty else { return }
        lock.lock()
        switch which {
        case .out: outBuffer.append(chunk)
        case .err: errBuffer.append(chunk)
        }
        let lines: [String]
        switch which {
        case .out: lines = drain(&outBuffer)
        case .err: lines = drain(&errBuffer)
        }
        lock.unlock()
        for line in lines {
            switch which {
            case .out: onLine?(line)
            case .err: onStderrLine?(line)
            }
        }
    }

    private func drain(_ buffer: inout Data) -> [String] {
        var lines: [String] = []
        while let idx = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<idx)
            buffer.removeSubrange(buffer.startIndex...idx)
            if let line = String(data: lineData, encoding: .utf8) {
                lines.append(line.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
            }
        }
        return lines
    }

    /// Sends SIGTERM to the child's whole process group, then SIGKILL if needed.
    public func cancel() {
        lock.lock()
        let target = pid
        let running = isRunning
        lock.unlock()
        guard running, target > 0 else { return }
        kill(-target, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stillRunning = self.isRunning
            self.lock.unlock()
            if stillRunning { kill(-target, SIGKILL) }
        }
        outHandle?.readabilityHandler = nil
        errHandle?.readabilityHandler = nil
    }

    deinit {
        outHandle?.readabilityHandler = nil
        errHandle?.readabilityHandler = nil
        if isRunning, pid > 0 {
            kill(-pid, SIGKILL)
        }
    }
}