import Foundation
import Testing
import ThunderCore
import ThunderSession
import ThunderTestKit
import ThunderUI

@Suite("live-status.json 的內容與寫入（F1）")
struct LiveStatusTests {
    // MARK: A7 內容

    @Test("欄位照 brief 第 3 點：session.json 的值、錄下的秒數（整數）、即時逐字稿的實體行數（含兩行標題）")
    func fields() throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let directory = try AgentFixture.session(in: tmp.url, liveLines: ["[10:30:12] One.", "[10:30:15] Two.", "[10:31:00] ⚑ 標記"])
        let meta = try directory.loadMeta()
        let now = Date(timeIntervalSince1970: 1_796_181_138)

        let status = LiveStatus.make(
            meta: meta, directory: directory, state: .recording, elapsed: 2538.9, source: "系統音訊、MacBook Pro 麥克風", now: now)

        #expect(status.schemaVersion == 1)
        #expect(status.id == meta.id)
        #expect(status.short == AgentHub.shortCode(for: meta.id))
        #expect(status.title == "Building Agents")
        #expect(status.event == "AWS re:Invent 2026")
        #expect(status.speaker == "Jane Doe")
        #expect(status.keywords == ["Bedrock", "AgentCore"])
        #expect(status.startedAt == AgentFixture.startedAt)
        #expect(status.updatedAt == now)
        #expect(status.elapsed == 2538)
        #expect(status.transcriptLines == 5)
        #expect(status.source == "系統音訊、MacBook Pro 麥克風")
        #expect(status.files == LiveStatus.Files(live: "live-transcript.txt"))
        // 沒有給來源時用 session.json 的
        #expect(LiveStatus.make(meta: meta, directory: directory, state: .recording, elapsed: 0).source == "系統音訊")
    }

    @Test("files 只列存在的檔案，和 state 無關；教材資料夾要有東西才算")
    func files() throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let directory = try AgentFixture.session(in: tmp.url, liveLines: nil)
        let meta = try directory.loadMeta()
        #expect(LiveStatus.make(meta: meta, directory: directory, state: .recording, elapsed: 0).files == LiveStatus.Files())
        #expect(LiveStatus.make(meta: meta, directory: directory, state: .recording, elapsed: 0).transcriptLines == 0)

        try FileManager.default.createDirectory(at: directory.workshopURL, withIntermediateDirectories: true)
        #expect(LiveStatus.make(meta: meta, directory: directory, state: .finished, elapsed: 0).files.workshop == nil)
        try FileManager.default.createDirectory(
            at: directory.workshopURL.appendingPathComponent("Lab", isDirectory: true), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: directory.transcriptURL)
        try Data("x".utf8).write(to: directory.summaryURL)
        let files = LiveStatus.make(meta: meta, directory: directory, state: .recording, elapsed: 0).files
        #expect(files == LiveStatus.Files(transcript: "transcript.md", summary: "summary.md", workshop: "workshop/"))
    }

    @Test("寫出來的 JSON：欄位名照 brief、日期是 ISO 8601（UTC）、沒有的檔案是 null；寫完不留暫存檔，讀得回來")
    func json() throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let directory = try AgentFixture.session(in: tmp.url)
        let meta = try directory.loadMeta()
        let status = LiveStatus.make(
            meta: meta, directory: directory, state: .paused, elapsed: 61, now: Date(timeIntervalSince1970: 1_796_181_138))

        try status.write(to: directory)

        let data = try Data(contentsOf: LiveStatus.url(in: directory))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(
            Set(object.keys) == [
                "schemaVersion", "id", "short", "title", "event", "speaker", "state", "startedAt", "updatedAt", "elapsed",
                "transcriptLines", "source", "keywords", "files",
            ])
        #expect(object["id"] as? String == meta.id.uuidString)
        #expect(object["state"] as? String == "paused")
        #expect(object["startedAt"] as? String == "2026-12-02T02:30:00Z")
        #expect(object["updatedAt"] as? String == "2026-12-02T03:12:18Z")
        #expect(object["elapsed"] as? Int == 61)
        let files = try #require(object["files"] as? [String: Any])
        #expect(Set(files.keys) == ["live", "transcript", "summary", "workshop"])
        #expect(files["live"] as? String == "live-transcript.txt")
        #expect(files["transcript"] is NSNull)
        #expect(try LiveStatus.read(from: directory) == status)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.url.path)
        #expect(names.filter { $0.hasSuffix(".tmp") }.isEmpty)
    }

    @Test("照 session.json 的狀態：recording（不是這個 App 正在錄的）是 interrupted、finalizing 是 finishing、complete 是 finished")
    func stateFromMeta() {
        func meta(_ state: SessionState) -> SessionMeta { SessionMeta(startedAt: AgentFixture.startedAt, state: state) }
        #expect(LiveStatus.state(for: meta(.recording)) == .interrupted)
        #expect(LiveStatus.state(for: meta(.finalizing)) == .finishing)
        #expect(LiveStatus.state(for: meta(.complete)) == .finished)
    }

    // MARK: A7 state 跟著錄音變化

    @Test("state 跟著開始、暫停、繼續、按停止變化；換來源之後 source 是用過的全部")
    func followsRecording() throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let directory = try AgentFixture.session(in: tmp.url)
        let snapshot = LockedValue(LiveStatusReporter.Snapshot(state: .recording, elapsed: 1, source: "系統音訊"))
        let reporter = LiveStatusReporter(directory: directory) { snapshot.value }

        #expect(try reporter.update().state == .recording)
        #expect(try LiveStatus.read(from: directory).state == .recording)
        snapshot.withValue { $0.state = .paused }
        try reporter.update()
        #expect(try LiveStatus.read(from: directory).state == .paused)
        snapshot.withValue {
            $0.state = .recording
            $0.source = "系統音訊、MacBook Pro 麥克風"
            $0.elapsed = 75.4
        }
        try reporter.update()
        let resumed = try LiveStatus.read(from: directory)
        #expect(resumed.state == .recording)
        #expect(resumed.source == "系統音訊、MacBook Pro 麥克風")
        #expect(resumed.elapsed == 75)

        reporter.finish()
        #expect(try LiveStatus.read(from: directory).state == .finishing)
        // 按停止之後計時器不再把狀態寫回 recording
        try Data("[10:40:00] Late line.\n".utf8).write(to: directory.liveTranscriptURL, options: .atomic)
        reporter.tick(at: .now + .seconds(10))
        #expect(try LiveStatus.read(from: directory).state == .finishing)
    }

    // MARK: A8 節流

    @Test("錄音中連續新增很多行：最多每 2 秒寫一次，最後一次一定反映最新的行數")
    func throttle() throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let directory = try AgentFixture.session(in: tmp.url, liveLines: [])
        let written = LockedValue<[(Int, ContinuousClock.Instant)]>([])
        let clock = LockedValue(ms(0))
        let reporter = LiveStatusReporter(
            directory: directory, snapshot: { .init(state: .recording, elapsed: 0, source: "系統音訊") },
            write: { status, _ in written.withValue { $0.append((status.transcriptLines, clock.value)) } })
        let handle = try FileHandle(forWritingTo: directory.liveTranscriptURL)
        defer { try? handle.close() }
        try handle.seekToEnd()

        try reporter.update(at: ms(0))
        // 每 50 毫秒多一行，連續 5 秒；計時器每 250 毫秒看一次
        var lines = 2
        for step in 1...100 {
            try handle.write(contentsOf: Data("[10:30:\(step)] Line \(step).\n".utf8))
            lines += 1
            let now = ms(step * 50)
            clock.withValue { $0 = now }
            if step % 5 == 0 { reporter.tick(at: now) }
        }
        // 之後沒有新的行：再過 2 秒內一定寫出最新的行數，之後不再寫
        for step in 1...20 {
            let now = ms(5_000 + step * 250)
            clock.withValue { $0 = now }
            reporter.tick(at: now)
        }

        let writes = written.value
        #expect(writes.count >= 3)
        #expect(writes.count <= 4)
        for (previous, next) in zip(writes, writes.dropFirst()) {
            #expect(next.1 - previous.1 >= .seconds(2))
        }
        #expect(writes.last?.0 == lines)
        #expect(try #require(writes.last).1 <= ms(7_000))
    }

    @Test("行數沒有變就不寫（只有時間在走）")
    func noChangeNoWrite() throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let directory = try AgentFixture.session(in: tmp.url)
        let count = LockedValue(0)
        let reporter = LiveStatusReporter(
            directory: directory, snapshot: { .init(state: .recording, elapsed: 0, source: "") },
            write: { _, _ in count.withValue { $0 += 1 } })
        try reporter.update(at: ms(0))
        for step in 1...40 { reporter.tick(at: ms(step * 250)) }
        #expect(count.value == 1)
    }
}
