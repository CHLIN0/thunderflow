/// 設定頁的「加速翻譯」（DESIGN.md 4.7 節，F2）：關閉、只加速定稿、全部。
///
/// 存在 UserDefaults 的 `translationSpeed`（值是 rawValue）。原本是開關 `fastTranslation`：
/// 沒有新鍵時，舊鍵是 true 讀成「全部」，否則「關閉」。使用者選過之後只寫新鍵。
public enum TranslationSpeed: String, Sendable, CaseIterable {
    case off
    case finals
    case all

    public static let key = "translationSpeed"
    public static let legacyKey = "fastTranslation"

    /// 讀取規則：新鍵的值看得懂就用新鍵；否則看舊鍵。
    public static func resolve(stored: String?, legacyFastTranslation: Bool?) -> TranslationSpeed {
        if let stored, let speed = TranslationSpeed(rawValue: stored) { return speed }
        return legacyFastTranslation == true ? .all : .off
    }

    /// 翻譯請求用的處理等級（OpenAI 的 Fast mode 是 `priority`）。
    public var serviceTier: String? { self == .off ? nil : "priority" }

    /// 處理等級用在哪些請求。
    public var scope: TranslationPlanner.ServiceTierScope { self == .finals ? .finalsOnly : .all }

    /// 預估費用要不要照加速算。只加速定稿也照加速算（上限估計，偏高；DESIGN.md 4.3 節）。
    public var isAccelerated: Bool { self != .off }

    /// 設定這一場的翻譯：只改處理等級與範圍。
    public func apply(to configuration: inout TranslationPlanner.Configuration) {
        configuration.serviceTier = serviceTier
        configuration.serviceTierScope = scope
    }
}
