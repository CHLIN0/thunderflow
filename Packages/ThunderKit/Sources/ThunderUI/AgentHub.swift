import Foundation
import ThunderCore
import ThunderSession

/// 給 AI agent 的固定入口（agent hub，DESIGN.md 5.9 節，F1）：場次資料夾會搬移、改名，入口的路徑不變。
///
///     <hub>/
///     ├── by-id/<UUID>      符號連結，指向這一場「目前」的資料夾（唯一有保證的入口）
///     ├── by-id/TF-XXXXXX   短碼的別名，指向同一個資料夾（先占先贏，不保證每一場都有）
///     └── current           符號連結，指向正在錄（含暫停）的那一場；沒有在錄時不存在
///
/// 寫連結一律先建暫存連結再 rename 取代，不會留下半套的狀態；hub 不存在時自動建立。
public struct AgentHub: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// 短碼：`TF-` 加上 UUID 字串的前 6 個十六進位字元（大寫）。只是給人看的別名，不保證唯一。
    public static func shortCode(for id: UUID) -> String {
        ""
    }

    public var byIDDirectory: URL { root.appendingPathComponent("by-id", isDirectory: true) }
    public var currentURL: URL { root.appendingPathComponent("current") }

    /// 這一場的入口：`by-id/<UUID>`。
    public func entryURL(for id: UUID) -> URL { byIDDirectory.appendingPathComponent(id.uuidString) }

    /// 這一場的短碼別名：`by-id/TF-XXXXXX`。
    public func aliasURL(for id: UUID) -> URL { byIDDirectory.appendingPathComponent(Self.shortCode(for: id)) }

    /// 符號連結指向的路徑；不是符號連結（或不存在）時是 nil。
    public func destination(of link: URL) -> URL? {
        nil
    }

    /// 建立或修正這一場的入口（`by-id/<UUID>`）與短碼別名。
    @discardableResult
    public func link(_ id: UUID, to directory: URL) throws -> Bool {
        false
    }

    /// `current` 指向 `directory`。
    public func setCurrent(_ directory: URL) throws {}

    /// 移除 `current`。
    public func clearCurrent() {}

    /// 重新整理：照兩個根目錄底下一層的場次建立或修正每一場的連結；兩個根目錄都列得出來時，移除確認不見的連結。
    public func refresh(working: URL, library: URL) {}
}
