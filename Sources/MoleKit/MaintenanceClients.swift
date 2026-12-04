import Foundation

/// Clean + optimize flows. Both CLI commands run non-interactively when their
/// stdin/stdout are pipes; sudo (when needed) comes from SudoHelper's dialog.
public enum MaintenanceClient {
    // MARK: Clean

    /// `mo clean --dry-run` — safe preview, no changes.
    /// Streams stderr debug lines (phase-level progress) when a callback is given.
    public static func cleanPreview(onDebugLine: ((String) -> Void)? = nil) async -> CleanPreview {
        guard let mo = MoleLocator.locate() else {
            return CleanPreview(groups: [], potentialSpace: nil, potentialItems: nil, rawText: "")
        }
        return await Task.detached(priority: .userInitiated) {
            let stream = ProcessStream()
            var outBuffer = ""
            let sema = DispatchSemaphore(value: 0)
            stream.onLine = { line in outBuffer += line + "\n" }
            stream.onStderrLine = { line in onDebugLine?(line) }
            stream.onExit = { _ in sema.signal() }
            do {
                try stream.start(executable: mo, arguments: ["clean", "--dry-run", "--debug"])
            } catch {
                return CleanPreview(groups: [], potentialSpace: nil, potentialItems: nil, rawText: "")
            }
            _ = sema.wait(timeout: .now() + 900)
            if outBuffer.isEmpty { stream.cancel() }
            return CleanTextParser.parsePreview(outBuffer)
        }.value
    }

    /// Detailed path list written by the dry run (~/.config/mole/clean-list.txt).
    public static func cleanListSections() -> [CleanListSection] {
        let path = NSHomeDirectory() + "/.config/mole/clean-list.txt"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return CleanTextParser.parseCleanList(text)
    }
    /// `mo clean` — real cleanup. Streams stdout lines for progress.
    /// Establishes sudo first so system-level caches are included.
    @discardableResult
    public static func runClean(
        excludedPaths: [String] = [],
        withSudo: Bool = true,
        onLine: @escaping (String) -> Void
    ) async -> Int32 {
        guard let mo = MoleLocator.locate() else { return -1 }

        // Excluded groups are protected through the whitelist file;
        // the previous whitelist is restored after the run.
        let whitelistPath = NSHomeDirectory() + "/.config/mole/whitelist"
        let previousWhitelist = (try? String(contentsOfFile: whitelistPath, encoding: .utf8)) ?? ""
        var wroteWhitelist = false
        if !excludedPaths.isEmpty {
            let dir = (whitelistPath as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            do {
                try (excludedPaths + [""]).joined(separator: "\n")
                    .write(toFile: whitelistPath, atomically: true, encoding: .utf8)
                wroteWhitelist = true
            } catch {
                onLine("白名单写入失败：\(error.localizedDescription)")
            }
        }
        defer {
            if wroteWhitelist {
                try? previousWhitelist.write(toFile: whitelistPath, atomically: true, encoding: .utf8)
            }
        }

        if withSudo {
            _ = await Task.detached(priority: .userInitiated) {
                SudoHelper.request(prompt: "Mole 清理需要管理员权限以包含系统级缓存")
            }.value
        }
        return await Task.detached(priority: .userInitiated) {
            let stream = ProcessStream()
            let sema = DispatchSemaphore(value: 0)
            var exitCode: Int32 = -1
            stream.onLine = { line in
                onLine(line)
            }
            stream.onExit = { code in
                exitCode = code
                sema.signal()
            }
            do {
                try stream.start(executable: mo, arguments: ["clean"])
            } catch {
                onLine("启动失败：\(error.localizedDescription)")
                return -1
            }
            _ = sema.wait(timeout: .now() + 1800)
            if exitCode == -1 { stream.cancel() }
            return exitCode
        }.value
    }

    // MARK: Optimize

    /// `mo optimize --dry-run` — safe preview of maintenance tasks.
    public static func optimizePreview() async -> CleanPreview {
        guard let mo = MoleLocator.locate() else {
            return CleanPreview(groups: [], potentialSpace: nil, potentialItems: nil, rawText: "")
        }
        let result = await Task.detached(priority: .userInitiated) {
            CommandRunner.run(mo, ["optimize", "--dry-run"], stdin: Data(), timeout: 300)
        }.value
        return CleanTextParser.parsePreview(result.stdoutText)
    }

    /// `mo optimize` — runs all maintenance tasks; sudo via dialog if needed.
    @discardableResult
    public static func runOptimize(onLine: @escaping (String) -> Void) async -> Int32 {
        guard let mo = MoleLocator.locate() else { return -1 }
        _ = await Task.detached(priority: .userInitiated) {
            SudoHelper.request(prompt: "系统优化需要管理员权限")
        }.value
        return await Task.detached(priority: .userInitiated) {
            let stream = ProcessStream()
            let sema = DispatchSemaphore(value: 0)
            var exitCode: Int32 = -1
            stream.onLine = { onLine($0) }
            stream.onExit = { code in
                exitCode = code
                sema.signal()
            }
            do {
                try stream.start(executable: mo, arguments: ["optimize"])
            } catch {
                onLine("启动失败：\(error.localizedDescription)")
                return -1
            }
            _ = sema.wait(timeout: .now() + 1800)
            if exitCode == -1 { stream.cancel() }
            return exitCode
        }.value
    }

    // MARK: History

    public static func history() async -> HistoryOutput? {
        guard let mo = MoleLocator.locate() else { return nil }
        let result = await Task.detached(priority: .utility) {
            CommandRunner.run(mo, ["history", "--json"], stdin: Data(), timeout: 60)
        }.value
        return HistoryOutput.parse(result.stdoutText)
    }
}