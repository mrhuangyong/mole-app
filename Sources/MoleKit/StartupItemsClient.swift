import Foundation

// MARK: - Startup / login items

/// A launch agent, launch daemon, or classic login item found on this machine.
public struct StartupItem: Sendable, Identifiable {
    public enum Source: String, Sendable {
        /// ~/Library/LaunchAgents
        case userLaunchAgent
        /// /Library/LaunchAgents
        case systemLaunchAgent
        /// /Library/LaunchDaemons
        case systemLaunchDaemon
        /// Classic login items reported by System Events.
        case loginItem
    }

    public var id: String { source.rawValue + ":" + (path.isEmpty ? label : path) }
    /// Plist `Label`, or the login item's display name.
    public var label: String
    /// Absolute plist path; empty for classic login items.
    public var path: String
    public var source: Source
    /// `Program` or first `ProgramArguments` entry; empty when unknown.
    public var program: String
    public var runAtLoad: Bool
    public var disabled: Bool
    /// Whether the referenced program still exists (false ⇒ "broken" item).
    public var programExists: Bool

    public init(label: String, path: String, source: Source, program: String,
                runAtLoad: Bool, disabled: Bool, programExists: Bool) {
        self.label = label
        self.path = path
        self.source = source
        self.program = program
        self.runAtLoad = runAtLoad
        self.disabled = disabled
        self.programExists = programExists
    }
}

/// Read-only inventory of startup items.
///
/// The official Mole app additionally reads BTM (`sfltool dumpbtm`, needs root)
/// and offers enable/disable controls; this clone covers the read-only plist +
/// login-item scan for P0 and leaves management / BTM to a later phase.
public enum StartupItemsClient {
    public static func list() async -> [StartupItem] {
        await Task.detached(priority: .userInitiated) { collect() }.value
    }

    public static func collect() -> [StartupItem] {
        var items: [StartupItem] = []
        let home = NSHomeDirectory()
        items += scanDir(home + "/Library/LaunchAgents", source: .userLaunchAgent)
        items += scanDir("/Library/LaunchAgents", source: .systemLaunchAgent)
        items += scanDir("/Library/LaunchDaemons", source: .systemLaunchDaemon)
        items += classicLoginItems()
        return items.sorted {
            $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
        }
    }

    static func scanDir(_ dir: String, source: StartupItem.Source) -> [StartupItem] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil
        ) else { return [] }

        var items: [StartupItem] = []
        for url in urls where url.pathExtension == "plist" {
            guard let data = try? Data(contentsOf: url),
                  let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                  let dict = obj as? [String: Any] else { continue }

            let label = (dict["Label"] as? String)
                ?? url.deletingPathExtension().lastPathComponent
            let program = (dict["Program"] as? String)
                ?? ((dict["ProgramArguments"] as? [String])?.first ?? "")
            let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
            let disabled = (dict["Disabled"] as? Bool) ?? false
            let programExists = program.isEmpty ? true : fm.fileExists(atPath: program)

            items.append(StartupItem(
                label: label, path: url.path, source: source, program: program,
                runAtLoad: runAtLoad, disabled: disabled, programExists: programExists
            ))
        }
        return items
    }

    /// Best-effort classic login items via System Events. Returns [] when the
    /// automation permission is denied or the API is unavailable.
    static func classicLoginItems() -> [StartupItem] {
        let script = "tell application \"System Events\" to get the name of every login item"
        let result = CommandRunner.run("/usr/bin/osascript", ["-e", script], timeout: 15)
        guard result.exitCode == 0 else { return [] }
        let text = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return text.components(separatedBy: ", ").map { name in
            StartupItem(
                label: name.trimmingCharacters(in: .whitespaces),
                path: "", source: .loginItem, program: "",
                runAtLoad: true, disabled: false, programExists: true
            )
        }.filter { !$0.label.isEmpty }
    }
}