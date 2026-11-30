import Foundation
import ThunderCore
import ThunderSession
import os

/// 把 agent hub 與 `live-status.json` 接到錄音與結束處理的時機點上（DESIGN.md 4.3、5.9 節，F1）。
///
/// 每個方法都會碰檔案，所以呼叫端要在背景執行（不在主執行緒、不在錄音路徑上）。
/// 失敗只記 log，不影響錄音與結束處理；只有「複製給 agent」（`prepareCopy`）失敗時丟出錯誤。
public struct AgentEntry: Sendable {
    public let hub: AgentHub
    public let workingRoot: URL
    public let libraryRoot: URL

    /// 測試用來安排交錯的時機點。
    public enum Checkpoint: Sendable {
        /// 重新整理掃描完、還沒寫任何連結。
        case refreshScanned
        /// 「複製給 agent」算好狀態、還沒寫出去。
        case copyComputed
    }

    private let checkpoint: (@Sendable (Checkpoint) -> Void)?

    public init(
        hub: AgentHub, workingRoot: URL, libraryRoot: URL, checkpoint: (@Sendable (Checkpoint) -> Void)? = nil
    ) {
        self.hub = hub
        self.workingRoot = workingRoot
        self.libraryRoot = libraryRoot
        self.checkpoint = checkpoint
    }

    /// App 啟動時：移除 `current`（啟動時不可能正在錄）；工作目錄裡異常結束的場次（`session.json` 還是 recording、
    /// 沒有人持有鎖）改寫成 interrupted；重新整理連結。沒有 `live-status.json` 的其他場次不補寫
    /// （Library 可能在 iCloud、有幾千場），按「複製給 agent」時才寫。
    public func launched() {
        hub.clearCurrent()
        for session in (try? SessionRecovery.findInterrupted(in: workingRoot)) ?? [] {
            let status = LiveStatus.make(
                meta: session.meta, directory: session.directory, state: .interrupted, elapsed: session.recordedDuration)
            attempt("把中斷的場次寫成 interrupted") { try status.write(to: session.directory) }
        }
        refresh()
    }

    /// 重新整理連結（App 啟動、回到前景）：照工作目錄與 Library 底下一層的場次修正，確認不見的移除。
    public func refresh(wait: Bool = true) {
        hub.refresh(working: workingRoot, library: libraryRoot) { checkpoint?(.refreshScanned) }
    }

    /// 開始錄音：建立入口與 `current`，寫第一份狀態，開始錄音中的定時更新。
    public func recordingStarted(id: UUID, reporter: LiveStatusReporter, wait: Bool = true) {
        let directory = reporter.directory.url
        attempt("建立入口") { try hub.link(id, to: directory) }
        attempt("建立 current") { try hub.setCurrent(directory) }
        attempt("寫狀態") { try reporter.update() }
        reporter.start()
    }

    /// 按了停止：停止定時更新、寫 finishing、移除 `current`。
    public func recordingStopping(reporter: LiveStatusReporter, wait: Bool = true) {
        reporter.finish()
        hub.clearCurrent()
    }

    /// 一場的資料夾換了位置或內容變了（結束處理的一步、教材下載完、重新產生摘要之後）：
    /// 修正入口、照 `session.json` 寫狀態。
    public func sessionChanged(_ directory: SessionDirectory) {
        guard let meta = try? directory.loadMeta() else { return }
        attempt("修正入口") { try hub.link(meta.id, to: directory.url) }
        let status = LiveStatus.make(
            meta: meta, directory: directory, state: LiveStatus.state(for: meta), elapsed: meta.durationSeconds)
        attempt("寫狀態") { try status.write(to: directory) }
    }

    /// 跑結束處理：每一步完成之後（搬進 Library、自動命名改名都在這裡面）先修正入口並寫狀態，再呼叫 `onProgress`；
    /// 某一步失敗時，也照當下的資料夾寫一次狀態，再丟出那個錯誤。
    @discardableResult
    public func finalize(
        _ directory: SessionDirectory, with finalizer: SessionFinalizer,
        onProgress: (@Sendable (FinalizationStep, SessionDirectory) -> Void)? = nil
    ) async throws -> SessionDirectory {
        let latest = Latest(directory)
        do {
            return try await finalizer.finalize(directory) { step, current in
                latest.value = current
                sessionChanged(current)
                onProgress?(step, current)
            }
        } catch {
            sessionChanged(latest.value)
            throw error
        }
    }

    /// 「複製給 agent」的準備：寫一份最新的 `live-status.json`、確保 `by-id/<UUID>` 存在，回傳寫出去的狀態。
    /// 錄音中的那一場傳 `reporter`（用錄音當下的狀態）。任何一件失敗都丟出錯誤，這時不該複製。
    public func prepareCopy(_ directory: SessionDirectory, reporter: LiveStatusReporter? = nil) throws -> LiveStatus {
        let status: LiveStatus
        if let reporter {
            status = try reporter.update()
        } else {
            status = try LiveStatus.make(directory: directory)
            checkpoint?(.copyComputed)
            try status.write(to: directory)
        }
        try hub.link(status.id, to: directory.url)
        return status
    }

    // MARK: 內部

    private static let log = Logger(subsystem: "io.github.ruan330.thunderflow", category: "agent")

    private func attempt<Value>(_ what: String, _ work: () throws -> Value) {
        do {
            _ = try work()
        } catch {
            Self.log.error("\(what, privacy: .public)失敗：\(error.localizedDescription, privacy: .public)")
        }
    }
}

/// 結束處理最後回報的資料夾（某一步失敗時寫狀態用）。
private final class Latest: @unchecked Sendable {
    // @unchecked Sendable：只在 `onProgress` 裡寫（結束處理依序呼叫），失敗時才讀，兩者不會同時發生。
    private let lock = NSLock()
    private var directory: SessionDirectory

    init(_ directory: SessionDirectory) {
        self.directory = directory
    }

    var value: SessionDirectory {
        get { lock.withLock { directory } }
        set { lock.withLock { directory = newValue } }
    }
}
