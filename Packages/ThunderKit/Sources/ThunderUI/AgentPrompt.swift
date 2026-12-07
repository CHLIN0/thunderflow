import Foundation
import ThunderCore

/// 「複製給 agent」的提示文字（DESIGN.md 4.3、4.6 節，F1）。純函式：同樣的輸入一定得到同樣的文字。
///
/// 文字照 brief 第 4 點，不要改寫：agent 照它找入口、讀狀態檔與逐字稿。最後一行「我要你做的事：」之後沒有換行，
/// 使用者貼上之後直接接著打字。
public enum AgentPrompt {
    /// - Parameters:
    ///   - status: 這一場複製時的狀態。
    ///   - hub: 入口所在的 hub；提示裡的路徑一律是 `by-id/<UUID>`（不用短碼）。
    ///   - timeZone: 開始時間用的時區。
    public static func text(status: LiveStatus, hub: AgentHub, timeZone: TimeZone = .current) -> String {
        let entry = hub.entryURL(for: status.id).path
        return """
            你正在協助我處理一場 ThunderFlow 錄音（現場英文演講或會議，App 即時翻成中文）。

            場次
            - 場次 ID：\(status.id.uuidString)（短碼 \(status.short)）
            - 標題／活動／講者：\(field(status.title))／\(field(status.event))／\(field(status.speaker))
            - 開始：\(localTime(status.startedAt, timeZone: timeZone))；複製時狀態：\(status.state.rawValue)，已錄 \(Timecode.clock(Double(status.elapsed)))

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
    }

    /// 空的欄位（只有空白也算）寫「（無）」；換行換成空白，一個欄位只占一行。
    private static func field(_ value: String) -> String {
        let line = TextFlow.singleLine(value).trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? "（無）" : line
    }

    /// 本地時間 `yyyy-MM-dd HH:mm`。
    private static func localTime(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func padded(_ value: Int?, _ width: Int) -> String {
            let digits = String(value ?? 0)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(padded(parts.year, 4))-\(padded(parts.month, 2))-\(padded(parts.day, 2)) "
            + "\(padded(parts.hour, 2)):\(padded(parts.minute, 2))"
    }
}
