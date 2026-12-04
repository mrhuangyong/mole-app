import SwiftUI
import MoleKit

@Observable
final class UpdatesStore {
    var packages: [BrewOutdatedPackage] = []
    var loading = false
    var upgrading = false
    var brewMissing = false
    var showConfirm = false

    func load() async {
        loading = true
        brewMissing = BrewClient.locate() == nil
        packages = await BrewClient.outdated()
        loading = false
    }

    func confirmUpgrade() {
        showConfirm = false
        upgrading = true
        Task {
            _ = await BrewClient.upgradeAll()
            await MainActor.run {
                upgrading = false
                Task { await load() }
            }
        }
    }
}

/// Software page › "Updates" segment: outdated Homebrew formulae & casks.
struct SoftwareUpdatesView: View {
    @State private var store = UpdatesStore()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().overlay(Color.white.opacity(0.08))
            content
        }
        .task {
            if store.packages.isEmpty && !store.loading { await store.load() }
        }
        .alert("全部更新", isPresented: $store.showConfirm) {
            Button("取消", role: .cancel) {}
            Button("更新全部", role: .destructive) { store.confirmUpgrade() }
        } message: {
            Text("将运行 brew upgrade 更新 \(store.packages.count) 个过期的 Homebrew 包。")
        }
        .overlay {
            if store.upgrading { progressOverlay }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text(store.brewMissing ? "未检测到 Homebrew" : "可更新 \(store.packages.count) 个")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Text("仅显示 Homebrew 安装的包")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.35))
            Spacer()
            Button {
                Task { await store.load() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            Button {
                store.showConfirm = true
            } label: {
                Text("全部更新 (\(store.packages.count))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(store.packages.isEmpty ? .white.opacity(0.4) : .black.opacity(0.85))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(store.packages.isEmpty ? Color.white.opacity(0.1) : .white))
            }
            .buttonStyle(.plain)
            .disabled(store.packages.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var content: some View {
        if store.loading && store.packages.isEmpty {
            Spacer()
            ProgressView()
            Spacer()
        } else if store.brewMissing {
            emptyState("未检测到 Homebrew", "安装 Homebrew 后可在此检查命令行包更新。")
        } else if store.packages.isEmpty {
            emptyState("所有 Homebrew 包都是最新版本", "")
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(store.packages) { pkg in
                        rowView(pkg)
                    }
                }
                .padding(20)
            }
        }
    }

    private func emptyState(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.4))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func rowView(_ pkg: BrewOutdatedPackage) -> some View {
        HStack(spacing: 12) {
            Image(systemName: pkg.kind == .cask ? "shippingbox" : "terminal")
                .foregroundStyle(.white.opacity(0.5))
                .font(.system(size: 16))
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(pkg.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Chip(text: pkg.kind == .cask ? "Cask" : "Formula",
                         color: pkg.kind == .cask ? Color(red: 0.55, green: 0.7, blue: 0.95)
                                                  : Color(red: 0.5, green: 0.8, blue: 0.6))
                    if pkg.pinned {
                        Chip(text: "已固定", color: Color(red: 0.9, green: 0.7, blue: 0.4))
                    }
                }
                HStack(spacing: 6) {
                    Text(pkg.installedVersion.isEmpty ? "—" : pkg.installedVersion)
                    Text("→")
                    Text(pkg.latestVersion.isEmpty ? "—" : pkg.latestVersion)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
        }
        .padding(12)
        .card()
    }

    private var progressOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                Text("正在运行 brew upgrade…")
                    .foregroundStyle(.white)
            }
            .padding(30)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.8)))
        }
    }
}