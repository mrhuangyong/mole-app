import SwiftUI
import MoleKit
import AppKit

struct StatusView: View {
    @ObservationIgnored private let services = AppServices.shared
    @State private var detailProc: StatusSnapshot.Process?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let error = services.status.lastError, services.status.connection == .error {
                    Text(error)
                        .foregroundStyle(.orange)
                        .padding()
                }
                cardsGrid
                processTable
            }
            .padding(20)
        }
    }

    private var snap: StatusSnapshot? { services.status.snapshot }

    private var cardsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14)], spacing: 14) {
            healthCard
            cpuCard
            gpuCard
            memoryCard
            batteryCard
            diskCard
            networkCard
            fanCard
        }
    }

    private var healthCard: some View {
        StatCard(title: "健康度", icon: "sun.max.fill", chip: snap?.hardware?.cpuModel,
                 chipColor: Color(red: 0.4, green: 0.8, blue: 0.6)) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    BigValue(value: "\(snap?.healthScore ?? 0)")
                    Text(healthMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 8)
                    Text("已运行 \(snap?.uptime ?? "—")")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Spacer()
                Text("🌞").font(.system(size: 44))
            }
        }
    }

    private var healthMessage: String {
        guard let msg = snap?.healthScoreMsg else { return "采集中…" }
        let map: [String: String] = [
            "Excellent": "很好",
            "Good": "良好",
            "Fair": "一般",
            "Poor": "较差",
        ]
        for (key, value) in map where msg.hasPrefix(key) {
            if msg.count > key.count {
                return value + " · " + msg.dropFirst(key.count).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            }
            return value
        }
        return msg
    }

    private var cpuCard: some View {
        StatCard(title: "CPU", icon: "cpu", chip: tempChip(snap?.thermal?.cpuTemp),
                 chipColor: Color(red: 0.9, green: 0.7, blue: 0.4)) {
            VStack(alignment: .leading, spacing: 8) {
                BigValue(value: "\(Int(snap?.cpu?.usage ?? 0))", unit: "%")
                CoreBars(values: snap?.cpu?.perCore ?? [])
                    .frame(height: 34)
                Text("低负载 · \(snap?.cpu?.coreCount ?? 0) 核 · 平均负载 \(String(format: "%.1f", snap?.cpu?.load1 ?? 0))")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private var gpuCard: some View {
        StatCard(title: "GPU", icon: "display", chip: tempChip(snap?.thermal?.gpuTemp),
                 chipColor: Color(red: 0.9, green: 0.7, blue: 0.4)) {
            VStack(alignment: .leading, spacing: 8) {
                if let usage = snap?.gpu?.first?.usage, usage >= 0 {
                    BigValue(value: "\(Int(usage))", unit: "%")
                    Sparkline(values: [usage], lineColor: Color(red: 0.9, green: 0.6, blue: 0.3))
                        .frame(height: 30)
                } else {
                    BigValue(value: "—", color: .white.opacity(0.5))
                    Text("GPU 利用率不可用")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Text("高负载 · \(snap?.gpu?.first?.coreCount ?? 0) 核")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private var memoryCard: some View {
        StatCard(title: "内存", icon: "memorychip",
                 chip: pressureChip,
                 chipColor: pressureColor) {
            VStack(alignment: .leading, spacing: 8) {
                BigValue(value: "\(Int(snap?.memory?.usedPercent ?? 0))", unit: "%")
                Sparkline(values: services.status.memHistory, lineColor: Color(red: 0.95, green: 0.8, blue: 0.4))
                    .frame(height: 30)
                Text("\(SizeFormat.string(from: snap?.memory?.used ?? 0)) · 交换空间 \(SizeFormat.string(from: snap?.memory?.swapUsed ?? 0))")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private var pressureChip: String {
        switch snap?.memory?.pressure {
        case "normal": return "压力正常"
        case "warning": return "压力偏高"
        case "critical": return "压力严重"
        default: return "—"
        }
    }

    private var pressureColor: Color {
        switch snap?.memory?.pressure {
        case "warning": return .orange
        case "critical": return .red
        default: return Color(red: 0.4, green: 0.8, blue: 0.6)
        }
    }

    private var batteryCard: some View {
        StatCard(title: "电池", icon: "battery.100",
                 chip: battery.map { "循环 \($0.cycleCount ?? 0) 次" },
                 chipColor: Color(red: 0.4, green: 0.8, blue: 0.6)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    BigValue(value: "\(battery?.percent ?? 0)", unit: "%")
                    if let power = snap?.thermal?.adapterPower, power > 0 {
                        Text("⚡️ \(Int(power))W")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(red: 0.4, green: 0.8, blue: 0.6))
                    }
                }
                if let b = battery {
                    Text("\(b.health ?? "—") · \(b.status ?? "")\(b.timeLeft.map { " · 剩余 \($0)" } ?? "")")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
                if let power = snap?.thermal?.batteryPower {
                    Text(power > 0 ? "正在充电 \(String(format: "%.1f", power))W" : "使用电池供电")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
    }

    private var battery: StatusSnapshot.Battery? { snap?.batteries?.first }

    private var diskCard: some View {
        StatCard(title: "可用空间", icon: "internaldrive",
                 chip: disk.map { SizeFormat.string(from: $0.total ?? 0) }) {
            VStack(alignment: .leading, spacing: 8) {
                BigValue(value: freeGB, unit: "GB")
                ProgressBar(fraction: usedFraction)
                Text("已用 \(SizeFormat.string(from: disk?.used ?? 0)) · \(Int((snap?.memory?.usedPercent ?? 0) * 0 + (disk?.usedPercent ?? 0)))%")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private var disk: StatusSnapshot.Disk? { snap?.disks?.first(where: { $0.mount == "/" }) ?? snap?.disks?.first }
    private var freeGB: String {
        guard let disk else { return "—" }
        let free = max((disk.total ?? 0) - (disk.used ?? 0), 0)
        return String(format: "%.0f", Double(free) / 1_000_000_000)
    }
    private var usedFraction: Double {
        guard let disk, let total = disk.total, total > 0 else { return 0 }
        return Double(disk.used ?? 0) / Double(total)
    }

    private var networkCard: some View {
        StatCard(title: "网络", icon: "globe", chip: "Wi-Fi") {
            VStack(alignment: .leading, spacing: 8) {
                BigValue(value: String(format: "%.1f", rxRate), unit: "MB/s")
                Sparkline(values: services.status.rxHistory, lineColor: Color(red: 0.4, green: 0.6, blue: 0.95))
                    .frame(height: 30)
                Text("上传 \(String(format: "%.0f", txRate * 1000)) KB/s")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private var rxRate: Double {
        (snap?.network?.first(where: { $0.name == "en0" }) ?? snap?.network?.first)?.rxRateMbs ?? 0
    }
    private var txRate: Double {
        (snap?.network?.first(where: { $0.name == "en0" }) ?? snap?.network?.first)?.txRateMbs ?? 0
    }

    private var fanCard: some View {
        StatCard(title: "风扇", icon: "fanblades") {
            VStack(alignment: .leading, spacing: 8) {
                let rpm = snap?.thermal?.fanSpeed ?? 0
                BigValue(value: rpm > 0 ? "\(Int(rpm))" : "—", unit: rpm > 0 ? "RPM" : nil)
                HStack(spacing: 8) {
                    fanButton("自动", active: true)
                    fanButton("降温", active: false)
                    fanButton("强冷", active: false)
                }
                Text(rpm > 0 ? "由系统自动调节" : "本机未提供风扇读数")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    private func fanButton(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(active ? .black.opacity(0.8) : .white.opacity(0.6))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(active ? .white : Color.white.opacity(0.1)))
    }

    private func tempChip(_ temp: Double?) -> String? {
        guard let temp, temp > 0 else { return nil }
        return "\(Int(temp))°C"
    }

    // MARK: Processes

    private var processTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("名称 (\(snap?.topProcesses?.count ?? 0))")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("内存").frame(width: 90, alignment: .trailing)
                Text("% CPU").frame(width: 90, alignment: .trailing)
                Text("PID").frame(width: 70, alignment: .trailing)
                Text("").frame(width: 30)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.5))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider().overlay(Color.white.opacity(0.08))

            ForEach(snap?.topProcesses?.prefix(12) ?? [], id: \.pid) { proc in
                HStack {
                    HStack(spacing: 10) {
                        if let icon = icon(for: proc.name) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 20, height: 20)
                        }
                        Text(proc.name ?? "—")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(SizeFormat.string(from: proc.memoryBytes ?? 0))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 90, alignment: .trailing)
                    Text(String(format: "%.1f", proc.cpu ?? 0))
                        .font(.system(size: 12, weight: (proc.cpu ?? 0) > 100 ? .bold : .regular))
                        .foregroundStyle((proc.cpu ?? 0) > 100 ? .red : .white.opacity(0.7))
                        .frame(width: 90, alignment: .trailing)
                    Text("\(proc.pid ?? 0)")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 70, alignment: .trailing)
                    Menu {
                        if let pid = proc.pid {
                            Button("结束进程") {
                                kill(pid_t(pid), SIGTERM)
                            }
                        }
                        if let name = proc.name {
                            Button("在 Finder 中显示") {
                                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: "/Applications")
                                _ = name
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 30)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
                .onTapGesture { detailProc = proc }
                Divider().overlay(Color.white.opacity(0.05))
            }
        }
        .card()
        .sheet(isPresented: Binding(
            get: { detailProc != nil },
            set: { if !$0 { detailProc = nil } }
        )) {
            if let proc = detailProc {
                ProcessDetailSheet(proc: proc)
            }
        }
    }

    private func icon(for name: String?) -> NSImage? {
        guard let name else { return nil }
        let apps = NSWorkspace.shared.runningApplications
        if let app = apps.first(where: { $0.localizedName == name }),
           let path = app.bundleURL?.path {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }

// MARK: - Process detail sheet

struct ProcessDetailSheet: View {
    let proc: StatusSnapshot.Process
    @Environment(\.dismiss) private var dismiss

    struct Detail {
        var user: String?
        var ppid: Int?
        var started: String?
        var command: String?
        var executable: String?
        var children: [Int] = []
        var ports: [String] = []
        var threads: Int?
    }

    @State private var detail: Detail?
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let icon = iconForProc() {
                    Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                }
                Text(proc.name ?? "—")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            Divider().overlay(Color.white.opacity(0.08))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("PID \(proc.pid ?? 0) · CPU \(String(format: "%.1f", proc.cpu ?? 0))% · MEM \(SizeFormat.string(from: proc.memoryBytes ?? 0))")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                    if loading {
                        ProgressView().padding()
                    } else if let d = detail {
                        field("用户", d.user ?? "—")
                        field("父进程", d.ppid.map { "launchd \($0)" } ?? "—")
                        field("启动时间", d.started ?? "—")
                        field("线程数", d.threads.map(String.init) ?? "—")
                        field("子进程", d.children.isEmpty ? "无" : "\(d.children.count) 个")
                        if !d.ports.isEmpty {
                            field("监听端口", d.ports.joined(separator: ", "))
                        }
                        if let cmd = d.command {
                            Text("命令")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                            Text(cmd)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.7))
                                .textSelection(.enabled)
                        }
                        if let exe = d.executable {
                            Text("可执行文件")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                            Text(exe)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.7))
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(16)
            }
            Divider().overlay(Color.white.opacity(0.08))
            HStack(spacing: 10) {
                Button("复制摘要") { copySummary() }
                Button("在访达中显示") { revealInFinder() }
                Spacer()
                Button("终止") { signal(SIGTERM) }
                Button("强制退出") { signal(SIGKILL) }
                    .tint(.red)
            }
            .buttonStyle(.bordered)
            .padding(14)
        }
        .frame(width: 560, height: 620)
        .task { await load() }
    }

    private func field(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 70, alignment: .leading)
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.8))
            Spacer()
        }
    }

    private func load() async {
        guard let pid = proc.pid else { loading = false; return }
        let pidStr = String(pid)
        let basic = await Task.detached(priority: .utility) {
            CommandRunner.run("/bin/ps", ["-p", pidStr, "-o", "ppid=,user=,lstart="], stdin: Data(), timeout: 10).stdoutText
        }.value
        let command = await Task.detached(priority: .utility) {
            CommandRunner.run("/bin/ps", ["-p", pidStr, "-o", "command="], stdin: Data(), timeout: 10).stdoutText
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
        let executable = await Task.detached(priority: .utility) {
            CommandRunner.run("/bin/ps", ["-p", pidStr, "-o", "comm="], stdin: Data(), timeout: 10).stdoutText
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
        let children = await Task.detached(priority: .utility) {
            CommandRunner.run("/usr/bin/pgrep", ["-P", pidStr], stdin: Data(), timeout: 10).stdoutText
                .split(separator: "\n").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        }.value
        let ports: [String] = await Task.detached(priority: .utility) {
            let text = CommandRunner.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-p", pidStr], stdin: Data(), timeout: 8).stdoutText
            var result: [String] = []
            for line in text.split(separator: "\n") {
                guard let range = line.range(of: "TCP *:") else { continue }
                let rest = String(line[range.upperBound...])
                if let first = rest.split(separator: " ").first {
                    result.append(String(first))
                }
            }
            return result
        }.value

        var d = Detail()
        let parts = basic.split(separator: "\n").first?.split(separator: " ").map { String($0) } ?? []
        // ppid=,user=,lstart= → lstart contains spaces; take first two tokens then rest.
        if parts.count >= 2 {
            d.ppid = Int(parts[0])
            d.user = parts[1]
            d.started = parts.dropFirst(2).joined(separator: " ")
        }
        d.command = command.isEmpty ? nil : command
        d.executable = executable.isEmpty ? nil : executable
        d.children = children
        d.ports = ports
        await MainActor.run {
            detail = d
            loading = false
        }
    }

    private func signal(_ sig: Int32) {
        if let pid = proc.pid {
            kill(pid_t(pid), sig)
        }
        dismiss()
    }

    private func copySummary() {
        let text = "PID \(proc.pid ?? 0) · \(proc.name ?? "") · CPU \(String(format: "%.1f", proc.cpu ?? 0))% · MEM \(SizeFormat.string(from: proc.memoryBytes ?? 0))"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func revealInFinder() {
        if let exe = detail?.executable, !exe.isEmpty {
            NSWorkspace.shared.selectFile(exe, inFileViewerRootedAtPath: "")
        }
    }

    private func iconForProc() -> NSImage? {
        let apps = NSWorkspace.shared.runningApplications
        if let app = apps.first(where: { $0.localizedName == proc.name }),
           let path = app.bundleURL?.path {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }
}
}