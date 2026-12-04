import Foundation

/// Reads and writes the `mo` clean whitelist at `~/.config/mole/whitelist`.
///
/// Format matches what `MaintenanceClient.runClean` writes: one protected path
/// per line with a trailing newline. Used by the Settings › Tools whitelist UI.
public enum WhitelistStore {
    public static var path: String { NSHomeDirectory() + "/.config/mole/whitelist" }

    public static func load() -> [String] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return text
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public static func save(_ paths: [String]) {
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? (paths + [""]).joined(separator: "\n")
            .write(toFile: path, atomically: true, encoding: .utf8)
    }

    @discardableResult
    public static func add(_ newPath: String) -> Bool {
        var paths = load()
        let trimmed = newPath.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !paths.contains(trimmed) else { return false }
        paths.append(trimmed)
        save(paths)
        return true
    }

    public static func remove(_ target: String) {
        save(load().filter { $0 != target })
    }
}