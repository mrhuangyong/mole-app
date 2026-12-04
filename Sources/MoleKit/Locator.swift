import Foundation

/// Locates the `mo` (Mole CLI) binary on this machine.
///
/// GUI apps do not inherit the user's shell PATH, so we probe the well-known
/// install locations plus an explicit user override stored in UserDefaults.
public enum MoleLocator {
    public static let userDefaultKey = "moleBinPath"

    public static func candidatePaths() -> [String] {
        var paths: [String] = []
        if let saved = UserDefaults.standard.string(forKey: userDefaultKey), !saved.isEmpty {
            paths.append(saved)
        }
        if let env = ProcessInfo.processInfo.environment["MOLE_BIN"], !env.isEmpty {
            paths.append(env)
        }
        paths += [
            "/opt/homebrew/bin/mo",
            "/usr/local/bin/mo",
            NSHomeDirectory() + "/.local/bin/mo",
        ]
        if let resource = Bundle.main.resourceURL {
            paths.append(resource.appendingPathComponent("mole/bin/mo").path)
        }
        return paths
    }

    /// Returns the absolute path of the `mo` binary, or nil when not found.
    public static func locate() -> String? {
        let fm = FileManager.default
        for path in candidatePaths() where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// Human-readable version string ("Mole version 1.75.0"), or nil.
    public static func version() -> String? {
        guard let mo = locate() else { return nil }
        let result = CommandRunner.run(mo, ["--version"], timeout: 15)
        guard result.exitCode == 0 else { return nil }
        let text = String(data: result.stdout, encoding: .utf8) ?? ""
        return text.split(separator: "\n").first.map(String.init)
    }
}