import SwiftUI
import MoleKit
import AppKit
import ServiceManagement

/// NSStatusItem + popover dashboard, mirroring the reference menu screen.
final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?

    override init() {
        super.init()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.title = "🦫 —"
            button.action = #selector(togglePopover)
            button.target = self
        }
        statusItem = item

        let popover = NSPopover()
        popover.contentSize = NSSize(width: 380, height: 620)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MenuPopover())
        self.popover = popover

        // Refresh the status title from the shared stream.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.updateTitle()
        }
    }

    @objc private func togglePopover() {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func updateTitle() {
        let snap = AppServices.shared.status.snapshot
        guard let button = statusItem?.button else { return }
        if let score = snap?.healthScore {
            button.title = "🦫 \(score)"
        } else {
            button.title = "🦫 —"
        }
    }
}

struct MenuPopover: View {
    @ObservationIgnored private let services = AppServices.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                header
                twoColumnGrid
                batteryCard
                processCard
                statsCard
            }
            .padding(14)
        }
        .frame(width: 380, height: 620)
    }

    private var snap: StatusSnapshot? { services.status.snapshot }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                HStack(spacing: 6) {
                    Text("☀️").font(.system(size: 16))
                    Text("\(snap?.healthScore ?? 0)")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                    Text(healthWord)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
            }
            HStack(spacing: 6) {
                if let model = snap?.hardware?.cpuModel { Chip(text: model) }
                if let ram = snap?.hardware?.totalRam { Chip(text: ram) }
                if let os = snap?.hardware?.osVersion { Chip(text: os) }
                if let up = snap?.uptime { Chip(text: "已运行 \(up)") }
            }
        }
    }

    private var healthWord: String {
        guard let msg = snap?.healthScoreMsg else { return "…" }
        return msg.hasPrefix("Excellent") ? "很好" : (msg.hasPrefix("Good") ? "良好" : msg)
    }

    private var twoColumnGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            miniCard(title: "CPU", icon: "cpu", chip: temp(snap?.thermal?.cpuTemp)) {
                BigValue(value: "\(Int(snap?.cpu?.usage ?? 0))", unit: "%")
                CoreBars(values: snap?.cpu?.perCore ?? []).frame(height: 24)
            }
            miniCard(title: "GPU", icon: "display", chip: temp(snap?.thermal?.gpuTemp)) {
                BigValue(value: gpuValue, unit: gpuUnit)
            }
            miniCard(title: "内存", icon: "memorychip", chip: pressureText) {
                BigValue(value: "\(Int(snap?.memory?.usedPercent ?? 0))", unit: "%")
                Sparkline(values: services.status.memHistory, lineColor: .yellow.opacity(0.7)).frame(height: 22)
            }
            miniCard(title: "可用空间", icon: "internaldrive") {
                BigValue(value: freeGB, unit: "GB")
                ProgressBar(fraction: usedFraction)
            }
            miniCard(title: "网络", icon: "globe", chip: "Wi-Fi") {
                BigValue(value: String(format: "%.1f", rx), unit: "MB/s")
                Sparkline(values: services.status.rxHistory, lineColor: .blue.opacity(0.8)).frame(height: 22)
            }
            miniCard(title: "风扇", icon: "fanblades") {
                BigValue(value: rpm > 0 ? "\(Int(rpm))" : "—", unit: rpm > 0 ? "RPM" : nil)
            }
        }
    }

    private func miniCard<Content: View>(title: String, icon: String, chip: String? = nil,
                                         @ViewBuilder content: () -> Content) -> some View {
        StatCard(title: title, icon: icon, chip: chip) {
            VStack(alignment: .leading, spacing: 6) { content() }
        }
    }

    private func temp(_ t: Double?) -> String? {
        guard let t, t > 0 else { return nil }
        return "\(Int(t))°C"
    }

    private var gpuValue: String {
        if let u = snap?.gpu?.first?.usage, u >= 0 { return "\(Int(u))" }
        return "—"
    }
    private var gpuUnit: String? {
        snap?.gpu?.first?.usage != nil && (snap?.gpu?.first?.usage ?? -1) >= 0 ? "%" : nil
    }
    private var pressureText: String {
        snap?.memory?.pressure == "normal" ? "压力正常" : "—"
    }
    private var freeGB: String {
        guard let disk = snap?.disks?.first else { return "—" }
        let free = max((disk.total ?? 0) - (disk.used ?? 0), 0)
        return String(format: "%.0f", Double(free) / 1_000_000_000)
    }
    private var usedFraction: Double {
        guard let disk = snap?.disks?.first, let total = disk.total, total > 0 else { return 0 }
        return Double(disk.used ?? 0) / Double(total)
    }
    private var rpm: Double { snap?.thermal?.fanSpeed ?? 0 }
    private var rx: Double {
        (snap?.network?.first(where: { $0.name == "en0" }) ?? snap?.network?.first)?.rxRateMbs ?? 0
    }

    private var batteryCard: some View {
        StatCard(title: "电池", icon: "battery.100", chip: snap?.batteries?.first.map { "健康 \($0.capacity ?? 0)%" }) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                BigValue(value: "\(snap?.batteries?.first?.percent ?? 0)", unit: "%")
                if let p = snap?.thermal?.batteryPower, p > 0 {
                    Text("⚡️ \(String(format: "%.1f", p))W")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.green)
                }
                Spacer()
                if let left = snap?.batteries?.first?.timeLeft {
                    Text(left).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    private var processCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("高占用进程").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            ForEach(snap?.topProcesses?.prefix(5) ?? [], id: \.pid) { proc in
                HStack {
                    Text(proc.name ?? "—")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(SizeFormat.string(from: proc.memoryBytes ?? 0))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 80, alignment: .trailing)
                    Text(String(format: "%.1f", proc.cpu ?? 0))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 50, alignment: .trailing)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
        }
        .card()
    }

    private var statsCard: some View {
        HStack {
            stat("已清理", SizeFormat.string(from: services.cleanedBytes))
            Divider().frame(height: 30)
            stat("清理项", "\(services.cleanedItems)")
            Divider().frame(height: 30)
            stat("会话", "\(services.history.count)")
        }
        .card()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
    }
}

enum SettingsTab: String, CaseIterable {
    case general = "通用"
    case menuBar = "菜单栏"
    case tools = "工具"
}

struct SettingsView: View {
    @State private var tab: SettingsTab = .general
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach(SettingsTab.allCases, id: \.self) { t in
                    Button {
                        tab = t
                    } label: {
                        Text(t.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tab == t ? .black.opacity(0.85) : .white.opacity(0.6))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(tab == t ? Color.white : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            Divider().overlay(Color.white.opacity(0.08))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch tab {
                    case .general: generalTab
                    case .menuBar: menuBarTab
                    case .tools: toolsTab
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 520, height: 480)
    }

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            LaunchAtLoginRow()
            Divider().overlay(Color.white.opacity(0.08))
            Text("mo 命令路径")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            MoPathRow()
            Text("提示：Mole 为 GPL-3.0 开源项目，安装请运行 brew install mole。")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
        }
    }

    private var menuBarTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("菜单栏外观与指标")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("指标槽、runner 形象、左右键交换等设置将在后续阶段提供。")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private var toolsTab: some View {
        WhitelistSection()
    }
}

/// Toggle bound to SMAppService.mainApp (launch at login).
struct LaunchAtLoginRow: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("登录时自动启动", isOn: $enabled)
                .toggleStyle(.switch)
                .onChange(of: enabled) { _, newValue in
                    do {
                        if newValue {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                        errorMessage = nil
                    } catch {
                        errorMessage = error.localizedDescription
                        enabled = SMAppService.mainApp.status == .enabled
                    }
                }
            Text("登录后 Mole 常驻菜单栏，随时可用。")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            if let errorMessage {
                Text("设置失败：\(errorMessage)")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }
        }
    }
}

/// mo binary path field (saved to UserDefaults, with auto-detect).
struct MoPathRow: View {
    @State private var moPath = UserDefaults.standard.string(forKey: MoleLocator.userDefaultKey) ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("/opt/homebrew/bin/mo", text: $moPath)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("保存") {
                    UserDefaults.standard.set(moPath.isEmpty ? nil : moPath, forKey: MoleLocator.userDefaultKey)
                }
                Button("自动检测") {
                    moPath = MoleLocator.candidatePaths().first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? ""
                }
                Spacer()
                Text("当前：\(MoleLocator.locate() ?? "未找到")")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }
}

/// Settings › Tools: manage the clean whitelist (~/.config/mole/whitelist).
struct WhitelistSection: View {
    @State private var entries: [String] = WhitelistStore.load()
    @State private var newEntry = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("不清理的项目（白名单）")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("清理时将跳过这些路径；也可在清理页复核时就地添加。")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))

            if entries.isEmpty {
                Text("暂无保护项")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.vertical, 8)
            } else {
                ForEach(entries, id: \.self) { entry in
                    HStack(spacing: 8) {
                        Text(entry)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            entries.removeAll { $0 == entry }
                            WhitelistStore.save(entries)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .card()
                }
            }

            HStack(spacing: 8) {
                TextField("~/Library/Example", text: $newEntry)
                    .textFieldStyle(.roundedBorder)
                Button("添加") {
                    if WhitelistStore.add(newEntry) {
                        entries = WhitelistStore.load()
                        newEntry = ""
                    }
                }
                .disabled(newEntry.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}