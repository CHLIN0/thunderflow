import Foundation
import ThunderCore
import ThunderSession
import ThunderTestKit
import ThunderUI

/// agent 入口的測試用場次：直接寫出資料夾，內容完全由測試決定。
enum AgentFixture {
    /// 2026-12-02T02:30:00Z（台北時間 10:30）。
    static let startedAt = Date(timeIntervalSince1970: 1_796_178_600)

    /// 一個暫存的工作目錄、Library 與 hub。
    struct Roots {
        let tmp: TemporaryDirectory
        var working: URL { tmp.url.appendingPathComponent("Working", isDirectory: true) }
        var library: URL { tmp.url.appendingPathComponent("Library", isDirectory: true) }
        var hub: AgentHub { AgentHub(root: tmp.url.appendingPathComponent("Agent", isDirectory: true)) }
        var entry: AgentEntry { AgentEntry(hub: hub, workingRoot: working, libraryRoot: library) }

        init(createRoots: Bool = true) throws {
            tmp = try TemporaryDirectory(prefix: "agent-entry")
            if createRoots {
                try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
            }
        }

        func finalizer(_ model: ScriptedTextModel? = nil, library: URL? = nil) -> SessionFinalizer {
            var options = FinalizationOptions(libraryRoot: library ?? self.library)
            options.textModel = model
            return SessionFinalizer(options: options)
        }
    }

    /// 在 `root` 底下建立一場（資料夾名稱預設是 UUID）：`session.json`，可以加上即時逐字稿與日誌。
    @discardableResult
    static func session(
        in root: URL, id: UUID = UUID(), folder: String? = nil, title: String = "Building Agents",
        state: SessionState = .recording, liveLines: [String]? = ["[10:30:12] Hello."], journal: Bool = false,
        configure: (inout SessionMeta) -> Void = { _ in }
    ) throws -> SessionDirectory {
        var meta = SessionMeta(
            id: id, title: title, startedAt: startedAt, state: state, source: "系統音訊", engine: "scripted",
            event: "AWS re:Invent 2026", speaker: "Jane Doe", keywords: ["Bedrock", "AgentCore"])
        configure(&meta)
        let directory = SessionDirectory(url: root.appendingPathComponent(folder ?? id.uuidString, isDirectory: true))
        try directory.create()
        try directory.saveMeta(meta)
        if let liveLines {
            let header = "# ThunderFlow 即時逐字稿｜\(title)｜2026-12-02 10:30 開始\n# 英文由語音自動辨識，可能有錯字；⚑ 是使用者標記的重點\n"
            try Data((header + liveLines.map { "\($0)\n" }.joined()).utf8).write(to: directory.liveTranscriptURL)
        }
        if journal {
            let writer = try JournalWriter(url: directory.journalURL)
            try writer.append(.source(CaptionText(text: "Welcome everyone.", kind: .segmentEnd, at: AudioTime(seconds: 2), segment: 0)))
            try writer.append(.translation(CaptionText(text: "歡迎各位。", kind: .segmentEnd, at: AudioTime(seconds: 3), segment: 0)))
            writer.close()
        }
        return directory
    }

    /// 前綴相同（短碼相同）的兩個 UUID。
    static let twins = (
        UUID(uuidString: "ABC12300-0000-4000-8000-000000000001")!, UUID(uuidString: "ABC12399-0000-4000-8000-000000000002")!
    )

    /// 摘要的回答（給沒有標題的場次自動命名）。
    static let summaryAnswer = """
        {"title":"自動命名的標題","one_liner":"一句話。","key_points":["重點"],"chapters":[],"glossary":[],"action_items":[]}
        """
}

extension AgentHub {
    /// 連結指向的資料夾路徑（標準化過，比較用）。
    func target(_ link: URL) -> String? { destination(of: link)?.standardizedFileURL.path }
}

extension URL {
    var standardPath: String { standardizedFileURL.path }
}

/// 檔案系統裡有沒有這個東西（不跟著符號連結走：壞掉的連結也算有）。
func exists(_ url: URL) -> Bool {
    (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
        || FileManager.default.fileExists(atPath: url.path)
}
