import Foundation
import Testing
import ThunderEngines

/// 設定頁的「加速翻譯」（DESIGN.md 4.7 節，F2）：新鍵 `translationSpeed`（off／finals／all），沒有新鍵時看舊鍵 `fastTranslation`。
@Suite("加速翻譯的設定")
struct TranslationSpeedTests {
    @Test("只有舊鍵：true 讀成全部，false 讀成關閉；兩個都沒有是關閉")
    func legacy() {
        #expect(TranslationSpeed.resolve(stored: nil, legacyFastTranslation: true) == .all)
        #expect(TranslationSpeed.resolve(stored: nil, legacyFastTranslation: false) == .off)
        #expect(TranslationSpeed.resolve(stored: nil, legacyFastTranslation: nil) == .off)
    }

    @Test("有新鍵就用新鍵，不管舊鍵", arguments: [true, false])
    func newKeyWins(legacy: Bool) {
        #expect(TranslationSpeed.resolve(stored: "off", legacyFastTranslation: legacy) == .off)
        #expect(TranslationSpeed.resolve(stored: "finals", legacyFastTranslation: legacy) == .finals)
        #expect(TranslationSpeed.resolve(stored: "all", legacyFastTranslation: legacy) == .all)
    }

    @Test("新鍵的值看不懂：當成沒有新鍵")
    func unknownValue() {
        #expect(TranslationSpeed.resolve(stored: "fast", legacyFastTranslation: true) == .all)
        #expect(TranslationSpeed.resolve(stored: "", legacyFastTranslation: false) == .off)
    }

    @Test("鍵名與存的值")
    func keys() {
        #expect(TranslationSpeed.key == "translationSpeed")
        #expect(TranslationSpeed.legacyKey == "fastTranslation")
        #expect(TranslationSpeed.allCases.map(\.rawValue) == ["off", "finals", "all"])
    }

    @Test("三個選項對到處理等級與範圍；預估費用在只加速定稿與全部都照加速算")
    func mapping() {
        #expect(TranslationSpeed.off.serviceTier == nil)
        #expect(TranslationSpeed.off.scope == .all)
        #expect(TranslationSpeed.finals.serviceTier == "priority")
        #expect(TranslationSpeed.finals.scope == .finalsOnly)
        #expect(TranslationSpeed.all.serviceTier == "priority")
        #expect(TranslationSpeed.all.scope == .all)
        #expect(!TranslationSpeed.off.isAccelerated)
        #expect(TranslationSpeed.finals.isAccelerated)
        #expect(TranslationSpeed.all.isAccelerated)
    }

    @Test("套用到翻譯的設定：只改處理等級與範圍", arguments: TranslationSpeed.allCases)
    func apply(speed: TranslationSpeed) {
        var configuration = TranslationPlanner.Configuration()
        configuration.serviceTier = "flex"
        configuration.serviceTierScope = .finalsOnly
        var expected = TranslationPlanner.Configuration()
        expected.serviceTier = speed.serviceTier
        expected.serviceTierScope = speed.scope
        speed.apply(to: &configuration)
        #expect(configuration == expected)
    }

}
