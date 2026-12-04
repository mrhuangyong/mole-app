import Foundation

/// Drives `mo uninstall <names…>` over a PTY so the single-key confirmation
/// ("Enter confirm, ESC cancel") can be answered programmatically. If a sudo
/// password prompt still appears (no cached session), the optional callback
/// supplies it through a native dialog.
public enum UninstallClient {
    public struct Result: Sendable {
        public var exitCode: Int32
        public var output: String
        public var confirmed: Bool
    }

    /// Removes ANSI escape sequences so pattern matching is reliable.
    public static func stripANSI(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\u{1B}[=>]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\u{1B}", with: "")
        return s
    }

    @discardableResult
    public static func uninstall(
        names: [String],
        onOutput: ((String) -> Void)? = nil,
        onPasswordRequired: ((String) -> String?)? = nil,
        timeout: TimeInterval = 1800
    ) async -> Result {
        guard let mo = MoleLocator.locate() else {
            return Result(exitCode: -1, output: "mo not found", confirmed: false)
        }
        let session = PTYSession()
        let lock = NSLock()
        var sanitized = ""
        var confirmed = false
        var passwordSent = false
        let sema = DispatchSemaphore(value: 0)
        var exitCode: Int32 = -1

        session.onOutput = { chunk in
            onOutput?(chunk)
            let clean = stripANSI(chunk)
            lock.lock()
            sanitized += clean
            let text = sanitized
            var shouldConfirm = false
            var shouldPassword = false
            if !confirmed && (text.contains("confirm, ESC cancel") || text.contains("Enter confirm")) {
                shouldConfirm = true
                confirmed = true
            }
            if !passwordSent && text.contains("Password:") {
                shouldPassword = true
                passwordSent = true
            }
            lock.unlock()
            if shouldConfirm {
                session.send("\n")
            }
            if shouldPassword, let onPasswordRequired {
                if let password = onPasswordRequired("该应用需要管理员权限才能卸载") {
                    session.send(password + "\n")
                } else {
                    session.send("\u{1B}") // ESC cancels
                }
            }
        }
        session.onExit = { code in
            exitCode = code
            sema.signal()
        }

        do {
            try session.start(executable: mo, arguments: ["uninstall"] + names)
        } catch {
            return Result(exitCode: -1, output: "PTY 启动失败：\(error.localizedDescription)", confirmed: false)
        }

        _ = sema.wait(timeout: .now() + timeout)
        if exitCode == -1 { session.cancel() }
        lock.lock()
        let finalOutput = sanitized
        let didConfirm = confirmed
        lock.unlock()
        return Result(exitCode: exitCode, output: finalOutput, confirmed: didConfirm)
    }

    /// Dry-run preview for one or more apps (safe, non-PTY).
    public static func preview(names: [String]) async -> String {
        guard let mo = MoleLocator.locate() else { return "" }
        let result = await Task.detached(priority: .userInitiated) {
            CommandRunner.run(mo, ["uninstall", "--dry-run"] + names, stdin: Data(), timeout: 600)
        }.value
        return stripANSI(result.stdoutText)
    }
}