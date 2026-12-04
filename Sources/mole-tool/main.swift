import Foundation
import MoleKit

// Headless smoke-test CLI for MoleKit clients.

func printDivider(_ title: String) {
    print("\n=== \(title) ===")
}

let args = CommandLine.arguments

guard let mo = MoleLocator.locate() else {
    print("ERROR: mo not found in: \(MoleLocator.candidatePaths().joined(separator: ", "))")
    exit(1)
}
print("mo located at: \(mo)")
print("version: \(MoleLocator.version() ?? "unknown")")

let command = args.count > 1 ? args[1] : "help"

switch command {
case "status":
    let result = CommandRunner.run(mo, ["status", "--json"], stdin: Data(), timeout: 60)
    guard let snap = StatusSnapshot.parse(result.stdoutText) else {
        print("ERROR: could not parse status JSON")
        exit(1)
    }
    print("health: \(snap.healthScore ?? -1) (\(snap.healthScoreMsg ?? "—"))")
    print("cpu: \(snap.cpu?.usage ?? 0)% / \(snap.cpu?.coreCount ?? 0) cores")
    print("memory: \(snap.memory?.usedPercent ?? 0)%")
    print("disks: \(snap.disks?.count ?? 0)")
    print("network: \(snap.network?.count ?? 0)")
    print("batteries: \(snap.batteries?.count ?? 0)")
    print("processes: \(snap.topProcesses?.count ?? 0)")

case "watch":
    let client = StatusClient()
    client.start()
    let deadline = Date().addingTimeInterval(4)
    while Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
    }
    print("connection: \(client.connection.rawValue)")
    print("lastError: \(client.lastError ?? "nil")")
    if let snap = client.snapshot {
        print("health: \(snap.healthScore ?? -1)")
        print("cpu: \(snap.cpu?.usage ?? 0)")
        print("history samples: \(client.cpuHistory.count)")
    }
    client.stop()

case "procecho":
    let stream = ProcessStream()
    let sema = DispatchSemaphore(value: 0)
    var got: [String] = []
    stream.onLine = { line in
        got.append(line)
        sema.signal()
    }
    stream.onExit = { code in
        print("exit: \(code)")
        sema.signal()
    }
    do {
        try stream.start(executable: "/bin/echo", arguments: ["hello", "world"])
    } catch {
        print("spawn error: \(error)")
    }
    _ = sema.wait(timeout: .now() + 3)
    print("lines(\(got.count)): \(got)")

case "procwatch":
    let stream = ProcessStream()
    var count = 0
    stream.onLine = { line in
        count += 1
        if count <= 2 { print("line[\(count)]: \(line.prefix(60))") }
    }
    try? stream.start(executable: mo, arguments: ["status", "--watch", "--interval", "1s"])
    Thread.sleep(forTimeInterval: 3)
    print("total lines: \(count)")
    do {
        try stream.start(executable: mo, arguments: ["status", "--watch", "--interval", "1s"])
    } catch {
        print("spawn error: \(error)")
    }
    print("isRunning: \(stream.isRunning)")
    stream.cancel()

case "ptyecho":
    let pty = PTYSession()
    var chunks: [String] = []
    let sema = DispatchSemaphore(value: 0)
    pty.onOutput = { text in
        chunks.append(text)
        if chunks.count >= 1 { sema.signal() }
    }
    do {
        try pty.start(executable: "/bin/echo", arguments: ["pty-works"])
    } catch {
        print("pty spawn error: \(error)")
    }
    _ = sema.wait(timeout: .now() + 3)
    print("pty chunks(\(chunks.count)): \(chunks.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")")
    pty.cancel()
case "apps":
    let result = CommandRunner.run(mo, ["uninstall", "--list"], stdin: Data(), timeout: 300)
    let apps = AppListParser.parse(result.stdoutText)
    print("installed apps: \(apps.count)")
    for app in apps.prefix(10) {
        print(" - \(app.name) [\(app.source ?? "?")] \(app.size ?? "—")")
    }

case "analyze":
    let path = args.count > 2 ? args[2] : NSHomeDirectory()
    guard let output = AnalyzeOutput.parse(CommandRunner.run(mo, ["analyze", "--json", path], stdin: Data(), timeout: 900).stdoutText) else {
        print("ERROR: could not parse analyze JSON")
        exit(1)
    }
    print("path: \(output.path ?? path)")
    print("entries: \(output.entries?.count ?? 0), total: \(output.totalSize ?? 0)")
    for entry in (output.entries ?? []).sorted(by: { $0.size > $1.size }).prefix(5) {
        print(" - \(entry.name) \(entry.size) dir=\(entry.isDir)")
    }

case "history":
    let result = CommandRunner.run(mo, ["history", "--json"], stdin: Data(), timeout: 60)
    if let history = HistoryOutput.parse(result.stdoutText) {
        print("sessions: \(history.sessions?.count ?? 0)")
        for session in (history.sessions ?? []).prefix(5) {
            print(" - \(session.command ?? "?") \(session.size ?? "—") \(session.items ?? 0) items @ \(session.startedAt ?? "—")")
        }
    } else {
        print("ERROR: could not parse history JSON")
        exit(1)
    }

case "clean-preview":
    let result = CommandRunner.run(mo, ["clean", "--dry-run"], stdin: Data(), timeout: 600)
    let preview = CleanTextParser.parsePreview(result.stdoutText)
    print("groups: \(preview.groups.count)")
    print("potential: \(preview.potentialSpace ?? "—") / \(preview.potentialItems ?? 0) items")
    for group in preview.groups.prefix(8) {
        print(" ➤ \(group.title) (\(group.entries.count))")
    }
    let sections = CleanTextParser.parseCleanList(
        (try? String(contentsOfFile: NSHomeDirectory() + "/.config/mole/clean-list.txt", encoding: .utf8)) ?? ""
    )
    print("clean-list sections: \(sections.count), paths: \(sections.reduce(0) { $0 + $1.paths.count })")

case "updates":
    if let brew = BrewClient.locate() {
        var env = ProcessInfo.processInfo.environment
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        let result = CommandRunner.run(brew, ["outdated", "--json"], environment: env, timeout: 120)
        let packages = BrewOutdatedParser.parse(result.stdoutText)
        print("outdated packages: \(packages.count)")
        for pkg in packages.prefix(15) {
            let pin = pkg.pinned ? " pinned" : ""
            print(" - [\(pkg.kind.rawValue)]\(pin) \(pkg.name) \(pkg.installedVersion) → \(pkg.latestVersion)")
        }
    } else {
        print("brew not found")
    }

case "startup":
    let items = StartupItemsClient.collect()
    print("startup items: \(items.count)")
    for item in items.prefix(20) {
        var flags: [String] = []
        if !item.programExists { flags.append("program-missing") }
        if item.disabled { flags.append("disabled") }
        let suffix = flags.isEmpty ? "" : " (" + flags.joined(separator: ",") + ")"
        print(" - [\(item.source.rawValue)] \(item.label)\(suffix)")
    }

case "help", "--help", "-h":
    print("""
    usage: mole-tool <command>
      status         one-shot status snapshot summary
      apps           installed app list (first 10)
      analyze <path> analyze a directory
      history        recent maintenance sessions
      clean-preview  dry-run clean preview summary
      updates        outdated Homebrew formulae/casks
      startup        launch agents / daemons / login items
    """)

default:
    print("unknown command: \(command)")
    exit(1)
}