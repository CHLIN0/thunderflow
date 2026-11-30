import Foundation
import ThunderCore
import ThunderSession
import Synchronization
import os

/// 把 agent hub 與 `live-status.json` 接到錄音與結束處理的時機點上（DESIGN.md 4.3、5.9 節，F1）。
///
/// 所有寫入都經過同一個順序點（每個 hub 一條序列佇列）：開始、停止、結束處理的每一步、重新整理與「複製給 agent」
/// 照交出去的順序做，要寫什麼在輪到它時才照當下的檔案決定，所以較早算好的內容不會蓋掉較新的。
/// `wait: true`（預設）的呼叫會等它做完，呼叫端要在背景；App 的主執行緒用 `wait: false`。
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
    public func launched(wait: Bool = true) {
        perform(wait) {
            hub.clearCurrent()
            for session in (try? SessionRecovery.findInterrupted(in: workingRoot)) ?? [] {
                let status = LiveStatus.make(
                    meta: session.meta, directory: session.directory, state: .interrupted, elapsed: session.recordedDuration)
                attempt("把中斷的場次寫成 interrupted") { try status.write(to: session.directory) }
            }
        }
        refresh(wait: wait)
    }

    /// 重新整理連結（App 啟動、回到前景）：照工作目錄與 Library 底下一層的場次修正，確認不見的移除。
    ///
    /// 掃描（讀每一場的 `session.json`，Library 在 iCloud 時可能很慢）在順序點外面做，只把寫入分成幾個短的步驟排進去：
    /// 慢的掃描不會擋住結束處理。寫入時才看資料夾還在不在：掃描之後才被搬走的不寫（`AgentHub` 不寫指向不存在的
    /// 資料夾的連結），搬走它的那一方會寫上新的位置。`wait: false` 時掃描也在背景做。
    public func refresh(wait: Bool = true) {
        let scan = { [self] in
            let scanned = AgentHub.scan(working: workingRoot, library: libraryRoot)
            checkpoint?(.refreshScanned)
            let steps = hub.applySteps(scanned)
            for step in steps.dropLast() { queue.async(execute: step) }
            if let last = steps.last { perform(wait, last) }
        }
        if wait { scan() } else { DispatchQueue.global(qos: .utility).async(execute: scan) }
    }

    /// 開始錄音：建立入口與 `current`，寫第一份狀態，開始錄音中的定時更新。
    /// 停止已經先做了（`reporter` 已經結束）時什麼都不做：不重建 `current`、不再寫錄音中的狀態。
    public func recordingStarted(id: UUID, reporter: LiveStatusReporter, wait: Bool = true) {
        perform(wait) {
            guard !reporter.isFinished else { return }
            let directory = reporter.directory.url
            attempt("建立入口") { try hub.link(id, to: directory) }
            attempt("建立 current") { try hub.setCurrent(directory) }
            attempt("寫狀態") { try reporter.update() }
            reporter.start()
        }
    }

    /// 錄音中狀態變了（暫停、繼續、換來源、教材下載完）：寫一次最新的。按了停止之後不寫。
    public func recordingChanged(reporter: LiveStatusReporter, wait: Bool = true) {
        perform(wait) { if !reporter.isFinished { attempt("寫狀態") { try reporter.update() } } }
    }

    /// 按了停止：停止定時更新、寫 finishing、移除 `current`。
    public func recordingStopping(reporter: LiveStatusReporter, wait: Bool = true) {
        perform(wait) {
            reporter.finish()
            hub.clearCurrent()
        }
    }

    /// 一場的資料夾換了位置或內容變了（結束處理的一步、重新產生摘要之後）：修正入口、照**當下的** `session.json` 寫狀態。
    /// 資料夾已經不在（又被搬走了）時什麼都不寫：搬走它的那一方會再通知一次。
    public func sessionChanged(_ directory: SessionDirectory, wait: Bool = true) {
        perform(wait) { update(directory) }
    }

    /// 同上，但用 id 在工作目錄與 Library 找這一場現在的位置（例如教材下載完，不知道它現在在哪裡）。
    public func sessionChanged(id: UUID, wait: Bool = true) {
        perform(wait) { if let directory = locate(id) { update(directory) } }
    }

    /// 跑結束處理：每一步完成之後（搬進 Library、自動命名改名都在這裡面）先修正入口並寫狀態，再呼叫 `onProgress`；
    /// 某一步失敗時，也照當下的資料夾寫一次狀態，再丟出那個錯誤；沒有剩下的步驟時也寫一次。
    @discardableResult
    public func finalize(
        _ directory: SessionDirectory, with finalizer: SessionFinalizer,
        onProgress: (@Sendable (FinalizationStep, SessionDirectory) -> Void)? = nil
    ) async throws -> SessionDirectory {
        // 停止的交接（finishing、移除 current）排在前面：等它做完才開始，結束處理的第一筆寫入之前它一定已經寫好。
        // 不占住執行緒：排一個空的工作進順序點，輪到它時才繼續
        await withCheckedContinuation { continuation in queue.async { continuation.resume() } }
        let latest = Latest(directory)
        do {
            let final = try await finalizer.finalize(directory) { step, current in
                latest.value = current
                sessionChanged(current)
                onProgress?(step, current)
            }
            sessionChanged(final)
            return final
        } catch {
            sessionChanged(latest.value)
            throw error
        }
    }

    /// 「複製給 agent」的準備：寫一份最新的 `live-status.json`、確保 `by-id/<UUID>` 存在，回傳寫出去的狀態。
    /// 錄音中的那一場傳 `reporter`（用錄音當下的狀態）。任何一件失敗都丟出錯誤，這時不該複製。
    ///
    /// 在順序點上照當下的 `session.json` 算、寫：結束處理之後的那一筆一定排在後面，較舊的狀態不會蓋掉較新的。
    /// 資料夾已經不在、又有 `id` 時，先找它現在的位置。
    public func prepareCopy(
        _ directory: SessionDirectory, id: UUID? = nil, reporter: LiveStatusReporter? = nil
    ) throws -> LiveStatus {
        try queue.sync {
            var current = directory
            if !FileManager.default.fileExists(atPath: directory.metaURL.path), let id, let found = locate(id) {
                current = found
            }
            let status: LiveStatus
            if let reporter, !reporter.isFinished {
                status = try reporter.update()
            } else {
                status = try LiveStatus.make(directory: current)
                checkpoint?(.copyComputed)
                try status.write(to: current)
            }
            try hub.link(status.id, to: current.url)
            return status
        }
    }

    /// 同 `prepareCopy`，但不占住呼叫端的執行緒（App 從 Swift concurrency 呼叫）。
    public func prepareCopy(
        _ directory: SessionDirectory, id: UUID? = nil, reporter: LiveStatusReporter? = nil
    ) async throws -> LiveStatus {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try prepareCopy(directory, id: id, reporter: reporter) })
            }
        }
    }

    // MARK: 順序點

    /// 同一個 hub 的所有連結與 `live-status.json` 的寫入都在這一條序列佇列上，照交出去的順序做
    /// （`AgentEntry` 是值，App 每次重新建立，所以佇列依 hub 的位置共用）。
    private static let queues = Mutex<[String: DispatchQueue]>([:])

    private var queue: DispatchQueue {
        let key = hub.root.standardizedFileURL.path
        return Self.queues.withLock { queues in
            if let queue = queues[key] { return queue }
            let queue = DispatchQueue(label: "ThunderFlow.AgentEntry", qos: .utility)
            queues[key] = queue
            return queue
        }
    }

    /// `wait` 是 true 時等它做完（呼叫端在背景）；false 時排進去就返回（App 的主執行緒用：照呼叫的順序做）。
    private func perform(_ wait: Bool, _ work: @escaping @Sendable () -> Void) {
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    // MARK: 內部（在順序點上執行）

    private func update(_ directory: SessionDirectory) {
        guard let meta = try? directory.loadMeta() else { return }
        attempt("修正入口") { try hub.link(meta.id, to: directory.url) }
        let status = LiveStatus.make(
            meta: meta, directory: directory, state: LiveStatus.state(for: meta), elapsed: meta.durationSeconds)
        attempt("寫狀態") { try status.write(to: directory) }
    }

    private func locate(_ id: UUID) -> SessionDirectory? {
        (SessionLibrary.list(root: libraryRoot) + SessionLibrary.list(root: workingRoot)).first { $0.id == id }?.directory
    }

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
