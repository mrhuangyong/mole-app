import SwiftUI
import MoleKit
import AppKit

struct AppRow: Identifiable {
    let id = UUID()
    var entry: AppEntry
    var icon: NSImage?
    var version: String?
    var sizeBytes: Int64?
    var isRunning: Bool
    var lastUsed: Date?
    var installDate: Date?
}

enum SortKey: String, CaseIterable {
    case name = "名称"
    case size = "大小"
    case lastUsed = "最近使用"
    case installDate = "安装日期"
}

@Observable
final class SoftwareStore {
    var rows: [AppRow] = []
    var loading = false
    var searchText = ""
    var sortKey: SortKey = .name
    var selection: Set<UUID> = []
    var uninstalling: [String] = []
    var uninstallOutput: String = ""
    var showUninstallSheet = false
    var previewText = ""
    var pendingNames: [String] = []

    func load() async {
        loading = true
        let entries = await Task.detached(priority: .userInitiated) {
            guard let mo = MoleLocator.locate() else { return [AppEntry]() }
            let result = CommandRunner.run(mo, ["uninstall", "--list"], stdin: Data(), timeout: 300)
            return AppListParser.parse(result.stdoutText)
        }.value

        var newRows: [AppRow] = []
        for entry in entries {
            let icon = NSWorkspace.shared.icon(forFile: entry.path)
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: entry.bundleId ?? "").isEmpty == false
            newRows.append(AppRow(
                entry: entry,
                icon: icon,
                version: AppInfoProbe.version(at: entry.path),
                sizeBytes: nil,
                isRunning: running,
                lastUsed: nil,
                installDate: AppInfoProbe.installDate(at: entry.path)
            ))
        }
        rows = newRows
        loading = false
        probeSizes()
    }

    /// Fill in sizes/last-used asynchronously with bounded concurrency.
    private func probeSizes() {
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: (Int, Int64?, Date?).self) { group in
                var pending = 0
                for (idx, row) in self.rows.enumerated() {
                    guard idx < self.rows.count else { break }
                    group.addTask {
                        let size = await AppInfoProbe.sizeBytes(path: row.entry.path)
                        let last = await AppInfoProbe.lastUsed(path: row.entry.path)
                        return (idx, size, last)
                    }
                    pending += 1
                    if pending >= 6 {
                        _ = await group.next()
                        pending -= 1
                    }
                }
                for await (idx, size, last) in group {
                    await MainActor.run {
                        guard idx < self.rows.count else { return }
                        self.rows[idx].sizeBytes = size
                        self.rows[idx].lastUsed = last
                    }
                }
            }
        }
    }

    var filteredRows: [AppRow] {
        let base: [AppRow]
        if searchText.isEmpty {
            base = rows
        } else {
            base = rows.filter { $0.entry.name.localizedCaseInsensitiveContains(searchText) }
        }
        switch sortKey {
        case .name:
            return base.sorted { $0.entry.name.localizedStandardCompare($1.entry.name) == .orderedAscending }
        case .size:
            return base.sorted { ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0) }
        case .lastUsed:
            return base.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
        case .installDate:
            return base.sorted { ($0.installDate ?? .distantPast) > ($1.installDate ?? .distantPast) }
        }
    }

    func prepareUninstall() {
        let selected = rows.filter { selection.contains($0.id) }
        pendingNames = selected.map { $0.entry.uninstallName ?? $0.entry.name }
        guard !pendingNames.isEmpty else { return }
        showUninstallSheet = true
        previewText = ""
        Task {
            previewText = await UninstallClient.preview(names: pendingNames)
        }
    }

    func runUninstall() {
        showUninstallSheet = false
        uninstalling = pendingNames
        uninstallOutput = ""
        Task {
            let result = await UninstallClient.uninstall(names: pendingNames) { chunk in
                // Stream tail for the progress sheet.
            } onPasswordRequired: { prompt in
                Self.passwordDialog(prompt: prompt)
            }
            await MainActor.run {
                uninstalling = []
                uninstallOutput = result.output
                selection = []
                Task { await self.load() }
            }
            _ = result
        }
    }

    /// Native secure password dialog; runs on main thread via modal.
    nonisolated static func passwordDialog(prompt: String) -> String? {
        let result = DispatchQueue.main.sync {
            let alert = NSAlert()
            alert.messageText = prompt
            alert.informativeText = "输入管理员密码（仅用于本次 sudo 提权，不会被存储）。"
            alert.addButton(withTitle: "确认")
            alert.addButton(withTitle: "取消")
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            alert.accessoryView = field
            let response = alert.runModal()
            return response == .alertFirstButtonReturn ? field.stringValue : nil
        }
        return result
    }
}

enum SoftwareSection: String, CaseIterable {
    case uninstall = "卸载"
    case updates = "更新"
    case startup = "启动项"
}

struct SoftwareView: View {
    @State private var store = SoftwareStore()
    @State private var section: SoftwareSection = .uninstall

    var body: some View {
        VStack(spacing: 0) {
            segmentBar
            Divider().overlay(Color.white.opacity(0.08))
            switch section {
            case .uninstall:
                uninstallBody
            case .updates:
                SoftwareUpdatesView()
            case .startup:
                SoftwareStartupView()
            }
        }
        .task {
            if store.rows.isEmpty { await store.load() }
        }
        .sheet(isPresented: $store.showUninstallSheet) {
            uninstallSheet
        }
        .overlay {
            if !store.uninstalling.isEmpty {
                uninstallProgress
            }
        }
    }

    private var segmentBar: some View {
        HStack(spacing: 6) {
            ForEach(SoftwareSection.allCases, id: \.self) { sec in
                Button {
                    section = sec
                } label: {
                    Text(sec.rawValue)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(section == sec ? .black.opacity(0.85) : .white.opacity(0.6))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(section == sec ? Color.white : Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var uninstallBody: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().overlay(Color.white.opacity(0.08))
            if store.loading && store.rows.isEmpty {
                Spacer()
                ProgressView()
                Text("正在读取已安装应用…")
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
            } else {
                list
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text("已安装 App \(store.rows.count) 个")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Spacer()
            Menu {
                ForEach(SortKey.allCases, id: \.self) { key in
                    Button(key.rawValue) { store.sortKey = key }
                }
            } label: {
                Text("排序：\(store.sortKey.rawValue)")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .menuStyle(.borderlessButton)
            TextField("搜索", text: $store.searchText)
                .textFieldStyle(.plain)
                .frame(width: 160)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
            Button {
                Task { await store.load() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            Button {
                store.prepareUninstall()
            } label: {
                Text("卸载所选 (\(store.selection.count))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(store.selection.isEmpty ? .white.opacity(0.4) : .black.opacity(0.85))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(store.selection.isEmpty ? Color.white.opacity(0.1) : .white))
            }
            .buttonStyle(.plain)
            .disabled(store.selection.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(store.filteredRows) { row in
                    rowView(row)
                }
            }
            .padding(20)
        }
    }

    private func rowView(_ row: AppRow) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: row.icon ?? NSWorkspace.shared.icon(forFile: "/Applications"))
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(row.entry.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    if row.isRunning {
                        Chip(text: "活跃中", color: Color(red: 0.4, green: 0.8, blue: 0.6))
                    }
                }
                HStack(spacing: 6) {
                    if let version = row.version {
                        Text(version)
                    }
                    if let size = row.sizeBytes {
                        Text("·")
                        Text(SizeFormat.string(from: size))
                    }
                    if let last = row.lastUsed {
                        Text("·")
                        Text(lastUsedText(last))
                    }
                    if let src = row.entry.source, src != "App" {
                        Text("·")
                        Text(src)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            Button {
                if store.selection.contains(row.id) {
                    store.selection.remove(row.id)
                } else {
                    store.selection.insert(row.id)
                }
            } label: {
                Image(systemName: store.selection.contains(row.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(store.selection.contains(row.id) ? .white : .white.opacity(0.35))
                    .font(.system(size: 16))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .card()
    }

    private func lastUsedText(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private var uninstallSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("卸载 \(store.pendingNames.count) 个应用")
                .font(.system(size: 18, weight: .bold))
            Text("将移除应用及其配置残留，默认移入废纸篓，可恢复。")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
            ScrollView {
                Text(store.previewText.isEmpty ? "正在生成预览…" : store.previewText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 260)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.3)))
            HStack {
                Button("取消") { store.showUninstallSheet = false }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("确认卸载") { store.runUninstall() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private var uninstallProgress: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                Text("正在卸载 \(store.uninstalling.joined(separator: "、"))…")
                    .foregroundStyle(.white)
            }
            .padding(30)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.8)))
        }
    }
}