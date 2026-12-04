import Foundation

/// Establishes a cached sudo session the same way the Mole CLI's GUI mode does:
/// a native password dialog (osascript), then `sudo -S -v`. The password is
/// only piped to sudo's stdin and never stored.
public enum SudoHelper {
    public static func hasCachedSession() -> Bool {
        CommandRunner.run("/usr/bin/sudo", ["-n", "true"], timeout: 10).ok
    }

    /// Shows a native dialog and caches a sudo session. Returns true on success.
    @discardableResult
    public static func request(prompt: String = "Mole 需要管理员权限以完成系统级维护") -> Bool {
        if hasCachedSession() { return true }
        let escaped = prompt
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "display dialog \"\(escaped)\" default answer \"\" with title \"Mole\" with icon caution with hidden answer"
        let dialog = CommandRunner.run("/usr/bin/osascript", ["-e", script], timeout: 180)
        guard dialog.ok else { return false }
        let password = dialog.stdoutText
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !password.isEmpty else { return false } // user cancelled
        let sudo = CommandRunner.run(
            "/usr/bin/sudo",
            ["-S", "-p", "", "-v"],
            stdin: Data((password + "\n").utf8),
            timeout: 30
        )
        return sudo.ok
    }
}