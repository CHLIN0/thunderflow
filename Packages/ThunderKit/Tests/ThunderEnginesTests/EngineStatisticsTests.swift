import Foundation
import Testing
import ThunderCore
import ThunderEngines
import ThunderTestKit

/// 引擎的請求統計（DESIGN.md 5.6.2 節，F2）：跑完一場之後讀一次，數字和文字模型實際收到的請求一致。
@Suite("轉錄＋翻譯引擎：請求統計")
struct EngineStatisticsTests {
    @Test("只加速定稿：跑完之後的統計和文字模型收到的請求一致；暫定譯文不帶處理等級")
    func statisticsMatchRequests() async throws {
        let connector = ReplayConnector(fixture: try RealtimeFixture.load("keynote-single-turn"))
        let model = ScriptedTextModel { request, index in
            if request.input.contains("這一句目前聽到的部分") { return .text("暫定 \(index)") }
            return .text(request.input.contains("這一句：") ? "整句 \(index)。" : "段 \(index)")
        }
        var configuration = TranscribeTranslateEngine.Configuration()
        configuration.link.backoffBase = 0.01
        configuration.link.jitter = 0
        configuration.translation.provisional = true
        configuration.translation.sentences = true
        configuration.translation.sentenceProvisional = true
        configuration.translation.serviceTier = "priority"
        configuration.translation.serviceTierScope = .finalsOnly
        let engine = TranscribeTranslateEngine(
            configuration: configuration, apiKey: "sk-test-FAKEKEY-0123456789abcdef", connector: connector, textModel: model)
        #expect(engine.translationStatistics == TranslationPlanner.Statistics(), "還沒開始時都是 0")

        let (audio, input) = AsyncStream<AudioChunk>.makeStream()
        let events = LockedValue<[CaptionEvent]>([])
        let ended = LockedValue(false)
        let reader = Task {
            for await event in engine.run(audio: audio, config: EngineConfig()) { events.withValue { $0.append(event) } }
            ended.withValue { $0 = true }
        }
        defer { reader.cancel() }

        #expect(await waitUntil(timeout: .seconds(5)) { events.value.contains(.status(.live)) || ended.value })
        let chunk = Signal.audioChunks(Signal.silence(count: 4_800)).first!
        for second in 0..<30 {
            for part in 0..<5 {
                var next = chunk
                next.startTime = AudioTime(seconds: Double(second) + Double(part) * 0.2)
                input.yield(next)
            }
            let target = Double(second + 1) - 0.5
            #expect(await waitUntil(timeout: .seconds(5)) { connector.receivedAudioSeconds >= target || ended.value })
        }
        input.finish()
        #expect(await waitUntil(timeout: .seconds(10)) { ended.value }, "引擎要在時限內結束")

        let statistics = engine.translationStatistics
        let kinds = [statistics.segmentFinals, statistics.sentences, statistics.segmentProvisionals, statistics.sentenceProvisionals]
        let total = kinds.map(\.requests).reduce(0, +)
        #expect(statistics.segmentFinals.requests > 0)
        #expect(statistics.sentences.requests > 0)
        #expect(statistics.sentenceProvisionals.requests > 0)
        #expect(statistics.segmentFinals.tiered == statistics.segmentFinals.requests)
        #expect(statistics.sentences.tiered == statistics.sentences.requests)
        #expect(statistics.sentenceProvisionals.tiered == 0)
        #expect(statistics.segmentProvisionals.tiered == 0)
        // 被取消之前就送出的請求也會到文字模型：等它們都到
        #expect(await waitUntil(timeout: .seconds(5)) { model.requests.count == total }, "統計的請求數和文字模型收到的一致")
        let tiered = model.requests.filter { $0.serviceTier == "priority" }.count
        #expect(tiered == kinds.map(\.tiered).reduce(0, +))
        #expect(model.requests.filter { $0.input.contains("這一句目前聽到的部分") }.allSatisfy { $0.serviceTier == nil })
    }
}
