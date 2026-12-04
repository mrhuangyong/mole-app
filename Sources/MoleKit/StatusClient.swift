import Foundation
import Observation

/// Owns the `mo status --watch` NDJSON stream and exposes the latest snapshot
/// plus short rolling histories for sparklines. Auto-restarts the stream with
/// backoff if it dies unexpectedly.
@Observable
public final class StatusClient {
    public enum ConnectionState: String, Sendable {
        case idle, connecting, live, error
    }

    public private(set) var snapshot: StatusSnapshot?
    public private(set) var connection: ConnectionState = .idle
    public private(set) var lastError: String?

    /// Rolling CPU usage samples (percent), newest last.
    public var cpuHistory: [Double] = []
    public var rxHistory: [Double] = []
    public var txHistory: [Double] = []
    public var memHistory: [Double] = []

    private var stream: ProcessStream?
    private var restarts = 0
    private var stoppedByUser = false
    private var restartTask: Task<Void, Never>?

    public init() {}

    public func start() {
        stoppedByUser = false
        connection = .connecting
        spawn()
    }

    public func stop() {
        stoppedByUser = true
        restartTask?.cancel()
        stream?.cancel()
        stream = nil
        connection = .idle
    }

    private func spawn() {
        guard let mo = MoleLocator.locate() else {
            connection = .error
            lastError = "未找到 mo 命令，请先安装 Mole（brew install mole）"
            return
        }
        let newStream = ProcessStream()
        newStream.onLine = { [weak self] line in
            Task { @MainActor [weak self] in
                self?.ingest(line)
            }
        }
        newStream.onExit = { [weak self] code in
            Task { @MainActor [weak self] in
                self?.handleExit(code: code)
            }
        }
        do {
            try newStream.start(executable: mo, arguments: ["status", "--watch", "--interval", "1s"])
            stream = newStream
        } catch {
            connection = .error
            lastError = "启动 mo status 失败：\(error.localizedDescription)"
        }
    }

    private func ingest(_ line: String) {
        guard let snap = StatusSnapshot.parse(line) else { return }
        snapshot = snap
        if connection != .live {
            connection = .live
            restarts = 0
        }
        if let usage = snap.cpu?.usage, usage >= 0 {
            cpuHistory.append(usage)
            if cpuHistory.count > 120 { cpuHistory.removeFirst(cpuHistory.count - 120) }
        }
        if let percent = snap.memory?.usedPercent {
            memHistory.append(percent)
            if memHistory.count > 120 { memHistory.removeFirst(memHistory.count - 120) }
        }
        if let hist = snap.networkHistory {
            if let rx = hist.rxHistory?.last {
                rxHistory.append(rx)
                if rxHistory.count > 120 { rxHistory.removeFirst(rxHistory.count - 120) }
            }
            if let tx = hist.txHistory?.last {
                txHistory.append(tx)
                if txHistory.count > 120 { txHistory.removeFirst(txHistory.count - 120) }
            }
        }
    }

    private func handleExit(code: Int32) {
        stream = nil
        guard !stoppedByUser else { return }
        // The first frames may be empty; if we never got a snapshot, retry.
        guard restarts < 5 else {
            connection = .error
            lastError = "mo status 流反复退出（code \(code)），请检查 mo 是否可用"
            return
        }
        restarts += 1
        connection = .connecting
        let delay = min(pow(2.0, Double(restarts)), 16)
        restartTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.spawn()
        }
    }
}