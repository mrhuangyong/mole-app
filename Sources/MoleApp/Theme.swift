import SwiftUI
import MoleKit

enum Tab: String, CaseIterable, Identifiable {
    case clean, software, optimize, analyze, status
    var id: String { rawValue }

    var label: String {
        switch self {
        case .clean: return "清理"
        case .software: return "软件"
        case .optimize: return "优化"
        case .analyze: return "分析"
        case .status: return "状态"
        }
    }

    /// Window background tint, matching each screen's mood.
    var background: Color {
        switch self {
        case .clean: return Color(red: 0.11, green: 0.13, blue: 0.20)
        case .software: return Color(red: 0.20, green: 0.12, blue: 0.12)
        case .optimize: return Color(red: 0.15, green: 0.13, blue: 0.12)
        case .analyze: return Color(red: 0.20, green: 0.14, blue: 0.10)
        case .status: return Color(red: 0.18, green: 0.16, blue: 0.10)
        }
    }

    var backgroundDeep: Color {
        switch self {
        case .clean: return Color(red: 0.07, green: 0.09, blue: 0.15)
        case .software: return Color(red: 0.13, green: 0.08, blue: 0.08)
        case .optimize: return Color(red: 0.10, green: 0.09, blue: 0.08)
        case .analyze: return Color(red: 0.13, green: 0.09, blue: 0.06)
        case .status: return Color(red: 0.12, green: 0.11, blue: 0.06)
        }
    }
}

/// App-wide shared services (status stream, history stats).
@Observable
final class AppServices {
    static let shared = AppServices()
    let status = StatusClient()
    var history: [HistorySession] = []
    var historyLoaded = false

    private init() {}

    func refreshHistory() async {
        if let output = await MaintenanceClient.history() {
            history = output.sessions ?? []
            historyLoaded = true
        }
    }

    /// Sums freed bytes across clean sessions (for the menu bar stats).
    var cleanedBytes: Int64 {
        history.filter { $0.command == "clean" }.reduce(Int64(0)) { $0 + (SizeFormat.bytes(from: $1.size) ?? 0) }
    }

    var cleanedItems: Int {
        history.filter { $0.command == "clean" }.reduce(0) { $0 + ($1.items ?? 0) }
    }
}

enum SizeFormat {
    static func string(from bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// Parses Mole-style sizes like "1.59GB", "504KB", "999.9 MB".
    static func bytes(from text: String?) -> Int64? {
        guard let text else { return nil }
        let cleaned = text.replacingOccurrences(of: " ", with: "").uppercased()
        let units: [(String, Int64)] = [
            ("TB", 1_000_000_000_000), ("GB", 1_000_000_000), ("MB", 1_000_000), ("KB", 1_000), ("B", 1),
        ]
        for (unit, factor) in units {
            if cleaned.hasSuffix(unit + "D") || cleaned.hasSuffix(unit) {
                let numberText = String(cleaned.dropLast(unit.count))
                if let value = Double(numberText) {
                    return Int64(value * Double(factor))
                }
            }
        }
        if let value = Double(cleaned) { return Int64(value) }
        return nil
    }

    static func compactDouble(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}