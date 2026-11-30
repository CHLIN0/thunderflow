import Foundation
import Testing
import ThunderCore
import ThunderEngines

/// 加速翻譯的範圍（DESIGN.md 5.6.2 節，F2）：`.finalsOnly` 時只有定稿類的請求（逐段定稿、整句，含重試與備援）帶處理等級，
/// 暫定譯文（逐段的、整句的）不帶。`.all` 是預設，和原本一樣全部都帶。
private struct TierDriver {
    var planner: TranslationPlanner
    private(set) var effects: [TranslationPlanner.Effect] = []

    init(_ configure: (inout TranslationPlanner.Configuration) -> Void) {
        var configuration = TranslationPlanner.Configuration()
        configure(&configuration)
        planner = TranslationPlanner(configuration: configuration)
    }

    @discardableResult
    mutating func run(_ new: [TranslationPlanner.Effect]) -> [TranslationPlanner.Effect] {
        effects += new
        return new
    }

    var started: [(request: Int, content: TextRequest)] {
        effects.compactMap { if case .start(let request, let content) = $0 { (request, content) } else { nil } }
    }

    var cancelled: [Int] {
        effects.compactMap { if case .cancel(let request) = $0 { request } else { nil } }
    }
}

/// 從請求的內容認出是哪一種請求（提示的標題各不相同）。
private enum Kind: Equatable {
    case segmentFinal, sentence, segmentProvisional, sentenceProvisional

    init(_ request: TextRequest) {
        if request.input.contains("這一句目前聽到的部分：") {
            self = .sentenceProvisional
        } else if request.input.contains("這一句：") {
            self = .sentence
        } else if request.input.contains("目前聽到的部分：") {
            self = .segmentProvisional
        } else {
            self = .segmentFinal
        }
    }

    var isFinal: Bool { self == .segmentFinal || self == .sentence }
}

/// 整句模式 × 暫定譯文 × 整句的暫定譯文的所有組合。
private let modes: [(sentences: Bool, provisional: Bool, sentenceProvisional: Bool)] = [
    (false, false, false), (false, true, false), (false, true, true), (false, false, true),
    (true, false, false), (true, true, false), (true, true, true), (true, false, true),
]

/// 一段話：先有進行中的文字（暫定譯文），然後這一段以句號確定（段的定稿、整句），
/// 沒有任何輸出到備援的時間（備援），第一個請求失敗（重試）。回傳所有送出的請求。
private func speak(
    tier: String?, scope: TranslationPlanner.ServiceTierScope,
    mode: (sentences: Bool, provisional: Bool, sentenceProvisional: Bool)
) -> [TextRequest] {
    var driver = TierDriver {
        $0.serviceTier = tier
        $0.serviceTierScope = scope
        $0.sentences = mode.sentences
        $0.provisional = mode.provisional
        $0.sentenceProvisional = mode.sentenceProvisional
    }
    driver.run(driver.planner.pendingText("One two three four", segment: 0, at: 0))
    driver.run(driver.planner.segmentFinished(0, text: "One two three four.", reason: .sentenceEnd, at: 0.5))
    // 備援：3 秒沒有輸出
    driver.run(driver.planner.advance(to: 3.5))
    // 重試：同一個工作的請求都失敗了
    let finals = driver.started.filter { Kind($0.content).isFinal }.map(\.request)
    for request in finals { driver.run(driver.planner.failed(request: request, at: 3.6)) }
    return driver.started.map(\.content)
}

@Suite("翻譯請求：加速翻譯的範圍")
struct ServiceTierScopeTests {
    @Test("預設的範圍是全部")
    func defaultScope() {
        #expect(TranslationPlanner.Configuration().serviceTierScope == .all)
    }

    @Test("只加速定稿：逐段定稿、整句（含備援與重試）帶 priority；逐段暫定與整句暫定不帶", arguments: modes.indices)
    func finalsOnly(index: Int) {
        let mode = modes[index]
        let requests = speak(tier: "priority", scope: .finalsOnly, mode: mode)
        let kinds = requests.map(Kind.init)
        #expect(kinds.filter { $0 == .segmentFinal }.count >= 3, "第一次、備援、重試")
        if mode.sentences { #expect(kinds.filter { $0 == .sentence }.count >= 3, "整句的第一次、備援、重試") }
        if mode.provisional {
            let expected: Kind = mode.sentences && mode.sentenceProvisional ? .sentenceProvisional : .segmentProvisional
            #expect(kinds.contains(expected), "這個組合有暫定譯文的請求")
        }
        for (request, kind) in zip(requests, kinds) {
            #expect(request.serviceTier == (kind.isFinal ? "priority" : nil), "\(kind) 的處理等級")
        }
    }

    @Test("範圍是全部：每一種請求都帶 priority（和原本一樣）", arguments: modes.indices)
    func all(index: Int) {
        let requests = speak(tier: "priority", scope: .all, mode: modes[index])
        #expect(!requests.isEmpty)
        #expect(requests.allSatisfy { $0.serviceTier == "priority" })
    }

    @Test("沒有指定處理等級：不論範圍，所有請求都不帶", arguments: modes.indices)
    func noTier(index: Int) {
        for scope in [TranslationPlanner.ServiceTierScope.all, .finalsOnly] {
            let requests = speak(tier: nil, scope: scope, mode: modes[index])
            #expect(!requests.isEmpty)
            #expect(requests.allSatisfy { $0.serviceTier == nil }, "範圍 \(scope)")
        }
    }

    @Test("簡體字的重試沿用定稿的處理等級")
    func simplifiedRetryKeepsTier() throws {
        var driver = TierDriver {
            $0.serviceTier = "priority"
            $0.serviceTierScope = .finalsOnly
            $0.provisional = false
        }
        driver.run(driver.planner.segmentFinished(0, text: "This is the default server.", at: 0))
        driver.run(driver.planner.completed(request: 0, text: "这是默认的服务器。", at: 1))
        #expect(driver.started.count == 2)
        let retry = try #require(driver.started.last?.content)
        #expect(retry.instructions.contains("簡體"))
        #expect(retry.serviceTier == "priority")
    }
}

@Suite("翻譯請求：請求統計")
struct TranslationStatisticsTests {
    @Test("一開始所有的數字都是 0")
    func empty() {
        let planner = TranslationPlanner(configuration: TranslationPlanner.Configuration())
        #expect(planner.statistics == TranslationPlanner.Statistics())
    }

    @Test("整句模式、整句的暫定譯文、只加速定稿：備援、重試、簡體字重試、取消都照實計數")
    func sentenceScenario() {
        var driver = TierDriver {
            $0.serviceTier = "priority"
            $0.serviceTierScope = .finalsOnly
            $0.sentences = true
            $0.provisional = true
            $0.sentenceProvisional = true
        }
        // r0：整句的暫定譯文
        driver.run(driver.planner.pendingText("One two three four", segment: 0, at: 0))
        // r1：段的定稿；這一句結束 → 取消 r0；r2：整句
        driver.run(driver.planner.segmentFinished(0, text: "One two three four.", reason: .sentenceEnd, at: 0.5))
        // r3、r4：段的定稿與整句的備援
        driver.run(driver.planner.advance(to: 3.5))
        // r1、r3 都失敗 → r5：段的定稿重試
        driver.run(driver.planner.failed(request: 1, at: 3.6))
        driver.run(driver.planner.failed(request: 3, at: 3.6))
        // 整句回來了：取消整句的備援 r4，以及這一句還在等的段 r5
        driver.run(driver.planner.completed(request: 2, text: "一二三四。", at: 3.7))
        // 第二句：r6 段的定稿、r7 整句；r6 是簡體字 → r8 簡體字重試
        driver.run(driver.planner.segmentFinished(1, text: "This is the default server.", reason: .sentenceEnd, at: 4))
        driver.run(driver.planner.completed(request: 6, text: "这是默认的服务器。", at: 4.5))
        driver.run(driver.planner.completed(request: 8, text: "這是預設的伺服器。", at: 5))
        driver.run(driver.planner.completed(request: 7, text: "這是預設的伺服器。", at: 5.2))

        #expect(driver.started.map(\.request) == Array(0...8))
        #expect(driver.cancelled.sorted() == [0, 4, 5])
        let expected = TranslationPlanner.Statistics(
            segmentFinals: .init(requests: 5, tiered: 5, hedges: 1, retries: 1, simplifiedRetries: 1),
            sentences: .init(requests: 3, tiered: 3, hedges: 1, retries: 0, simplifiedRetries: 0),
            segmentProvisionals: .init(),
            sentenceProvisionals: .init(requests: 1, tiered: 0, hedges: 0, retries: 0, simplifiedRetries: 0),
            cancelled: 3)
        #expect(driver.planner.statistics == expected)
    }

    @Test("逐段的暫定譯文：計數、不帶處理等級；這一段確定時取消的也算")
    func segmentProvisionalScenario() {
        var driver = TierDriver {
            $0.serviceTier = "priority"
            $0.serviceTierScope = .finalsOnly
        }
        driver.run(driver.planner.pendingText("One two three four", segment: 0, at: 0))
        driver.run(driver.planner.segmentFinished(0, text: "One two three four.", at: 0.5))
        driver.run(driver.planner.completed(request: 1, text: "一二三四。", at: 1))
        #expect(driver.cancelled == [0])
        let expected = TranslationPlanner.Statistics(
            segmentFinals: .init(requests: 1, tiered: 1),
            segmentProvisionals: .init(requests: 1, tiered: 0),
            cancelled: 1)
        #expect(driver.planner.statistics == expected)
    }

    @Test("範圍是全部：暫定譯文也算進帶處理等級的數字")
    func allScope() {
        var driver = TierDriver { $0.serviceTier = "priority" }
        driver.run(driver.planner.pendingText("One two three four", segment: 0, at: 0))
        driver.run(driver.planner.segmentFinished(0, text: "One two three four.", at: 0.5))
        #expect(driver.planner.statistics.segmentProvisionals == .init(requests: 1, tiered: 1))
        #expect(driver.planner.statistics.segmentFinals == .init(requests: 1, tiered: 1))
    }
}
