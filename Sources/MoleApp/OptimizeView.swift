import SwiftUI
import MoleKit

struct OptimizeView: View {
    enum Phase {
        case idle
        case previewing
        case previewed(CleanPreview)
        case running
        case done(doneCount: Int)
    }

    @State private var phase: Phase = .idle
    @State private var logLines: [String] = []
    @State private var currentTask = ""
    @State private var completedItems: [OptimizeItem] = []
    @State private var previewTotal = 0
    private var isPreviewing: Bool {
        if case .previewing = phase { return true }
        return false
    }

    var body: some View {
        switch phase {
        case .idle, .previewing:
            idleView
        case .previewed(let preview):
            previewView(preview)
        case .running:
            runningView
        case .done(let count):
            doneView(count: count)
        }
    }

    private var idleView: some View {
        VStack(spacing: 24) {
            Spacer()
            Text("🪐")
                .font(.system(size: 96))
                .grayscale(0.7)
            Text("系统维护")
                .font(.system(size: 26, weight: .bold))
            Text("刷新缓存、优化数据库、清理系统状态")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.55))
            HeroButton(title: isPreviewing ? "准备中…" : "开始维护") {
                if isPreviewing { return }
                phase = .previewing
                Task {
                    let preview = await MaintenanceClient.optimizePreview()
                    await MainActor.run { phase = .previewed(preview) }
                }
            }
            .disabled(isPreviewing)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func previewView(_ preview: CleanPreview) -> some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("维护任务清单")
                        .font(.system(size: 22, weight: .bold))
                    Text("先预览，再执行；执行时如需管理员权限会弹出系统对话框")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                HeroButton(title: "执行维护") { confirmAndRun() }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(preview.groups) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.8))
                            ForEach(group.entries) { entry in
                                HStack {
                                    Text(entry.glyph).foregroundStyle(.white.opacity(0.4))
                                    Text(entry.title)
                                        .foregroundStyle(.white.opacity(0.85))
                                    Spacer()
                                    Text(entry.detail)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                                .font(.system(size: 12))
                                .padding(.leading, 8)
                            }
                        }
                        .card()
                    }
                }
                .padding(24)
            }
        }
    }

    private func confirmAndRun() {
        guard NSAlertWrap.confirm(title: "执行系统维护？", message: "将刷新缓存、重建图标服务等；如需管理员权限会弹出对话框。") else { return }
        run()
    }

    private var runningView: some View {
        VStack(spacing: 18) {
            Spacer()
            PlanetView(style: .mercury, diameter: 240)
            Text("正在执行系统维护")
                .font(.system(size: 24, weight: .bold))
            HStack(spacing: 8) {
                Circle().fill(.gray).frame(width: 7, height: 7)
                Text(currentTask.isEmpty
                     ? "准备中…"
                     : "\(currentTask) · \(completedItems.count) / \(max(previewTotal, completedItems.count))")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.6))
            }
            if !completedItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(completedItems.suffix(8)) { item in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.5))
                            Text(item.title)
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                .padding(.horizontal, 60)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func run() {
        let done = countDone()
        previewTotal = done
        phase = .running
        logLines = []
        currentTask = ""
        completedItems = []
        Task {
            _ = await MaintenanceClient.runOptimize { line in
                Task { @MainActor in
                    logLines.append(line)
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("➤") {
                        currentTask = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                    } else if ["○", "✓", "⊙", "-"].contains(where: { trimmed.hasPrefix($0) }) {
                        let rest = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                        let title = rest.components(separatedBy: "·").first ?? rest
                        completedItems.append(OptimizeItem(task: currentTask, title: title))
                    }
                }
            }
            await MainActor.run {
                let finalCount = completedItems.isEmpty ? done : completedItems.count
                phase = .done(doneCount: finalCount)
            }
        }
    }

    private func countDone() -> Int {
        guard case .previewed(let preview) = phase else { return 0 }
        return preview.groups.reduce(0) { $0 + $1.entries.filter { $0.glyph == "○" }.count }
    }

    private func doneView(count: Int) -> some View {
        VStack(spacing: 18) {
            Spacer()
            PlanetView(style: .mercury, diameter: 200)
            Text("系统维护完成")
                .font(.system(size: 30, weight: .bold))
            Text(count > 0 ? "查看已完成的 \(count) 项维护" : "查看已完成的维护项")
                .foregroundStyle(.white.opacity(0.6))
            HeroButton(title: "水星，休息吧") { phase = .idle }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

    }
}

struct OptimizeItem: Identifiable {
    let id = UUID()
    let task: String
    let title: String
}