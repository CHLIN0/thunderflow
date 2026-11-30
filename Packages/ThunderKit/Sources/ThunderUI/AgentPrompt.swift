import Foundation
import ThunderCore

/// 「複製給 agent」的提示文字（DESIGN.md 4.3、4.6 節，F1）。純函式：同樣的輸入一定得到同樣的文字。
public enum AgentPrompt {
    /// - Parameters:
    ///   - status: 這一場複製時的狀態。
    ///   - hub: 入口所在的 hub；提示裡的路徑一律是 `by-id/<UUID>`（不用短碼）。
    ///   - timeZone: 開始時間用的時區。
    public static func text(status: LiveStatus, hub: AgentHub, timeZone: TimeZone = .current) -> String {
        ""
    }
}
