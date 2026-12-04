import Foundation

/// Disk analysis via `mo analyze --json`, with a short in-memory cache so
/// navigating back and forth does not rescan.
public enum AnalyzeClient {
    private struct Cached {
        let date: Date
        let output: AnalyzeOutput
    }

    private static let cache = NSCache<NSString, CachedBox>()
    private static let ttl: TimeInterval = 30

    private final class CachedBox: NSObject {
        let date: Date
        let output: AnalyzeOutput
        init(date: Date, output: AnalyzeOutput) {
            self.date = date
            self.output = output
        }
    }

    public static func scan(path: String, force: Bool = false) async -> AnalyzeOutput? {
        let key = path as NSString
        if !force, let cached = cache.object(forKey: key), Date().timeIntervalSince(cached.date) < ttl {
            return cached.output
        }
        guard let mo = MoleLocator.locate() else { return nil }
        let result = await Task.detached(priority: .userInitiated) {
            CommandRunner.run(mo, ["analyze", "--json", path], stdin: Data(), timeout: 900)
        }.value
        guard let output = AnalyzeOutput.parse(result.stdoutText) else { return nil }
        cache.setObject(CachedBox(date: Date(), output: output), forKey: key)
        return output
    }

    public static func invalidate(path: String) {
        cache.removeObject(forKey: path as NSString)
    }
}

/// Best-effort metadata probes for installed apps (size, version, dates).
public enum AppInfoProbe {
    /// `du -sk` size in bytes; nil on failure.
    public static func sizeBytes(path: String) async -> Int64? {
        let result = await Task.detached(priority: .utility) {
            CommandRunner.run("/usr/bin/du", ["-sk", path], stdin: Data(), timeout: 30)
        }.value
        guard result.ok else { return nil }
        let text = result.stdoutText
        guard let first = text.split(separator: "\t").first,
              let kb = Int64(first.trimmingCharacters(in: .whitespaces)) else { return nil }
        return kb * 1024
    }

    /// CFBundleShortVersionString from the app bundle.
    public static func version(at path: String) -> String? {
        let fm = FileManager.default
        let candidates = [
            path + "/Contents/Info.plist",
            path + "/Info.plist",
        ]
        for plistPath in candidates where fm.fileExists(atPath: plistPath) {
            guard let data = fm.contents(atPath: plistPath),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                continue
            }
            if let v = plist["CFBundleShortVersionString"] as? String, !v.isEmpty { return v }
        }
        return nil
    }

    /// Bundle creation date as a proxy for install date.
    public static func installDate(at path: String) -> Date? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return attrs?[.creationDate] as? Date
    }

    /// Spotlight last-used date; nil when Spotlight has no record.
    public static func lastUsed(path: String) async -> Date? {
        let result = await Task.detached(priority: .utility) {
            CommandRunner.run("/usr/bin/mdls", ["-name", "kMDItemLastUsedDate", path], stdin: Data(), timeout: 10)
        }.value
        guard result.ok else { return nil }
        let text = result.stdoutText
        guard let range = text.range(of: "= ") else { return nil }
        let value = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if value == "(null)" || value.isEmpty { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: value)
    }
}