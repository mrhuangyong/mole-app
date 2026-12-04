import SwiftUI
import MoleKit
import AppKit

@main
struct MoleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            MainWindow()
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var menuBarController: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        menuBarController = MenuBarController()
        Task { @MainActor in
            AppServices.shared.status.start()
            await AppServices.shared.refreshHistory()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

struct MainWindow: View {
    @State private var tab: Tab = .clean
    @State private var showSettings = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [tab.background, tab.backgroundDeep],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                TabBar(selected: $tab) { action in
                    handleMenuAction(action)
                }
                .padding(.top, 24)
                .padding(.bottom, 8)

                Group {
                    switch tab {
                    case .clean: CleanView()
                    case .software: SoftwareView()
                    case .optimize: OptimizeView()
                    case .analyze: AnalyzeView()
                    case .status: StatusView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    private func handleMenuAction(_ action: MoleMenuAction) {
        switch action {
        case .keepOnTop:
            toggleKeepOnTop()
        case .cleanScreen:
            tab = .clean
        case .fanCool:
            NSSound.beep()
        case .hideDesktop:
            toggleDesktopIcons()
        case .network:
            tab = .status
        case .aiClean:
            tab = .clean
        case .diagnose:
            runDiagnostics()
        case .settings:
            showSettings = true
        case .checkUpdate:
            checkUpdate()
        case .about:
            showAbout()
        }
    }

    private func toggleKeepOnTop() {
        for window in NSApp.windows where window.isVisible && window.canBecomeMain {
            window.level = window.level == .floating ? .normal : .floating
        }
    }

    private func toggleDesktopIcons() {
        let key = "CreateDesktop"
        let defaults = UserDefaults(suiteName: "com.apple.finder")
        let current = defaults?.bool(forKey: key) ?? true
        let alert = NSAlert()
        alert.messageText = current ? "隐藏桌面图标？" : "显示桌面图标？"
        alert.informativeText = "将切换 Finder 的 CreateDesktop 设置并重启 Finder。"
        alert.addButton(withTitle: "继续")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            defaults?.set(!current, forKey: key)
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            task.arguments = ["Finder"]
            try? task.run()
        }
    }

    private func runDiagnostics() {
        Task {
            let snap = await MainActor.run { AppServices.shared.status.snapshot }
            let sip = CommandRunner.run("/usr/bin/csrutil", ["status"], timeout: 10)
            var lines: [String] = []
            lines.append("SIP: " + (sip.stdoutText.contains("enabled") ? "已开启" : "未开启"))
            if let snap {
                lines.append("健康度: \(snap.healthScore ?? -1)")
                if let disk = snap.disks?.first {
                    lines.append("磁盘 SMART: \(disk.smartStatus ?? "未知")")
                }
                lines.append("内存压力: \(snap.memory?.pressure ?? "未知")")
            }
            await MainActor.run {
                let alert = NSAlert()
                alert.messageText = "运行诊断"
                alert.informativeText = lines.joined(separator: "\n")
                alert.runModal()
            }
        }
    }

    private func checkUpdate() {
        Task { @MainActor in
            let current = MoleLocator.version() ?? "未安装"
            let alert = NSAlert()
            do {
                let release = try await UpdateChecker.latestRelease()
                switch UpdateChecker.compare(latestTag: release.tagName, currentVersion: current) {
                case .available(let latest):
                    alert.messageText = "发现新版本 \(latest)"
                    alert.informativeText = "当前 \(current)。更新请运行 brew upgrade mole。\nGitHub 最新：\(release.tagName)"
                    alert.addButton(withTitle: "在 GitHub 查看")
                    alert.addButton(withTitle: "好")
                    if alert.runModal() == .alertFirstButtonReturn,
                       let url = URL(string: release.htmlUrl) {
                        NSWorkspace.shared.open(url)
                    }
                case .upToDate:
                    alert.messageText = "Mole \(current)"
                    alert.informativeText = "已是最新版本（GitHub 最新：\(release.tagName)）。"
                    alert.addButton(withTitle: "好")
                    alert.runModal()
                case .currentIsNewer:
                    alert.messageText = "Mole \(current)"
                    alert.informativeText = "当前版本比 GitHub 最新 release（\(release.tagName)）更新。"
                    alert.addButton(withTitle: "好")
                    alert.runModal()
                }
            } catch {
                alert.messageText = "检查更新失败"
                alert.informativeText = "当前 \(current)。无法访问 GitHub Releases：\(error.localizedDescription)\n更新请运行 brew upgrade mole。"
                alert.addButton(withTitle: "好")
                alert.runModal()
            }
        }
    }

    private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Mole Desktop"
        alert.informativeText = "基于 tw93/Mole（GPL-3.0）的开源 macOS 桌面端。\n清理 · 软件 · 优化 · 分析 · 状态"
        alert.runModal()
    }
}

enum MoleMenuAction: String, CaseIterable, Identifiable {
    case keepOnTop, cleanScreen, fanCool, hideDesktop
    case network, aiClean, diagnose
    case settings, checkUpdate, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .keepOnTop: return "保持常亮"
        case .cleanScreen: return "清洁屏幕"
        case .fanCool: return "风扇降温"
        case .hideDesktop: return "隐藏桌面"
        case .network: return "网络与测速"
        case .aiClean: return "AI 工具清理"
        case .diagnose: return "运行诊断"
        case .settings: return "设置"
        case .checkUpdate: return "检查更新"
        case .about: return "关于 Mole"
        }
    }

    var icon: String {
        switch self {
        case .keepOnTop: return "cup.and.saucer"
        case .cleanScreen: return "paintbrush"
        case .fanCool: return "fanblades"
        case .hideDesktop: return "desktopcomputer"
        case .network: return "network"
        case .aiClean: return "sparkles"
        case .diagnose: return "stethoscope"
        case .settings: return "gearshape"
        case .checkUpdate: return "arrow.clockwise"
        case .about: return "info.circle"
        }
    }
}

/// Floating capsule tab bar with the mole icon menu, mirroring the reference.
struct TabBar: View {
    @Binding var selected: Tab
    var onMenuAction: (MoleMenuAction) -> Void
    @State private var showMenu = false

    var body: some View {
        HStack(spacing: 4) {
            moleButton
            ForEach(Tab.allCases) { tab in
                Button {
                    withAnimation(.spring(duration: 0.25)) { selected = tab }
                } label: {
                    Text(tab.label)
                        .font(.system(size: 14, weight: selected == tab ? .bold : .medium))
                        .foregroundStyle(selected == tab ? .black.opacity(0.85) : .white.opacity(0.55))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background {
                            if selected == tab {
                                Capsule().fill(.white)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(Capsule().fill(.black.opacity(0.25)))
    }

    private var moleButton: some View {
        Button {
            showMenu.toggle()
        } label: {
            Text("🦫")
                .font(.system(size: 16))
                .frame(width: 34, height: 34)
                .background(Circle().fill(.white))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showMenu, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(MoleMenuAction.allCases) { action in
                    Button {
                        showMenu = false
                        onMenuAction(action)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: action.icon)
                                .frame(width: 16)
                                .foregroundStyle(.white.opacity(0.8))
                            Text(action.title)
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 180)
            .padding(6)
            .background(.black.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}