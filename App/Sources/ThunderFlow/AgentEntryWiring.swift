import AppKit
import Foundation
import ThunderCore
import ThunderSession
import ThunderUI

/// agent hub 的位置（DESIGN.md 5.9 節，F1）。
///
/// 預設是工作目錄旁的 `Agent/`（`~/Library/Application Support/ThunderFlow/Agent/`）。自動測試用啟動參數
/// `-agentPath <資料夾>` 換掉（只從啟動參數讀，和 `-workingPath`、`-libraryPath` 一樣）。只給 `-workingPath` 的實例
/// 也跟著放在那個工作目錄旁：不會在使用者的 hub 裡建暫存場次的連結，也不會在啟動時移除使用者正在錄的 `current`。
enum AgentHubLocation {
    static func root(workingRoot: URL) -> URL {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        if let path = arguments["agentPath"] as? String, !path.isEmpty { return URL(fileURLWithPath: path, isDirectory: true) }
        return workingRoot.deletingLastPathComponent().appendingPathComponent("Agent", isDirectory: true)
    }
}

/// 把 agent 入口接到 App 的時機點上。這裡只做組裝：連結與狀態檔的規則在 ThunderUI（`AgentEntry`，有測試）。
/// 碰檔案的工作一律在背景做，不在主執行緒、也不在錄音路徑上；失敗只記 log，不影響錄音與結束處理。
extension AppModel {
    var agentEntry: AgentEntry {
        AgentEntry(
            hub: AgentHub(root: AgentHubLocation.root(workingRoot: settings.workingRoot)),
            workingRoot: settings.workingRoot, libraryRoot: settings.libraryRoot)
    }

    /// 錄音中（含暫停）這一場的短碼；收尾中與沒有錄音時是 nil。
    var recordingShortCode: String? { recordingID.map(AgentHub.shortCode(for:)) }

    /// App 啟動時：移除 `current`、把異常結束的場次寫成 interrupted、重新整理連結；之後回到前景時再重新整理。
    func agentLaunched() {
        let entry = agentEntry
        Task.detached(priority: .utility) { entry.launched() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.agentRefresh() }
        }
    }

    /// 重新整理連結（回到前景）：使用者在 Finder 裡改名、在 Library 這一層搬動之後，連結跟上。
    func agentRefresh() {
        let entry = agentEntry
        Task.detached(priority: .utility) { entry.refresh() }
    }

    /// 開始錄音：建立入口與 `current`，開始寫 `live-status.json`（狀態變化時立刻寫，多了行時最多每 2 秒一次）。
    func agentRecordingStarted(_ recording: LiveRecording) {
        let reporter = LiveStatusReporter(directory: recording.directory) {
            .init(
                state: recording.isPaused ? .paused : .recording, elapsed: recording.audioTime.seconds,
                source: recording.sources)
        }
        agentReporter = reporter
        let entry = agentEntry
        let id = recording.id
        Task.detached(priority: .utility) { entry.recordingStarted(id: id, reporter: reporter) }
    }

    /// 暫停、繼續、換了來源：立刻寫一次最新的狀態。
    func agentStatusChanged() {
        guard let reporter = agentReporter else { return }
        Task.detached(priority: .utility) { try? reporter.update() }
    }

    /// 按了停止：寫 finishing、移除 `current`。等它寫完再交給結束處理，後面每一步的狀態才不會被它蓋掉。
    func agentRecordingStopping() async {
        guard let reporter = agentReporter else { return }
        agentReporter = nil
        let entry = agentEntry
        await Task.detached(priority: .userInitiated) { entry.recordingStopping(reporter: reporter) }.value
    }

    /// 教材下載完：`files.workshop` 跟著更新。錄音中的那一場照錄音當下的狀態寫；其他照 `session.json`。
    func agentWorkshopFinished(_ sessionID: UUID) {
        if sessionID == recordingID, let reporter = agentReporter {
            Task.detached(priority: .utility) { try? reporter.update() }
            return
        }
        let entry = agentEntry
        Task.detached(priority: .utility) {
            guard let directory = Self.locate(sessionID, in: entry) else { return }
            entry.sessionChanged(directory)
        }
    }

    /// 即時翻譯頁的「複製給 agent」：錄音中（含暫停）的這一場。
    @discardableResult
    func copyLiveForAgent() async -> Bool {
        guard let directory = recordingDirectory, let id = recordingID else { return false }
        return await copyForAgent(id: id, directory: directory, reporter: agentReporter)
    }

    /// 「複製給 agent」：先替這一場寫一份最新的 `live-status.json`、確保 `by-id/<UUID>` 存在，再把提示放進剪貼簿。
    /// 任何一件失敗就不複製，說明原因。即時翻譯頁、詳細頁與自我檢查都用這一個動作。
    @discardableResult
    func copyForAgent(id: UUID, directory: SessionDirectory, reporter: LiveStatusReporter? = nil) async -> Bool {
        let entry = agentEntry
        let result = await Task.detached(priority: .userInitiated) { () -> Result<String, any Error> in
            Result {
                // 處理中的場次可能剛搬進 Library 或改了名字：用 id 找它現在的位置
                let current = reporter == nil ? (Self.locate(id, in: entry) ?? directory) : directory
                let status = try entry.prepareCopy(current, reporter: reporter)
                return AgentPrompt.text(status: status, hub: entry.hub)
            }
        }.value
        switch result {
        case .success(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            notify(.copied, "已複製給 agent 的提示（\(AgentHub.shortCode(for: id))）")
            return true
        case .failure(let error):
            notify(.info, "沒辦法建立 agent 的入口：\(error.userFacingDescription)")
            return false
        }
    }

    /// 狀態列的短碼：點一下複製短碼。
    func copyShortCode() {
        guard let code = recordingShortCode else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        notify(.copied, "已複製短碼 \(code)")
    }

    /// 這一場現在的資料夾：工作目錄與 Library 底下一層，用 id 找（錄音中的場次不在過去錄音的清單裡）。
    nonisolated static func locate(_ id: UUID, in entry: AgentEntry) -> SessionDirectory? {
        let items = SessionLibrary.list(root: entry.libraryRoot) + SessionLibrary.list(root: entry.workingRoot)
        return items.first { $0.id == id }?.directory
    }
}

extension SelfTest {
    /// 自我檢查（A9）：印出 hub 的連結、`current` 有沒有、`live-status.json` 的 state 與 files，
    /// 再按一次「複製給 agent」（和按鈕同一個動作），印出剪貼簿的內容。
    static func reportAgent(_ model: AppModel, phase: String) async {
        let entry = model.agentEntry
        let target: (id: UUID, directory: SessionDirectory)?
        if let id = model.recordingID, let directory = model.recordingDirectory {
            target = (id, directory)
        } else if let latest = model.sessions.first {
            target = (latest.id, latest.directory)
        } else {
            target = nil
        }
        guard let target else {
            print("selfTest: agent[\(phase)] no session")
            return
        }
        let copied =
            model.recordingID == target.id
            ? await model.copyLiveForAgent() : await model.copyForAgent(id: target.id, directory: target.directory)
        let hub = entry.hub
        func describe(_ link: URL) -> String { hub.destination(of: link)?.path ?? "-" }
        print("selfTest: agent[\(phase)] hub=\(hub.root.path)")
        print("selfTest: agent[\(phase)] by-id=\(describe(hub.entryURL(for: target.id)))")
        print("selfTest: agent[\(phase)] alias \(AgentHub.shortCode(for: target.id))=\(describe(hub.aliasURL(for: target.id)))")
        print("selfTest: agent[\(phase)] current=\(describe(hub.currentURL))")
        let current = Self.statusDirectory(hub: hub, id: target.id) ?? target.directory
        if let status = try? LiveStatus.read(from: current) {
            let files = status.files
            print(
                "selfTest: agent[\(phase)] status state=\(status.state.rawValue) elapsed=\(status.elapsed) lines=\(status.transcriptLines) "
                    + "files live=\(files.live ?? "null") transcript=\(files.transcript ?? "null") "
                    + "summary=\(files.summary ?? "null") workshop=\(files.workshop ?? "null")")
        } else {
            print("selfTest: agent[\(phase)] status unreadable")
        }
        print("selfTest: agent[\(phase)] copied=\(copied)")
        for line in (NSPasteboard.general.string(forType: .string) ?? "").split(separator: "\n", omittingEmptySubsequences: false) {
            print("selfTest: agent[\(phase)] clipboard| \(line)")
        }
        fflush(stdout)
    }

    /// 入口指向的資料夾（`by-id/<UUID>`）。
    private static func statusDirectory(hub: AgentHub, id: UUID) -> SessionDirectory? {
        hub.destination(of: hub.entryURL(for: id)).map { SessionDirectory(url: $0) }
    }
}
