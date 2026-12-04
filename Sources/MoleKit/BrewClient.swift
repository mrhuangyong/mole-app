import Foundation

// MARK: - Homebrew outdated packages (`brew outdated --json`)

/// One outdated Homebrew formula or cask.
public struct BrewOutdatedPackage: Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case formula
        case cask
    }

    public var id: String { "\(kind.rawValue):\(name)" }
    public var name: String
    /// The currently installed version (last entry of `installed_versions`).
    public var installedVersion: String
    /// The newest version available from the tap.
    public var latestVersion: String
    public var kind: Kind
    public var pinned: Bool
}

public enum BrewOutdatedParser {
    private struct RawItem: Codable, Sendable {
        var name: String
        var installedVersions: [String]?
        var currentVersion: String?
        var pinned: Bool?
    }

    private struct RawOutput: Codable, Sendable {
        var formulae: [RawItem]?
        var casks: [RawItem]?
    }

    /// Parses `brew outdated --json`. Accepts the `{formulae, casks}` object
    /// (current schema) and, defensively, a bare array of packages.
    public static func parse(_ text: String) -> [BrewOutdatedPackage] {
        guard let data = text.data(using: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        if let out = try? decoder.decode(RawOutput.self, from: data) {
            var result: [BrewOutdatedPackage] = []
            result += (out.formulae ?? []).map { map($0, kind: .formula) }
            result += (out.casks ?? []).map { map($0, kind: .cask) }
            return result
        }
        if let items = try? decoder.decode([RawItem].self, from: data) {
            return items.map { map($0, kind: .formula) }
        }
        return []
    }

    private static func map(_ item: RawItem, kind: BrewOutdatedPackage.Kind) -> BrewOutdatedPackage {
        BrewOutdatedPackage(
            name: item.name,
            installedVersion: item.installedVersions?.last ?? "",
            latestVersion: item.currentVersion ?? "",
            kind: kind,
            pinned: item.pinned ?? false
        )
    }
}

// MARK: - Client

/// Wraps the `brew` CLI for the Software page "Updates" segment.
///
/// The official Mole app integrates several update channels; this clone covers
/// the Homebrew one (formula + cask) via `brew outdated` / `brew upgrade`.
public enum BrewClient {
    /// Absolute path of the `brew` binary, or nil when Homebrew is absent.
    public static func locate() -> String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let prefix = ProcessInfo.processInfo.environment["HOMEBREW_PREFIX"], !prefix.isEmpty {
            candidates.append(prefix + "/bin/brew")
        }
        candidates += ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Lists outdated formulae and casks. Returns [] when brew is missing or
    /// the command fails (e.g. offline), so the UI can show an empty state.
    public static func outdated(timeout: TimeInterval = 120) async -> [BrewOutdatedPackage] {
        guard let brew = locate() else { return [] }
        var env = ProcessInfo.processInfo.environment
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        let result = await Task.detached(priority: .userInitiated) {
            CommandRunner.run(brew, ["outdated", "--json"], environment: env, timeout: timeout)
        }.value
        guard result.exitCode == 0 else { return [] }
        return BrewOutdatedParser.parse(result.stdoutText)
    }

    /// Runs `brew upgrade` (all outdated packages). Callers must gate this
    /// behind an explicit confirmation in the UI. Returns the exit code.
    @discardableResult
    public static func upgradeAll(timeout: TimeInterval = 1800) async -> Int32 {
        guard let brew = locate() else { return -1 }
        var env = ProcessInfo.processInfo.environment
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        let result = await Task.detached(priority: .userInitiated) {
            CommandRunner.run(brew, ["upgrade"], environment: env, timeout: timeout)
        }.value
        return result.exitCode
    }
}