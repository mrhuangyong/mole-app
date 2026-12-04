import SwiftUI
import MoleKit
import AppKit

// MARK: - Helpers

enum SizeScan {
    /// First human size token in a free-form string ("6 items, 54.2MB dry" → 54.2MB).
    static func first(_ text: String) -> Int64? {
        let pattern = #"(\d+(?:\.\d+)?)\s*(TB|GB|MB|KB)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = re.firstMatch(in: text, range: range) else { return nil }
        let num = (text as NSString).substring(with: m.range(at: 1))
        let unit = (text as NSString).substring(with: m.range(at: 2))
        return SizeFormat.bytes(from: "\(num)\(unit)")
    }
}

struct CleanGroupInfo: Identifiable {
    var id: UUID { group.id }
    var group: CleanGroup
    var title: String
    var desc: String
    var totalBytes: Int64
    var itemCount: Int
}

enum CleanCopy {
    static let titleMap: [String: String] = [
        "User essentials": "用户必需",
        "App caches": "App 缓存与日志",
        "Browsers": "浏览器",
        "Cloud & Office": "通讯与办公",
        "Developer tools": "开发工具",
        "Apps & utilities": "应用与实用工具",
        "Virtualization": "虚拟化",
        "Application Support": "应用数据",
        "App leftovers": "卸载残留",
        "Apple Silicon updates": "系统更新缓存",
        "Device backups & firmware": "设备备份与固件",
        "Time Machine": "Time Machine",
        "Large files": "大文件",
        "Project artifacts": "项目产物",
    ]

    static let descMap: [String: String] = [
        "User essentials": "账户设置、登录状态与常用偏好，清理后需重新配置",
        "App caches": "App、浏览器和云盘的缓存及旧日志，清理后仍保留登录状态和浏览记录",
        "Browsers": "浏览器缓存，清理后网页首次加载稍慢",
        "Cloud & Office": "聊天 App 的缓存，清理后旧图片和视频要重新下载，已过期的无法找回",
        "Developer tools": "Xcode、SwiftPM、Node.js 等开发工具的缓存，清理后首次构建会稍慢",
        "Apps & utilities": "应用的缓存和旧版本工具，清理后仍保留对话、项目和本地模型",
        "Application Support": "App 保存的数据和设置，里面常有你自己的内容",
        "Virtualization": "虚拟机与容器镜像，删除前请确认不再需要",
        "Large files": "只显示占用空间，Mole 不会清理，可到对应 App 或系统设置里处理",
        "Project artifacts": "构建产物，可通过 mo purge 清理",
    ]

    static func title(for group: CleanGroup) -> String {
        titleMap[group.title] ?? group.title
    }

    static func desc(for group: CleanGroup) -> String {
        descMap[group.title] ?? "缓存与临时文件，清理后可释放磁盘空间"
    }
}

// MARK: - View

struct CleanView: View {
    enum Phase {
        case idle
        case scanning
        case previewed(CleanPreview)
        case running
        case done(freed: String, items: Int)
    }

    @State private var phase: Phase = .idle
    @State private var logLines: [String] = []
    @State private var selection: Set<UUID> = []
    @State private var expanded: Set<UUID> = []
    @State private var sections: [CleanListSection] = []
    @State private var scanLine = ""
    @State private var scannedItems = 0
    @State private var elapsed = 0
    @State private var startedAt = Date()

    var body: some View {
        switch phase {
        case .idle:
            hero
        case .scanning:
            scanningView
        case .previewed(let preview):
            resultsView(preview)
        case .running:
            runningView
        case .done(let freed, let items):
            doneView(freed: freed, items: items)
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 28) {
            Spacer()
            PlanetView(style: .earth, diameter: 260)
            Text("山雨涤尘垢，潮退万象新")
                .font(.system(size: 17))
                .foregroundStyle(.white.opacity(0.65))
            HeroButton(title: "扫描 Mac") { startScan() }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Scanning process

    private var scanningView: some View {
        VStack(spacing: 20) {
            Spacer()
            PlanetView(style: .earth, diameter: 260)
            Text("扫描中\(elapsed > 0 ? " · \(elapsed)s" : "")")
                .font(.system(size: 22, weight: .bold))
            if scannedItems > 0 {
                Text("已发现 \(scannedItems) 项")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.6))
            }
            if !scanLine.isEmpty {
                HStack(spacing: 8) {
                    Circle().fill(.blue).frame(width: 6, height: 6)
                    Text(scanLine)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                Text("正在检查应用缓存、浏览器与开发工具…")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.4))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Results

    private func resultsView(_ preview: CleanPreview) -> some View {
        let infos = groupInfos(preview)
        let selected = infos.filter { selection.contains($0.id) }
        let selectedSize = selected.reduce(Int64(0)) { $0 + $1.totalBytes }
        let selectedItems = selected.reduce(0) { $0 + $1.itemCount }

        return VStack(spacing: 0) {
            header(preview)
            Divider().overlay(Color.white.opacity(0.08))
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(infos) { info in
                        groupCard(info, selected: selection.contains(info.id))
                    }
                }
                .padding(20)
            }
            bottomBar(selectedItems: selectedItems, selectedSize: selectedSize)
        }
    }

    private func header(_ preview: CleanPreview) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("准备开始清理")
                        .font(.system(size: 22, weight: .bold))
                    HStack(spacing: 6) {
                        Text("可清理 \(preview.potentialSpace ?? "—") · \(preview.potentialItems ?? 0) 项")
                        if let free = AppServices.shared.status.snapshot?.disks?.first {
                            Text("· 磁盘可用 \(SizeFormat.string(from: max((free.total ?? 0) - (free.used ?? 0), 0)))")
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                Button { copySummary(preview) } label: {
                    Image(systemName: "doc.on.doc").foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("复制摘要")
                Button { startScan() } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("重新扫描")
                Button { phase = .idle } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .help("关闭")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func groupCard(_ info: CleanGroupInfo, selected: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    toggle(info.id)
                } label: {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 17))
                        .foregroundStyle(selected ? Color(red: 0.45, green: 0.6, blue: 0.9) : .white.opacity(0.35))
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(info.desc)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }
                Spacer()
                HStack(spacing: 4) {
                    Text(selected ? SizeFormat.string(from: info.totalBytes) : "0 KB")
                        .foregroundStyle(Color(red: 0.5, green: 0.7, blue: 0.95))
                    Text("/")
                        .foregroundStyle(.white.opacity(0.4))
                    Text(SizeFormat.string(from: info.totalBytes))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .font(.system(size: 12, weight: .medium))
                Button {
                    if expanded.contains(info.id) { expanded.remove(info.id) } else { expanded.insert(info.id) }
                } label: {
                    Image(systemName: expanded.contains(info.id) ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            if expanded.contains(info.id) {
                Divider().overlay(Color.white.opacity(0.06))
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(info.group.entries.filter { $0.glyph != "✓" }) { entry in
                        HStack {
                            Text(entry.glyph).foregroundStyle(.white.opacity(0.35))
                            Text(entry.title).foregroundStyle(.white.opacity(0.8))
                            Spacer()
                            Text(entry.detail)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.4))
                        }
                        .font(.system(size: 12))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(selected ? 0.07 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.white.opacity(0.12) : Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private func bottomBar(selectedItems: Int, selectedSize: Int64) -> some View {
        HStack {
            Text("已选 \(selectedItems) 项")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Button("全选") { selectAll() }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Color(red: 0.5, green: 0.7, blue: 0.95))
            Button("全不选") { selection = [] }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Color(red: 0.5, green: 0.7, blue: 0.95))
            Button("推荐") { selectAll() }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.45))
            Spacer()
            HeroButton(title: "清理 \(SizeFormat.string(from: selectedSize))") {
                confirmAndRun()
            }
            .disabled(selectedSize == 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.black.opacity(0.25))
    }

    // MARK: Running / done

    private var runningView: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("正在清理…")
                .foregroundStyle(.white.opacity(0.7))
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(logLines.suffix(200), id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .card()
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func doneView(freed: String, items: Int) -> some View {
        VStack(spacing: 20) {
            Spacer()
            PlanetView(style: .earth, diameter: 180)
            Text("清理完成")
                .font(.system(size: 28, weight: .bold))
            Text("释放 \(freed) · \(items) 个项目")
                .foregroundStyle(.white.opacity(0.6))
            HStack(spacing: 12) {
                HeroButton(title: "再扫一次") { phase = .idle }
                Button {
                    Task { await AppServices.shared.refreshHistory() }
                } label: {
                    Text("查看历史")
                        .foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Actions

    private func groupInfos(_ preview: CleanPreview) -> [CleanGroupInfo] {
        preview.groups.map { group in
            let total = group.entries
                .filter { $0.glyph != "✓" }
                .reduce(Int64(0)) { $0 + (SizeScan.first($1.detail) ?? 0) }
            return CleanGroupInfo(
                group: group,
                title: CleanCopy.title(for: group),
                desc: CleanCopy.desc(for: group),
                totalBytes: total,
                itemCount: group.entries.filter { $0.glyph != "✓" }.count
            )
        }
    }

    private func startScan() {
        phase = .scanning
        scanLine = ""
        scannedItems = 0
        elapsed = 0
        startedAt = Date()
        sections = MaintenanceClient.cleanListSections()
        Task {
            while true {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard case .scanning = phase else { return }
                elapsed = Int(Date().timeIntervalSince(startedAt))
            }
        }
        Task {
            let preview = await MaintenanceClient.cleanPreview { line in
                Task { @MainActor in
                    handleDebug(line)
                }
            }
            await MainActor.run {
                phase = .previewed(preview)
                selection = Set(preview.groups.map { $0.id })
            }
        }
    }

    private func handleDebug(_ line: String) {
        if let rest = line.components(separatedBy: "Cleaning: ").last, rest != line {
            scanLine = rest.trimmingCharacters(in: .whitespaces)
            if let last = rest.components(separatedBy: ", ").last,
               let num = Int(last.replacingOccurrences(of: " items", with: "").trimmingCharacters(in: .whitespaces)) {
                scannedItems = num
            }
        } else if line.contains("=== ") {
            scanLine = line
                .replacingOccurrences(of: "[DEBUG] === ", with: "")
                .replacingOccurrences(of: " ===", with: "")
        }
    }

    private func toggle(_ id: UUID) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func selectAll() {
        guard case .previewed(let preview) = phase else { return }
        selection = Set(preview.groups.map { $0.id })
    }

    private func excludedPaths() -> [String] {
        guard case .previewed(let preview) = phase else { return [] }
        var paths: [String] = []
        for group in preview.groups where !selection.contains(group.id) {
            let key = group.title.lowercased().trimmingCharacters(in: .whitespaces)
            if let section = sections.first(where: { $0.title.lowercased().trimmingCharacters(in: .whitespaces) == key }) {
                paths += section.paths.map { $0.path }
            }
        }
        return paths
    }

    private func confirmAndRun() {
        let excluded = excludedPaths()
        let message = excluded.isEmpty
            ? "将清理缓存、日志与卸载残留，项目移入废纸篓可恢复。"
            : "未勾选的分组将通过白名单保护，不被清理。"
        guard NSAlertWrap.confirm(title: "开始清理？", message: message) else { return }
        runClean(excluded: excluded)
    }

    private func runClean(excluded: [String]) {
        phase = .running
        logLines = []
        Task {
            let code = await MaintenanceClient.runClean(excludedPaths: excluded) { line in
                Task { @MainActor in
                    logLines.append(line)
                }
            }
            await MainActor.run {
                if code == 0 {
                    phase = .done(freed: SizeFormat.string(from: AppServices.shared.cleanedBytes),
                                  items: AppServices.shared.cleanedItems)
                } else {
                    phase = .done(freed: "—", items: 0)
                }
                Task { await AppServices.shared.refreshHistory() }
            }
        }
    }

    private func copySummary(_ preview: CleanPreview) {
        var lines = ["Mole Desktop 清理摘要", "可释放: \(preview.potentialSpace ?? "—") · \(preview.potentialItems ?? 0) 项"]
        for group in preview.groups where !group.entries.filter({ $0.glyph != "✓" }).isEmpty {
            lines.append("· \(CleanCopy.title(for: group))")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}

/// Thin wrapper so views can call NSAlert without importing AppKit everywhere.
enum NSAlertWrap {
    static func confirm(title: String, message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "继续")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }
}