import Foundation

// MARK: - Status snapshot (`mo status --json` / `--watch` NDJSON)

public struct StatusSnapshot: Codable, Sendable {
    public struct Hardware: Codable, Sendable {
        public var model: String?
        public var cpuModel: String?
        public var totalRam: String?
        public var diskSize: String?
        public var osVersion: String?
        public var refreshRate: String?
    }

    public struct CPU: Codable, Sendable {
        public var usage: Double?
        public var perCore: [Double]?
        public var load1: Double?
        public var load5: Double?
        public var load15: Double?
        public var coreCount: Int?
        public var logicalCpu: Int?
        public var pCoreCount: Int?
        public var eCoreCount: Int?
    }

    public struct GPU: Codable, Sendable {
        public var name: String?
        public var usage: Double?
        public var memoryUsed: Int64?
        public var memoryTotal: Int64?
        public var coreCount: Int?
        public var note: String?
    }

    public struct Memory: Codable, Sendable {
        public var used: Int64?
        public var total: Int64?
        public var available: Int64?
        public var usedPercent: Double?
        public var swapUsed: Int64?
        public var swapTotal: Int64?
        public var cached: Int64?
        public var pressure: String?
    }

    public struct Disk: Codable, Sendable {
        public var mount: String?
        public var device: String?
        public var used: Int64?
        public var total: Int64?
        public var usedPercent: Double?
        public var fstype: String?
        public var external: Bool?
        public var smartStatus: String?
        public var purgeable: Int64?
    }

    public struct Network: Codable, Sendable {
        public var name: String?
        public var rxRateMbs: Double?
        public var txRateMbs: Double?
        public var ip: String?
    }

    public struct NetworkHistory: Codable, Sendable {
        public var rxHistory: [Double]?
        public var txHistory: [Double]?
    }

    public struct Battery: Codable, Sendable {
        public var percent: Int?
        public var status: String?
        public var timeLeft: String?
        public var health: String?
        public var cycleCount: Int?
        public var capacity: Int?
    }

    public struct Thermal: Codable, Sendable {
        public var cpuTemp: Double?
        public var gpuTemp: Double?
        public var batteryTemp: Double?
        public var fanSpeed: Double?
        public var fanCount: Int?
        public var systemPower: Double?
        public var adapterPower: Double?
        public var batteryPower: Double?
    }

    public struct Process: Codable, Sendable {
        public var pid: Int?
        public var ppid: Int?
        public var name: String?
        public var command: String?
        public var cpu: Double?
        public var memory: Double?
        public var memoryBytes: Int64?
    }

    public struct DiskIO: Codable, Sendable {
        public var readRate: Double?
        public var writeRate: Double?
    }

    public var collectedAt: String?
    public var host: String?
    public var platform: String?
    public var uptime: String?
    public var uptimeSeconds: Int?
    public var procs: Int?
    public var hardware: Hardware?
    public var healthScore: Int?
    public var healthScoreMsg: String?
    public var cpu: CPU?
    public var gpu: [GPU]?
    public var memory: Memory?
    public var disks: [Disk]?
    public var trashSize: Int64?
    public var trashApprox: Bool?
    public var diskIo: DiskIO?
    public var network: [Network]?
    public var networkHistory: NetworkHistory?
    public var batteries: [Battery]?
    public var thermal: Thermal?
    public var topProcesses: [Process]?

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    public static func parse(_ line: String) -> StatusSnapshot? {
        guard let data = line.data(using: .utf8) else { return nil }
        return try? decoder.decode(StatusSnapshot.self, from: data)
    }
}

// MARK: - Installed apps (`mo uninstall --list`)

public struct AppEntry: Codable, Sendable {
    public var name: String
    public var bundleId: String?
    public var source: String?
    public var uninstallName: String?
    public var path: String
    public var size: String?
}

public struct AppListParser {
    public static func parse(_ text: String) -> [AppEntry] {
        guard let data = text.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([AppEntry].self, from: data)) ?? []
    }
}

// MARK: - Disk analysis (`mo analyze --json`)

public struct AnalyzeEntry: Codable, Sendable, Identifiable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var size: Int64
    public var isDir: Bool
    public var insight: Bool?
    public var cleanable: Bool?
    public var lastAccess: String?

    public init(name: String, path: String, size: Int64, isDir: Bool,
                insight: Bool? = nil, cleanable: Bool? = nil, lastAccess: String? = nil) {
        self.name = name
        self.path = path
        self.size = size
        self.isDir = isDir
        self.insight = insight
        self.cleanable = cleanable
        self.lastAccess = lastAccess
    }
}

public struct AnalyzeLargeFile: Codable, Sendable {
    public var name: String
    public var path: String
    public var size: Int64
}

public struct AnalyzeOutput: Codable, Sendable {
    public var scanStatus: String?
    public var path: String?
    public var overview: Bool?
    public var entries: [AnalyzeEntry]?
    public var largeFiles: [AnalyzeLargeFile]?
    public var totalSize: Int64?
    public var totalFiles: Int64?

    public static func parse(_ text: String) -> AnalyzeOutput? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let data = text.data(using: .utf8) else { return nil }
        return try? decoder.decode(AnalyzeOutput.self, from: data)
    }
}

// MARK: - History (`mo history --json`)

public struct HistorySession: Codable, Sendable {
    public var command: String?
    public var runId: String?
    public var startedAt: String?
    public var endedAt: String?
    public var items: Int?
    public var size: String?
    public var operationCount: Int?
    public var failedTasks: Int?
    public var actions: [String: Int]?
}

public struct HistoryOutput: Codable, Sendable {
    public var sessions: [HistorySession]?

    public static func parse(_ text: String) -> HistoryOutput? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(HistoryOutput.self, from: data)
    }
}

// MARK: - Clean preview (`mo clean --dry-run` text + clean-list.txt)

public struct CleanEntry: Sendable, Identifiable {
    public let id = UUID()
    public var glyph: String
    public var title: String
    public var detail: String
}

public struct CleanGroup: Sendable, Identifiable {
    public let id = UUID()
    public var title: String
    public var entries: [CleanEntry]
}

public struct CleanPreview: Sendable {
    public var groups: [CleanGroup]
    public var potentialSpace: String?
    public var potentialItems: Int?
    public var rawText: String
}

public struct CleanListSection: Sendable, Identifiable {
    public let id = UUID()
    public var title: String
    public var paths: [CleanListPath]
}

public struct CleanListPath: Sendable, Identifiable {
    public let id = UUID()
    public var path: String
    public var size: String?
}

public enum CleanTextParser {
    /// Parses the human-readable dry-run output into groups/entries.
    public static func parsePreview(_ text: String) -> CleanPreview {
        var groups: [CleanGroup] = []
        var current: CleanGroup?
        var potentialSpace: String?
        var potentialItems: Int?

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("➤") {
                if let cur = current { groups.append(cur) }
                current = CleanGroup(title: String(line.dropFirst()).trimmingCharacters(in: .whitespaces), entries: [])
                continue
            }
            if line.contains("Potential space:") {
                // "Potential space: 5.25GB · 458 items"
                if let range = line.range(of: "Potential space:") {
                    let rest = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                    potentialSpace = rest.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespaces)
                    potentialItems = Int(rest.components(separatedBy: "·").last?
                        .trimmingCharacters(in: .whitespaces)
                        .replacingOccurrences(of: "items", with: "")
                        .trimmingCharacters(in: .whitespaces) ?? "")
                }
                continue
            }
            guard var cur = current else { continue }
            for glyph in ["○", "✓", "⊙"] where line.hasPrefix(glyph) {
                let rest = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                let parts = rest.components(separatedBy: "·")
                let title = parts.first ?? rest
                let detail = parts.count > 1 ? parts[1...].joined(separator: "·") : ""
                cur.entries.append(CleanEntry(glyph: String(glyph), title: title, detail: detail))
                current = cur
                break
            }
        }
        if let cur = current { groups.append(cur) }
        return CleanPreview(groups: groups, potentialSpace: potentialSpace, potentialItems: potentialItems, rawText: text)
    }

    /// Parses ~/.config/mole/clean-list.txt into sections of paths.
    public static func parseCleanList(_ text: String) -> [CleanListSection] {
        var sections: [CleanListSection] = []
        var current = CleanListSection(title: "All", paths: [])
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.hasPrefix("=== ") && line.hasSuffix(" ===") {
                if !current.paths.isEmpty { sections.append(current) }
                current = CleanListSection(
                    title: String(line.dropFirst(4).dropLast(4)),
                    paths: []
                )
                continue
            }
            if line.hasPrefix("#") || line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            // Format: "/path/to/thing  # 504KB"
            if let hashRange = line.range(of: "  # ") {
                let path = String(line[line.startIndex..<hashRange.lowerBound])
                let size = String(line[hashRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                current.paths.append(CleanListPath(path: path, size: size))
            } else if line.hasPrefix("/") {
                current.paths.append(CleanListPath(path: line, size: nil))
            }
        }
        if !current.paths.isEmpty { sections.append(current) }
        return sections
    }
}