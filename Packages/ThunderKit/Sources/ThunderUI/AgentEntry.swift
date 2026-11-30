import Foundation
import ThunderCore
import ThunderSession

/// 把 agent hub 與 `live-status.json` 接到錄音與結束處理的時機點上（DESIGN.md 4.3、5.9 節，F1）。
///
/// 全部在背景執行、失敗只記 log，不影響錄音與結束處理；只有「複製給 agent」（`prepareCopy`）失敗時丟出錯誤。
public struct AgentEntry: Sendable {
    public let hub: AgentHub
    public let workingRoot: URL
    public let libraryRoot: URL

    public init(hub: AgentHub, workingRoot: URL, libraryRoot: URL) {
        self.hub = hub
        self.workingRoot = workingRoot
        self.libraryRoot = libraryRoot
    }

    /// App 啟動時：移除 `current`；工作目錄裡異常結束的場次改寫成 interrupted；重新整理連結。
    /// 沒有 `live-status.json` 的其他場次不補寫。
    public func launched() {}

    /// 重新整理連結（回到前景、改名之後）。
    public func refresh() {}

    /// 開始錄音：建立入口與 `current`，寫第一份狀態。
    public func recordingStarted(id: UUID, reporter: LiveStatusReporter) {}

    /// 按了停止：寫 finishing、移除 `current`。
    public func recordingStopping(reporter: LiveStatusReporter) {}

    /// 一場的資料夾換了位置或內容變了（結束處理的一步、教材下載完、重新產生摘要）：修正入口、照 `session.json` 寫狀態。
    public func sessionChanged(_ directory: SessionDirectory) {}

    /// 跑結束處理：每一步完成或失敗之後修正入口並寫狀態，再呼叫 `onProgress`。
    @discardableResult
    public func finalize(
        _ directory: SessionDirectory, with finalizer: SessionFinalizer,
        onProgress: (@Sendable (FinalizationStep, SessionDirectory) -> Void)? = nil
    ) async throws -> SessionDirectory {
        try await finalizer.finalize(directory, onProgress: onProgress)
    }

    /// 「複製給 agent」的準備：寫一份最新的 `live-status.json`、確保 `by-id/<UUID>` 存在，回傳狀態。
    /// 錄音中的那一場傳 `reporter`。任何一件失敗都丟出錯誤。
    public func prepareCopy(_ directory: SessionDirectory, reporter: LiveStatusReporter? = nil) throws -> LiveStatus {
        throw CocoaError(.fileWriteUnknown)
    }
}
