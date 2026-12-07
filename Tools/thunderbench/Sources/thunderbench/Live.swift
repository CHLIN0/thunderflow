import Foundation
import ThunderCore
import ThunderEngines

/// 用正式的引擎以即時速度處理一個音檔，印出每個字幕事件。會產生 API 費用。
///
/// 用來在接上麥克風與畫面之前，確認整個引擎（轉錄連線、停頓偵測、切段、翻譯）對真正的服務是通的。
func live(_ arguments: Arguments) async throws {
    // --dry-run：只組好設定、印出「設定：」那一行就結束（不讀音檔、不讀 API Key、不連網）
    let dryRun = arguments.flags.contains("dry-run")
    guard dryRun || arguments.positional.count >= 2 else {
        fail("用法：thunderbench live <音檔.wav> [--seconds N] [--events <事件.jsonl>] [--sentences] [--sentence-provisional] [--dry-run]")
    }
    let quiet = arguments.flags.contains("quiet")

    var configuration = TranscribeTranslateEngine.Configuration()
    configuration.link.settings.delay = arguments.string("delay", default: "low")
    configuration.translation.provisional = !arguments.flags.contains("no-provisional")
    configuration.translation.sentences = arguments.flags.contains("sentences")
    // 整句的暫定譯文（DESIGN.md 5.6.2 節）：和 App 相同的設定是 --sentences --sentence-provisional
    configuration.translation.sentenceProvisional = arguments.flags.contains("sentence-provisional")
    configuration.translation.provisionalWords = Int(arguments.double("provisional-words", default: 3))
    configuration.translation.provisionalInterval = arguments.double("provisional-interval", default: 1)
    if let first = arguments.options["provisional-first-words"].flatMap(Int.init) {
        configuration.translation.sentenceProvisionalFirstWords = first
    }
    // 優先處理（OpenAI 的 service_tier，例如 priority）：較快、單價較高
    applyTierAndTiming(arguments, to: &configuration.translation)
    if let path = arguments.options["keywords"] {
        let keywords = try String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8)
            .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        configuration.link.settings.keywords = keywords
        configuration.translation.keywords = keywords
    }
    if let title = arguments.options["title"] {
        configuration.translation.title = title
        configuration.link.settings.prompt = "Talk title: \(title)"
    }
    print(configurationLine(configuration.translation))
    fflush(stdout)
    if dryRun { return }

    let audio = try WavAudio.read(URL(fileURLWithPath: arguments.positional[1]))
    guard audio.sampleRate == 24_000 else { fail("音檔必須是 24 kHz（目前 \(audio.sampleRate)）") }
    let seconds = min(arguments.double("seconds", default: audio.duration), audio.duration)
    let key = apiKey()
    let engine = TranscribeTranslateEngine(configuration: configuration, apiKey: key, textModel: OpenAITextModel(apiKey: key))

    let (stream, input) = AsyncStream<AudioChunk>.makeStream()
    let clock = ContinuousClock()
    let started = clock.now
    func elapsed() -> Double {
        let duration = clock.now - started
        return Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
    }

    // 以即時速度送出：每 200 ms 一包
    let pcm = audio.pcmData
    let feeder = Task {
        let chunkBytes = 9_600
        var offset = 0
        var index = 0
        while offset < pcm.count, Double(index) * 0.2 < seconds {
            let end = min(offset + chunkBytes, pcm.count)
            input.yield(AudioChunk(pcm16: pcm.subdata(in: offset..<end), sampleRate: 24_000, startTime: AudioTime(seconds: Double(index) * 0.2)))
            offset = end
            index += 1
            let due = Double(index) * 0.2
            let wait = due - elapsed()
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        }
        input.finish()
    }

    var segmentEndedAt: [Int: Double] = [:]
    var segmentStartedAt: [Int: Double] = [:]
    var finalDelays: [Double] = []
    var firstChineseDelays: [Double] = []
    var seenChinese: Set<Int> = []
    var english: [Int: String] = [:]
    var chinese: [Int: String] = [:]
    var provisionalCount = 0
    var sentenceCount = 0
    var billed = 0.0
    var line = ""

    func stamp() -> String { String(format: "[%6.2f]", elapsed()) }
    func flushLine() {
        if !line.isEmpty, !quiet { print("\(stamp()) EN … \(line.trimmingCharacters(in: .whitespaces))") }
        line = ""
    }

    // --events：每個事件寫成一行 JSON（經過的秒數、種類、段號、文字），給分析腳本重建畫面上每一刻顯示的字
    let events: FileHandle? = arguments.options["events"].map { path in
        guard FileManager.default.createFile(atPath: path, contents: nil), let handle = FileHandle(forWritingAtPath: path) else {
            fail("無法寫入 \(path)")
        }
        return handle
    }
    func record(_ kind: String, _ text: CaptionText? = nil, _ extra: [String: Any] = [:]) {
        guard let events else { return }
        var object = extra
        object["t"] = (elapsed() * 1_000).rounded() / 1_000
        object["kind"] = kind
        if let text {
            object["text"] = text.text
            object["at"] = text.at.seconds
            if let segment = text.segment { object["segment"] = segment }
            if let sentence = text.sentence { object["sentence"] = sentence }
            if let first = text.sentenceStart { object["first"] = first }
        }
        guard var data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        data.append(0x0A)
        events.write(data)
    }

    for await event in engine.run(audio: stream, config: EngineConfig()) {
        switch event {
        case .status(let status):
            record("status", nil, ["status": "\(status)"])
        case .source(let text):
            record(text.kind == .delta ? "source_delta" : "source_end", text)
        case .provisional(let text):
            record("provisional", text)
        case .translation(let text):
            record("translation", text)
        case .gap(let gap):
            record("gap", nil, ["from": gap.from.seconds, "to": gap.to.seconds, "reason": "\(gap.reason)"])
        case .usage(let seconds):
            record("usage", nil, ["seconds": seconds])
        }
        switch event {
        case .status(let status):
            flushLine()
            print("\(stamp()) 狀態 \(status)")
        case .source(let text):
            guard let segment = text.segment else { continue }
            if text.kind == .delta {
                if segmentStartedAt[segment] == nil { segmentStartedAt[segment] = elapsed() }
                line += text.text
            } else {
                line = ""
                if segmentEndedAt[segment] == nil { segmentEndedAt[segment] = elapsed() }
                english[segment] = text.text
                print("\(stamp()) EN ■ \(segment)：\(text.text)")
            }
        case .provisional(let text):
            guard let segment = text.segment else { continue }
            provisionalCount += 1
            if seenChinese.insert(segment).inserted, let begin = segmentStartedAt[segment] {
                firstChineseDelays.append(elapsed() - begin)
            }
            if !quiet { print("\(stamp()) 中 ~ \(segment)：\(text.text)") }
        case .translation(let text):
            guard let segment = text.segment else { continue }
            if chinese[segment] == nil, let ended = segmentEndedAt[segment] { finalDelays.append(elapsed() - ended) }
            if seenChinese.insert(segment).inserted, let begin = segmentStartedAt[segment] {
                firstChineseDelays.append(elapsed() - begin)
            }
            chinese[segment] = text.text
            if let first = text.sentenceStart {
                sentenceCount += 1
                print("\(stamp()) 中 ■ 第 \(text.sentence ?? -1) 句（\(first)–\(segment)）：\(text.text)")
            } else {
                print("\(stamp()) 中 ■ \(segment)：\(text.text)")
            }
        case .gap(let gap):
            print("\(stamp()) 缺口 \(gap.from.seconds)–\(gap.to.seconds) \(gap.reason)")
        case .usage(let seconds):
            billed = seconds
        }
    }
    feeder.cancel()

    func median(_ values: [Double]) -> Double { values.isEmpty ? .nan : values.sorted()[values.count / 2] }
    func p95(_ values: [Double]) -> Double {
        values.isEmpty ? .nan : values.sorted()[min(values.count - 1, Int(Double(values.count) * 0.95))]
    }
    let simplified = chinese.values.filter { ChineseScript.containsSimplified($0) }.count
    print("")
    print(String(format: "音訊 %.1f 秒，計費 %.1f 秒（約 US$%.4f）", seconds, billed, billed / 60 * 0.017))
    print("段數 \(english.count)，有中文定稿 \(chinese.count)，暫定譯文更新 \(provisionalCount) 次，含簡體字的定稿 \(simplified)")
    if configuration.translation.sentences { print("整句定稿 \(sentenceCount) 句") }
    print(String(format: "中文定稿：英文確定之後 中位數 %.2f 秒、P95 %.2f 秒", median(finalDelays), p95(finalDelays)))
    print(String(format: "第一個中文字：這一段第一個英文字出現之後 中位數 %.2f 秒、P95 %.2f 秒", median(firstChineseDelays), p95(firstChineseDelays)))
    print(statisticsLine(engine.translationStatistics, tier: configuration.translation.serviceTier))
}

/// 處理等級、範圍與備援的時間（F2）：`--service-tier`、`--tier-scope all|finals`、`--hedge-after`、`--give-up-after`。
/// 參數不合法時印出「參數錯誤：…」並以非 0 結束，不送任何請求。
private func applyTierAndTiming(_ arguments: Arguments, to translation: inout TranslationPlanner.Configuration) {
    func invalid(_ message: String) -> Never { fail("參數錯誤：\(message)") }
    for name in ["service-tier", "tier-scope", "hedge-after", "give-up-after"] where arguments.flags.contains(name) {
        invalid("--\(name) 後面要接一個值")
    }
    translation.serviceTier = arguments.options["service-tier"]
    switch arguments.options["tier-scope"] ?? "all" {
    case "all": translation.serviceTierScope = .all
    case "finals": translation.serviceTierScope = .finalsOnly
    case let other: invalid("--tier-scope 只能是 all 或 finals（收到 \(other)）")
    }
    func seconds(_ name: String, in range: ClosedRange<Double>) -> Double? {
        guard let raw = arguments.options[name] else { return nil }
        guard let value = Double(raw), value.isFinite else { invalid("--\(name) 要是一個數字（收到 \(raw)）") }
        guard range.contains(value) else {
            invalid("--\(name) 要在 \(format(range.lowerBound))–\(format(range.upperBound)) 秒之間（收到 \(raw)）")
        }
        return value
    }
    if let hedge = seconds("hedge-after", in: 0.5...10) { translation.hedgeAfter = hedge }
    if let giveUp = seconds("give-up-after", in: 2...30) { translation.giveUpAfter = giveUp }
    guard translation.hedgeAfter < translation.giveUpAfter else {
        invalid("--hedge-after（\(format(translation.hedgeAfter)) 秒）要比 --give-up-after（\(format(translation.giveUpAfter)) 秒）短")
    }
}

private func format(_ seconds: Double) -> String { String(format: "%g", seconds) }

/// 開頭（和 --dry-run）印出的設定：實際交給引擎的翻譯設定。
private func configurationLine(_ translation: TranslationPlanner.Configuration) -> String {
    let scope = translation.serviceTierScope == .finalsOnly ? "finals" : "all"
    return "設定：tier=\(translation.serviceTier ?? "none") scope=\(scope) hedgeAfter=\(format(translation.hedgeAfter)) "
        + "giveUpAfter=\(format(translation.giveUpAfter)) sentences=\(translation.sentences ? "yes" : "no") "
        + "sentenceProvisional=\(translation.sentenceProvisional ? "yes" : "no")"
}

/// 結束時印出的請求統計（`TranslationPlanner.Statistics`）。
private func statisticsLine(_ statistics: TranslationPlanner.Statistics, tier: String?) -> String {
    let label = tier ?? "priority"
    func part(_ name: String, _ counts: TranslationPlanner.Statistics.Counts) -> String {
        "\(name) \(counts.requests)（\(label) \(counts.tiered)、備援 \(counts.hedges)、重試 \(counts.retries)、簡體字重試 \(counts.simplifiedRetries)）"
    }
    return "翻譯請求：" + [
        part("逐段定稿", statistics.segmentFinals), part("整句", statistics.sentences),
        part("逐段暫定", statistics.segmentProvisionals), part("整句暫定", statistics.sentenceProvisionals),
        "取消 \(statistics.cancelled)",
    ].joined(separator: "、")
}
