import Foundation
import Testing
import ThunderCore
import ThunderUI

@Suite("給 agent 的短碼與提示（F1）")
struct AgentPromptTests {
    private static let id = UUID(uuidString: "6f1c2a9b-1111-4222-8333-444455556666")!
    private static let hub = AgentHub(root: URL(fileURLWithPath: "/Users/someone/Library/Application Support/ThunderFlow/Agent"))
    private static let taipei = TimeZone(identifier: "Asia/Taipei")!

    private func status(
        title: String = "Building Agents", event: String = "AWS re:Invent 2026", speaker: String = "",
        state: LiveStatus.State = .recording, elapsed: Int = 2538
    ) -> LiveStatus {
        LiveStatus(
            id: Self.id, short: "TF-6F1C2A", title: title, event: event, speaker: speaker, state: state,
            startedAt: Date(timeIntervalSince1970: 1_796_178_600), updatedAt: Date(timeIntervalSince1970: 1_796_181_138),
            elapsed: elapsed, transcriptLines: 12, source: "系統音訊", keywords: [], files: .init(live: "live-transcript.txt"))
    }

    @Test("短碼是 TF- 加上 UUID 字串的前 6 個十六進位字元（大寫）；同一個 UUID 永遠得到同一個短碼")
    func shortCode() {
        #expect(AgentHub.shortCode(for: Self.id) == "TF-6F1C2A")
        #expect(AgentHub.shortCode(for: Self.id) == AgentHub.shortCode(for: UUID(uuidString: Self.id.uuidString)!))
        let other = UUID(uuidString: "00ab9f00-0000-4000-8000-0000000000ff")!
        #expect(AgentHub.shortCode(for: other) == "TF-00AB9F")
    }

    @Test("短碼的別名放在 by-id/ 底下，入口是 by-id/<UUID>")
    func paths() {
        let root = Self.hub.root.path
        #expect(Self.hub.entryURL(for: Self.id).path == "\(root)/by-id/6F1C2A9B-1111-4222-8333-444455556666")
        #expect(Self.hub.aliasURL(for: Self.id).path == "\(root)/by-id/TF-6F1C2A")
        #expect(Self.hub.currentURL.path == "\(root)/current")
    }

    @Test("提示文字和 brief 第 4 點逐字一致：空欄位是「（無）」、已錄是 時:分:秒、開始是本地時間、路徑是 UUID 的入口")
    func fullText() {
        let entry = "/Users/someone/Library/Application Support/ThunderFlow/Agent/by-id/6F1C2A9B-1111-4222-8333-444455556666"
        let expected = """
            你正在協助我處理一場 ThunderFlow 錄音（現場英文演講或會議，App 即時翻成中文）。

            場次
            - 場次 ID：6F1C2A9B-1111-4222-8333-444455556666（短碼 TF-6F1C2A）
            - 標題／活動／講者：Building Agents／AWS re:Invent 2026／（無）
            - 開始：2026-12-02 10:30；複製時狀態：recording，已錄 00:42:18

            一律從固定入口讀（資料夾之後會搬移、改名，入口會跟著更新）
            - 入口：\(entry)
            - 最新狀態：\(entry)/live-status.json
            - 錄音中的即時逐字稿：\(entry)/live-transcript.txt（英文、只追加；一段確定才加一行，比畫面晚 1–3 秒）
            - 結束後：\(entry)/transcript.md（中英對照）、summary.md
            - 教材：\(entry)/workshop/

            怎麼讀
            - 每次開始前先讀 live-status.json：files 裡有值的檔案才存在。
            - 第一次讀：files.transcript 有值就讀整份 transcript.md；否則讀整份 live-transcript.txt，記住讀到第幾行。
            - 之後只讀 live-transcript.txt 新增的行；在背景追新內容（例如 Claude Code 的 Monitor 搭配 tail -f），沒有這種工具時，等我說「更新」再讀。
            - files.transcript 一出現就改讀 transcript.md（即時逐字稿會被刪掉）。state 是 interrupted 表示 App 異常結束，內容停在那裡。

            規則
            - 只讀，不要修改、搬移或刪除資料夾裡的檔案。
            - 引用時附 [時:分:秒]；英文是語音辨識，專有名詞可能聽錯。
            - 用繁體中文（台灣用語）回答，技術詞保留英文。

            我要你做的事：
            """
        #expect(AgentPrompt.text(status: status(), hub: Self.hub, timeZone: Self.taipei) == expected)
    }

    @Test("標題、活動、講者都空著時都寫「（無）」；只有空白也算空的；狀態照 live-status.json 的英文值")
    func emptyFields() {
        let text = AgentPrompt.text(
            status: status(title: "", event: "  ", speaker: "", state: .finished, elapsed: 3_725), hub: Self.hub,
            timeZone: Self.taipei)
        #expect(text.contains("- 標題／活動／講者：（無）／（無）／（無）\n"))
        #expect(text.contains("複製時狀態：finished，已錄 01:02:05\n"))
    }

    @Test("提示裡的入口不用短碼")
    func noAliasPath() {
        let text = AgentPrompt.text(status: status(), hub: Self.hub, timeZone: Self.taipei)
        #expect(!text.contains("by-id/TF-"))
        #expect(text.contains(Self.hub.entryURL(for: Self.id).path + "/live-status.json"))
    }
}
