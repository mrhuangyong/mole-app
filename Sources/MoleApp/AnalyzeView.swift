import SwiftUI
import MoleKit
import AppKit

// MARK: - Treemap layout (median split, deterministic)

struct TreemapTile: Identifiable {
    let id = UUID()
    var entry: AnalyzeEntry
    var rect: CGRect
}

enum TreemapLayout {
    static func layout(_ entries: [AnalyzeEntry], bounds: CGRect) -> [TreemapTile] {
        let items = entries.filter { $0.size > 0 }.sorted { $0.size > $1.size }
        guard !items.isEmpty else { return [] }
        return split(items, bounds)
    }

    private static func split(_ items: [AnalyzeEntry], _ rect: CGRect) -> [TreemapTile] {
        guard let first = items.first else { return [] }
        if items.count == 1 {
            return [TreemapTile(entry: first, rect: rect)]
        }
        let total = items.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0 else { return [] }
        var acc = Int64(0)
        var splitIndex = 1
        for (i, item) in items.enumerated() {
            acc += item.size
            if acc * 2 >= total { splitIndex = i + 1; break }
        }
        splitIndex = min(max(splitIndex, 1), items.count - 1)
        let left = Array(items[0..<splitIndex])
        let right = Array(items[splitIndex...])
        let leftTotal = left.reduce(Int64(0)) { $0 + $1.size }
        let fraction = CGFloat(leftTotal) / CGFloat(total)
        if rect.width >= rect.height {
            let w = rect.width * fraction
            return split(left, CGRect(x: rect.minX, y: rect.minY, width: w, height: rect.height))
                + split(right, CGRect(x: rect.minX + w, y: rect.minY, width: rect.width - w, height: rect.height))
        } else {
            let h = rect.height * fraction
            return split(left, CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: h))
                + split(right, CGRect(x: rect.minX, y: rect.minY + h, width: rect.width, height: rect.height - h))
        }
    }

    static func color(for name: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.62, green: 0.56, blue: 0.62),
            Color(red: 0.72, green: 0.55, blue: 0.40),
            Color(red: 0.80, green: 0.45, blue: 0.28),
            Color(red: 0.66, green: 0.52, blue: 0.36),
            Color(red: 0.45, green: 0.62, blue: 0.42),
            Color(red: 0.55, green: 0.48, blue: 0.40),
            Color(red: 0.75, green: 0.62, blue: 0.30),
        ]
        var hash = 5381
        for byte in name.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        return palette[abs(hash) % palette.count]
    }
}

// MARK: - View

struct AnalyzeView: View {
    @State private var path: String = NSHomeDirectory()
    @State private var output: AnalyzeOutput?
    @State private var loading = false
    @State private var showLargeFiles = false
    @State private var trail: [String] = []
    @State private var hovered: UUID? = nil

    var body: some View {
        VStack(spacing: 0) {
            breadcrumbBar
            Divider().overlay(Color.white.opacity(0.08))
            HStack(spacing: 0) {
                sidebar
                    .frame(width: 280)
                Divider().overlay(Color.white.opacity(0.08))
                mainArea
            }
        }
        .task(id: path) {
            await scan()
        }
    }

    private var breadcrumbBar: some View {
        HStack(spacing: 6) {
            Button {
                navigate(to: "/")
            } label: {
                Text("整个磁盘")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            ForEach(Array(crumbs.enumerated()), id: \.offset) { idx, crumb in
                Image(systemName: "chevron.right")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.4))
                Button {
                    let sub = Array(crumbs[0...idx]).joined(separator: "/")
                    navigate(to: "/" + sub)
                } label: {
                    Text(crumb)
                        .font(.system(size: 13, weight: idx == crumbs.count - 1 ? .bold : .medium))
                        .foregroundStyle(.white.opacity(idx == crumbs.count - 1 ? 0.95 : 0.6))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if showLargeFiles {
                Text("最大文件")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            Button {
                showLargeFiles.toggle()
            } label: {
                Text(showLargeFiles ? "目录" : "最大文件")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            Button {
                Task { await scan(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var crumbs: [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("🪐").font(.system(size: 44))
                Text("\(output?.entries?.count ?? 0) 项 · ≥ \(SizeFormat.string(from: output?.totalSize ?? 0))")
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(16)

            Text(showLargeFiles ? "最大文件" : "当前目录")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.horizontal, 16)
                .padding(.bottom, 6)

            ScrollView {
                LazyVStack(spacing: 2) {
                    if loading {
                        ProgressView().padding()
                    }
                    if showLargeFiles {
                        ForEach(output?.largeFiles ?? [], id: \.path) { file in
                            sidebarRow(name: file.name, size: file.size, isDir: false, path: file.path)
                        }
                    } else {
                        ForEach((output?.entries ?? []).sorted { $0.size > $1.size }) { entry in
                            sidebarRow(name: entry.name, size: entry.size, isDir: entry.isDir, path: entry.path)
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
        }
        .background(Color.black.opacity(0.15))
    }

    private func sidebarRow(name: String, size: Int64, isDir: Bool, path: String) -> some View {
        Button {
            if isDir { navigate(to: path) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isDir ? "folder.fill" : "doc")
                    .foregroundStyle(isDir ? Color(red: 0.9, green: 0.75, blue: 0.4) : .white.opacity(0.5))
                    .font(.system(size: 12))
                Text(name)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Spacer()
                Text(loading ? "计算中" : SizeFormat.string(from: size))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
                if isDir {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var mainArea: some View {
        GeometryReader { geo in
            ZStack {
                if loading && output == nil {
                    ProgressView()
                } else if let output {
                    Canvas { context, size in
                        let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                        let tiles: [TreemapTile]
                        if showLargeFiles {
                            let fake = (output.largeFiles ?? []).map { file in
                                AnalyzeEntry(name: file.name, path: file.path, size: file.size, isDir: false)
                            }
                            tiles = TreemapLayout.layout(fake, bounds: bounds)
                        } else {
                            tiles = TreemapLayout.layout(output.entries ?? [], bounds: bounds)
                        }
                        for tile in tiles {
                            let inset = tile.rect.insetBy(dx: 2, dy: 2)
                            let color = TreemapLayout.color(for: tile.entry.name)
                            context.fill(Path(roundedRect: inset, cornerRadius: 6), with: .color(color.opacity(0.85)))
                            if hovered == tile.id {
                                context.stroke(Path(roundedRect: inset, cornerRadius: 6),
                                               with: .color(.white.opacity(0.9)), lineWidth: 2)
                            }
                            // Label when the tile is big enough.
                            if inset.width > 70 && inset.height > 40 {
                                let text = Text(tile.entry.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                                let sizeText = Text(SizeFormat.string(from: tile.entry.size))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.7))
                                context.draw(Text(tile.entry.name + "\n" + SizeFormat.string(from: tile.entry.size)),
                                             at: CGPoint(x: inset.midX, y: inset.midY))
                            }
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        // Click handling via transparent hit areas.
                            let bounds = CGRect(x: 0, y: 0, width: geo.size.width, height: geo.size.height)
                            let tiles = treemapTiles(for: output, bounds: bounds)
                            ForEach(tiles) { tile in
                                Color.clear
                                    .frame(width: max(tile.rect.width, 1), height: max(tile.rect.height, 1))
                                    .position(x: tile.rect.midX, y: tile.rect.midY)
                                    .contentShape(Rectangle())
                                    .onHover { inside in
                                        if inside {
                                            hovered = tile.id
                                            NSCursor.pointingHand.push()
                                        } else {
                                            if hovered == tile.id { hovered = nil }
                                            NSCursor.pop()
                                        }
                                    }
                                    .onTapGesture {
                                        if tile.entry.isDir { navigate(to: tile.entry.path) }
                                    }
                                    .contextMenu {
                                        Button("在 Finder 中显示") {
                                            NSWorkspace.shared.selectFile(tile.entry.path, inFileViewerRootedAtPath: "")
                                        }
                                        if tile.entry.isDir || tile.entry.size > 0 {
                                            Button("移到废纸篓", role: .destructive) {
                                                TrashHelper.moveToTrash(tile.entry.path)
                                            }
                                        }
                                    }
                            }
                    }
                }
            }
        }
        .padding(8)
    }

    private func treemapTiles(for output: AnalyzeOutput, bounds: CGRect) -> [TreemapTile] {
        if showLargeFiles {
            let fake = (output.largeFiles ?? []).map { file in
                AnalyzeEntry(name: file.name, path: file.path, size: file.size, isDir: false)
            }
            return TreemapLayout.layout(fake, bounds: bounds)
        }
        return TreemapLayout.layout(output.entries ?? [], bounds: bounds)
    }

    private func navigate(to path: String) {
        self.path = path
    }

    private func scan(force: Bool = false) async {
        loading = true
        let result = await AnalyzeClient.scan(path: path, force: force)
        await MainActor.run {
            output = result
            loading = false
        }
    }
}

// MARK: - Trash helper

enum TrashHelper {
    static let protectedPaths: Set<String> = [
        "/", "/System", "/Users", "/Applications", "/Library", "/private", "/usr",
        "/bin", "/sbin", "/etc", "/var", "/Volumes", "/opt", "/tmp", NSHomeDirectory(),
    ]

    static func isProtected(_ path: String) -> Bool {
        if protectedPaths.contains(path) { return true }
        // Never allow trashing anything shallower than /Users/<name>/<something>.
        let depth = path.split(separator: "/", omittingEmptySubsequences: true).count
        return depth < 2
    }

    static func moveToTrash(_ path: String) {
        guard !isProtected(path) else {
            NSSound.beep()
            return
        }
        let alert = NSAlert()
        alert.messageText = "移到废纸篓？"
        alert.informativeText = path
        alert.addButton(withTitle: "继续")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let escaped = path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Finder\" to delete POSIX file \"\(escaped)\""
        DispatchQueue.global().async {
            CommandRunner.run("/usr/bin/osascript", ["-e", script], timeout: 300)
        }
    }
}