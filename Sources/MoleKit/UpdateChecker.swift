import Foundation

// MARK: - GitHub release model

/// A GitHub release, trimmed to what the update check needs.
public struct GitHubRelease: Codable, Sendable {
    public var tagName: String
    public var releaseName: String?
    public var htmlUrl: String
    public var publishedAt: String?
    public var body: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case releaseName = "name"
        case htmlUrl = "html_url"
        case publishedAt = "published_at"
        case body
    }
}

public enum MoleUpdateState: Sendable, Equatable {
    case upToDate
    case available(latest: String)
    case currentIsNewer
}

// MARK: - Checker

/// Checks whether a newer `mo` CLI is published on GitHub Releases.
///
/// The official Mole app self-updates via Sparkle (`mole.fit/appcast.xml`);
/// this open-source clone does a lightweight GitHub Releases lookup instead,
/// cached in UserDefaults for an hour to stay under the unauthenticated rate
/// limit and to degrade gracefully when the API is unreachable.
public enum UpdateChecker {
    public static let repo = "tw93/Mole"

    private static let cacheKey = "moleUpdateCheckerCache"
    private static let cacheTTL: TimeInterval = 3600

    public enum UpdateError: Error {
        case http(Int)
        case decoding
    }

    /// Returns the latest release. Uses a fresh cache when available; falls
    /// back to a stale cache when the network fails; throws only when neither
    /// the network nor any cache is usable.
    public static func latestRelease(useCache: Bool = true) async throws -> GitHubRelease {
        if useCache, let cached = readCache(), isFresh(cached.time) {
            return cached.release
        }
        do {
            let release = try await fetch()
            writeCache(release)
            return release
        } catch {
            if let cached = readCache() { return cached.release }
            throw error
        }
    }

    private static func fetch() async throws -> GitHubRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw UpdateError.decoding
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateError.decoding }
        guard http.statusCode == 200 else { throw UpdateError.http(http.statusCode) }
        guard let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else {
            throw UpdateError.decoding
        }
        return release
    }

    /// Compares a release tag (e.g. "v1.76.0") against the installed version
    /// (e.g. "1.75.0"), ignoring a leading "v" and comparing numeric segments.
    public static func compare(latestTag: String, currentVersion: String) -> MoleUpdateState {
        let latest = normalize(latestTag)
        let current = normalize(currentVersion)
        let order = compareVersions(latest, current)
        if order > 0 { return .available(latest: latestTag) }
        if order < 0 { return .currentIsNewer }
        return .upToDate
    }

    static func normalize(_ version: String) -> String {
        var s = version.trimmingCharacters(in: .whitespaces)
        if s.first == "v" || s.first == "V" { s.removeFirst() }
        return s
    }

    static func compareVersions(_ a: String, _ b: String) -> Int {
        let pa = a.split(whereSeparator: { !$0.isNumber }).map { Int($0) ?? 0 }
        let pb = b.split(whereSeparator: { !$0.isNumber }).map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    // MARK: Cache

    private struct CacheEntry: Codable {
        var release: GitHubRelease
        var time: TimeInterval
    }

    private static func readCache() -> CacheEntry? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(CacheEntry.self, from: data)
    }

    private static func isFresh(_ time: TimeInterval) -> Bool {
        Date().timeIntervalSince1970 - time < cacheTTL
    }

    private static func writeCache(_ release: GitHubRelease) {
        let entry = CacheEntry(release: release, time: Date().timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(entry) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}