import SwiftUI
import MoleKit

@Observable
final class StartupStore {
    var items: [StartupItem] = []
    var loading = false

    func load() async {
        loading = true
        items = await StartupItemsClient.list()
        loading = false
    }
}

/// Software page › "Startup" segment: launch agents / daemons / login items.
///
/// Read-only for P0 (the official app adds enable/disable + BTM management);
/// this lists what will run at login with source badges and broken-item flags.
struct SoftwareStartupView: View {
    @State private var store = StartupStore()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().overlay(Color.white.opacity(0.08))
            content
        }
        .task {
            if store.items.isEmpty && !store.loading { await store.load() }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text("启动项 \(store.items.count) 个")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Spacer()
            Button {
                Task { await store.load() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var content: some View {
        if store.loading && store.items.isEmpty {
            Spacer()
            ProgressView()
            Spacer()
        } else if store.items.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Text("未找到启动项")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(store.items) { item in
                        rowView(item)
                    }
                }
                .padding(20)
            }
        }
    }

    private func rowView(_ item: StartupItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: iconName(item.source))
                .foregroundStyle(.white.opacity(0.5))
                .font(.system(size: 16))
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(item.label)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Chip(text: sourceText(item.source), color: sourceColor(item.source))
                    if item.disabled {
                        Chip(text: "已停用", color: Color(red: 0.6, green: 0.6, blue: 0.65))
                    }
                    if !item.programExists {
                        Chip(text: "程序缺失", color: Color(red: 0.9, green: 0.5, blue: 0.45))
                    }
                }
                if !item.program.isEmpty {
                    Text(item.program)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            if item.runAtLoad {
                Text("登录时运行")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .padding(12)
        .card()
    }

    private func iconName(_ source: StartupItem.Source) -> String {
        switch source {
        case .userLaunchAgent: return "person.crop.circle"
        case .systemLaunchAgent: return "gearshape"
        case .systemLaunchDaemon: return "server.rack"
        case .loginItem: return "arrow.right.circle"
        }
    }

    private func sourceText(_ source: StartupItem.Source) -> String {
        switch source {
        case .userLaunchAgent: return "用户"
        case .systemLaunchAgent: return "系统 Agent"
        case .systemLaunchDaemon: return "系统 Daemon"
        case .loginItem: return "登录项"
        }
    }

    private func sourceColor(_ source: StartupItem.Source) -> Color {
        switch source {
        case .userLaunchAgent: return Color(red: 0.5, green: 0.8, blue: 0.6)
        case .systemLaunchAgent, .systemLaunchDaemon: return Color(red: 0.55, green: 0.7, blue: 0.95)
        case .loginItem: return Color(red: 0.8, green: 0.65, blue: 0.9)
        }
    }
}