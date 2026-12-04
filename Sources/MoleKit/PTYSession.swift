import Foundation

/// A pseudo-terminal child process. Used for the few Mole flows that insist on
/// a real terminal (e.g. `mo uninstall`'s single-key confirmation). The child
/// runs in its own session so cancel() can kill the whole tree.
public final class PTYSession: @unchecked Sendable {
    public enum PTYError: Error { case openptFailed, grantFailed, spawnFailed(Int32) }

    public private(set) var isRunning = false
    public private(set) var pid: pid_t = -1

    /// Called with each output chunk (raw, may contain ANSI codes).
    public var onOutput: ((String) -> Void)?
    public var onExit: ((Int32) -> Void)?

    private let lock = NSLock()
    private var masterFd: Int32 = -1
    private var masterHandle: FileHandle?

    public init() {}

    public func start(executable: String, arguments: [String], environment: [String: String]? = nil) throws {
        let master = posix_openpt(O_RDWR | O_NOCTTY)
        guard master >= 0 else { throw PTYError.openptFailed }
        guard grantpt(master) == 0, unlockpt(master) == 0 else {
            close(master)
            throw PTYError.grantFailed
        }
        guard let slaveNamePtr = ptsname(master) else {
            close(master)
            throw PTYError.openptFailed
        }
        let slaveName = String(cString: slaveNamePtr)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        let slave = open(slaveName, O_RDWR)
        guard slave >= 0 else {
            close(master)
            posix_spawn_file_actions_destroy(&actions)
            throw PTYError.spawnFailed(errno)
        }
        posix_spawn_file_actions_adddup2(&actions, slave, STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, slave, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, slave, STDERR_FILENO)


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
        // Always pass the current environment unless an explicit one is given;
        // a NULL envp would give the child an empty environment.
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
        close(slave)
        posix_spawn_file_actions_destroy(&actions)
        posix_spawnattr_destroy(&attr)
        guard rc == 0 else {
            close(master)
            throw PTYError.spawnFailed(rc)
        }

        pid = spawned
        masterFd = master
        isRunning = true

        let handle = FileHandle(fileDescriptor: master, closeOnDealloc: true)
        masterHandle = handle
        handle.readabilityHandler = { [weak self] fh in
            self?.ingest(fh)
        }

        let childPid = spawned
        Thread {
            var status: Int32 = 0
            _ = waitpid(childPid, &status, 0)
            let code: Int32 = (status & 0x80) != 0 ? -Int32(status & 0x7f) : (status >> 8) & 0xff
            let self_ = self
            self_.masterHandle?.readabilityHandler = nil
            self_.lock.lock()
            self_.isRunning = false
            self_.lock.unlock()
            self_.onExit?(code)
        }.start()
    }

    private func ingest(_ handle: FileHandle) {
        let chunk = handle.availableData
        guard !chunk.isEmpty else { return }
        if let text = String(data: chunk, encoding: .utf8) {
            onOutput?(text)
        }
    }

    /// Writes raw bytes to the pty master (e.g. "\n" or a password + "\n").
    public func send(_ text: String) {
        guard let data = text.data(using: .utf8) else { return }
        lock.lock()
        let running = isRunning
        let fd = masterFd
        lock.unlock()
        guard running, fd >= 0 else { return }
        data.withUnsafeBytes { raw in
            _ = write(fd, raw.baseAddress, raw.count)
        }
    }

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
            let still = self.isRunning
            self.lock.unlock()
            if still { kill(-target, SIGKILL) }
        }
        masterHandle?.readabilityHandler = nil
    }

    deinit {
        masterHandle?.readabilityHandler = nil
        if isRunning, pid > 0 {
            kill(-pid, SIGKILL)
        }
    }
}