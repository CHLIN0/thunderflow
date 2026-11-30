import Foundation
import ThunderCore
import ThunderSession
import Synchronization
import os

/// 場次資料夾根目錄的 `live-status.json`（DESIGN.md 5.9 節，F1）：給 agent 看這一場現在的狀態與哪些檔案在。
public struct LiveStatus: Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let fileName = "live-status.json"

    public enum State: String, Sendable, Equatable, Codable {
        case recording, paused, finishing, finished, interrupted
    }

    /// 相對於場次資料夾的路徑；檔案在就有值。
    public struct Files: Sendable, Equatable {
        public var live: String?
        public var transcript: String?
        public var summary: String?
        public var workshop: String?

        public init(live: String? = nil, transcript: String? = nil, summary: String? = nil, workshop: String? = nil) {
            self.live = live
            self.transcript = transcript
            self.summary = summary
            self.workshop = workshop
        }
    }

    public var schemaVersion = currentSchemaVersion
    public var id: UUID
    public var short: String
    public var title: String
    public var event: String
    public var speaker: String
    public var state: State
    public var startedAt: Date
    public var updatedAt: Date
    /// 錄下的音訊秒數（整數，不含暫停）。
    public var elapsed: Int
    /// `live-transcript.txt` 目前的實體行數（含開頭兩行標題；檔案不在時是 0）。
    public var transcriptLines: Int
    public var source: String
    public var keywords: [String]
    public var files: Files

    public init(
        id: UUID, short: String, title: String, event: String, speaker: String, state: State, startedAt: Date,
        updatedAt: Date, elapsed: Int, transcriptLines: Int, source: String, keywords: [String], files: Files
    ) {
        self.id = id
        self.short = short
        self.title = title
        self.event = event
        self.speaker = speaker
        self.state = state
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.elapsed = elapsed
        self.transcriptLines = transcriptLines
        self.source = source
        self.keywords = keywords
        self.files = files
    }

    /// `<場次資料夾>/live-status.json`。
    public static func url(in directory: SessionDirectory) -> URL { directory.url.appendingPathComponent(fileName) }

    /// 照 `session.json` 的內容與資料夾裡現在有的檔案組出狀態。`source` 是 nil 時用 `meta.source`。
    ///
    /// `files` 只看檔案在不在，和 `state` 無關；教材照 `AgentPaths` 的判斷（`workshop/` 裡有東西才算）。
    /// `updatedAt` 捨去到整秒（檔案裡的日期精確到秒），寫出去再讀回來的內容一樣。
    public static func make(
        meta: SessionMeta, directory: SessionDirectory, state: State, elapsed: TimeInterval, source: String? = nil,
        now: Date = Date()
    ) -> LiveStatus {
        let fileManager = FileManager.default
        func existing(_ url: URL, as name: String) -> String? { fileManager.fileExists(atPath: url.path) ? name : nil }
        let files = Files(
            live: existing(directory.liveTranscriptURL, as: "live-transcript.txt"),
            transcript: existing(directory.transcriptURL, as: "transcript.md"),
            summary: existing(directory.summaryURL, as: "summary.md"),
            workshop: AgentPaths.recording(directory).workshop == nil ? nil : "workshop/")
        let seconds = elapsed.isFinite ? max(0, elapsed.rounded(.down)) : 0
        return LiveStatus(
            id: meta.id, short: AgentHub.shortCode(for: meta.id), title: meta.title, event: meta.event,
            speaker: meta.speaker, state: state, startedAt: meta.startedAt,
            updatedAt: Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down)),
            elapsed: Int(min(seconds, Double(Int32.max))), transcriptLines: lineCount(at: directory.liveTranscriptURL),
            source: source ?? meta.source, keywords: meta.keywords, files: files)
    }

    /// 不是這個 App 正在錄的場次：照 `session.json` 的狀態。還是 recording 的是異常結束、還沒選「完成」的（interrupted）。
    public static func state(for meta: SessionMeta) -> State {
        switch meta.state {
        case .recording: .interrupted
        case .finalizing: .finishing
        case .complete: .finished
        }
    }

    /// 照 `session.json` 組出狀態（不是正在錄的那一場）。讀不到 `session.json` 時丟出錯誤。
    public static func make(directory: SessionDirectory, now: Date = Date()) throws -> LiveStatus {
        let meta = try directory.loadMeta()
        return make(meta: meta, directory: directory, state: state(for: meta), elapsed: meta.durationSeconds, now: now)
    }

    /// 原子寫入 `<資料夾>/live-status.json`（暫存檔＋取代）：讀的人只會看到舊的或新的完整內容。
    public func write(to directory: SessionDirectory) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        var data = try encoder.encode(self)
        data.append(UInt8(ascii: "\n"))
        try data.write(to: Self.url(in: directory), options: .atomic)
    }

    /// 讀 `<資料夾>/live-status.json`。
    public static func read(from directory: SessionDirectory) throws -> LiveStatus {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LiveStatus.self, from: Data(contentsOf: url(in: directory)))
    }

    /// 檔案的實體行數（換行的個數；最後一行沒有換行也算一行）；不存在時是 0。
    public static func lineCount(at url: URL) -> Int {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else { return 0 }
        let newlines = data.reduce(0) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
        return data.last == UInt8(ascii: "\n") ? newlines : newlines + 1
    }
}

extension LiveStatus: Codable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, short, title, event, speaker, state, startedAt, updatedAt, elapsed, transcriptLines, source
        case keywords, files
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id), short: try container.decode(String.self, forKey: .short),
            title: try container.decode(String.self, forKey: .title), event: try container.decode(String.self, forKey: .event),
            speaker: try container.decode(String.self, forKey: .speaker), state: try container.decode(State.self, forKey: .state),
            startedAt: try container.decode(Date.self, forKey: .startedAt),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt),
            elapsed: try container.decode(Int.self, forKey: .elapsed),
            transcriptLines: try container.decode(Int.self, forKey: .transcriptLines),
            source: try container.decode(String.self, forKey: .source),
            keywords: try container.decode([String].self, forKey: .keywords),
            files: try container.decode(Files.self, forKey: .files))
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    }

    /// 欄位照 brief 的順序寫出；沒有的檔案寫 null（不省略），agent 才看得出「沒有」。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(short, forKey: .short)
        try container.encode(title, forKey: .title)
        try container.encode(event, forKey: .event)
        try container.encode(speaker, forKey: .speaker)
        try container.encode(state, forKey: .state)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(elapsed, forKey: .elapsed)
        try container.encode(transcriptLines, forKey: .transcriptLines)
        try container.encode(source, forKey: .source)
        try container.encode(keywords, forKey: .keywords)
        try container.encode(files, forKey: .files)
    }
}

extension LiveStatus.Files: Codable {
    private enum CodingKeys: String, CodingKey { case live, transcript, summary, workshop }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            live: try container.decodeIfPresent(String.self, forKey: .live),
            transcript: try container.decodeIfPresent(String.self, forKey: .transcript),
            summary: try container.decodeIfPresent(String.self, forKey: .summary),
            workshop: try container.decodeIfPresent(String.self, forKey: .workshop))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        for (key, value) in [(CodingKeys.live, live), (.transcript, transcript), (.summary, summary), (.workshop, workshop)] {
            if let value { try container.encode(value, forKey: key) } else { try container.encodeNil(forKey: key) }
        }
    }
}

/// 錄音中寫 `live-status.json`：狀態變化時立刻寫；即時逐字稿多了行時最多每 `minimumInterval` 寫一次，
/// 停下來之後的下一次 `tick` 一定寫出最新的行數。
///
/// 不在錄音路徑上：由自己的計時器（背景的佇列，每 0.25 秒）或測試直接呼叫 `tick` 驅動，
/// 只讀檔案與 `snapshot` 給的數值（`LiveRecording` 的 Atomic 與短暫的鎖），`RecordingSession.process` 碰不到它。
/// 寫入失敗只記 log（`update` 例外：「複製給 agent」要知道失敗）。
public final class LiveStatusReporter: Sendable {
    public struct Snapshot: Sendable, Equatable {
        public var state: LiveStatus.State
        public var elapsed: TimeInterval
        public var source: String

        public init(state: LiveStatus.State, elapsed: TimeInterval, source: String) {
            self.state = state
            self.elapsed = elapsed
            self.source = source
        }
    }

    public typealias Writer = @Sendable (LiveStatus, SessionDirectory) throws -> Void

    private struct State {
        var lastWriteAt: ContinuousClock.Instant?
        var lastLines: Int?
        /// 上次寫入時即時逐字稿的大小：沒有變就不用重新數行（長的場次每 0.25 秒讀一次整個檔太浪費）。
        var writtenSize: Int?
        /// 按了停止：之後一律是 finishing，計時器不再寫。
        var finishing = false
        var timer: DispatchSourceTimer?
    }

    public let directory: SessionDirectory
    private let minimumInterval: Duration
    private let snapshot: @Sendable () -> Snapshot
    private let now: @Sendable () -> Date
    private let writer: Writer
    private let state = Mutex(State())
    private let queue = DispatchQueue(label: "ThunderFlow.LiveStatusReporter", qos: .utility)

    /// - Parameters:
    ///   - snapshot: 錄音當下的狀態、錄下的秒數與用過的來源。從背景的佇列呼叫，必須立即返回。
    ///   - now: `updatedAt` 用的時間。
    ///   - write: 寫出去的方法（測試換成記下來）。
    public init(
        directory: SessionDirectory, minimumInterval: Duration = .seconds(2),
        snapshot: @escaping @Sendable () -> Snapshot, now: @escaping @Sendable () -> Date = { Date() },
        write: @escaping Writer = { try $0.write(to: $1) }
    ) {
        self.directory = directory
        self.minimumInterval = minimumInterval
        self.snapshot = snapshot
        self.now = now
        self.writer = write
    }

    deinit { stop() }

    /// 計時器每一次：即時逐字稿的行數變了、而且離上次寫入至少 `minimumInterval`，就寫一次。回傳有沒有寫。
    @discardableResult
    public func tick(at instant: ContinuousClock.Instant) -> Bool {
        state.withLock { state in
            guard !state.finishing else { return false }
            if let last = state.lastWriteAt, instant - last < minimumInterval { return false }
            guard Self.size(of: directory.liveTranscriptURL) != state.writtenSize else { return false }
            guard LiveStatus.lineCount(at: directory.liveTranscriptURL) != state.lastLines else { return false }
            do {
                try write(at: instant, &state)
                return true
            } catch {
                Self.log.error("live-status.json 寫不進去：\(error.localizedDescription, privacy: .public)")
                return false
            }
        }
    }

    /// 按了停止（`finish()`）之後是 true：之後再也不寫，結束處理寫的狀態不會被錄音中的內容蓋掉。
    public var isFinished: Bool { state.withLock { $0.finishing } }

    /// 狀態變了（開始、暫停、繼續、換來源）：立刻寫一次最新的，回傳寫出去的內容。
    /// 寫不進去、或已經按了停止時丟出錯誤（後者什麼都不寫）。
    @discardableResult
    public func update(at instant: ContinuousClock.Instant = .now) throws -> LiveStatus {
        try state.withLock { state in
            guard !state.finishing else { throw RecordingSessionError.alreadyFinished }
            return try write(at: instant, &state)
        }
    }

    /// 按了停止：停止計時器，之後的狀態一律是 finishing，寫一次。只有第一次呼叫會寫。
    /// 計時器的寫入和這裡拿同一把鎖，所以這一次之後不會再有任何寫入。
    public func finish(at instant: ContinuousClock.Instant = .now) {
        stop()
        state.withLock { state in
            guard !state.finishing else { return }
            state.finishing = true
            do {
                try write(at: instant, &state)
            } catch {
                Self.log.error("live-status.json 寫不進去：\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 開始計時器（在自己的背景佇列上）。已經開始時不做任何事。
    public func start(every interval: Duration = .milliseconds(250)) {
        state.withLock { state in
            guard state.timer == nil, !state.finishing else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            let components = interval.components
            let nanoseconds = Int(components.seconds) * 1_000_000_000 + Int(components.attoseconds / 1_000_000_000)
            timer.schedule(deadline: .now() + .nanoseconds(nanoseconds), repeating: .nanoseconds(nanoseconds), leeway: .milliseconds(50))
            timer.setEventHandler { [weak self] in self?.tick(at: .now) }
            state.timer = timer
            timer.resume()
        }
    }

    /// 停止計時器。
    public func stop() {
        let timer = state.withLock { state -> DispatchSourceTimer? in
            defer { state.timer = nil }
            return state.timer
        }
        timer?.cancel()
    }

    @discardableResult
    private func write(at instant: ContinuousClock.Instant, _ state: inout State) throws -> LiveStatus {
        let meta = try directory.loadMeta()
        // 先量大小再數行：數完之前又多了一行時，下一次看到的大小不一樣，會重新數
        let size = Self.size(of: directory.liveTranscriptURL)
        var current = snapshot()
        if state.finishing { current.state = .finishing }
        let status = LiveStatus.make(
            meta: meta, directory: directory, state: current.state, elapsed: current.elapsed,
            source: current.source.isEmpty ? nil : current.source, now: now())
        try writer(status, directory)
        state.lastWriteAt = instant
        state.lastLines = status.transcriptLines
        state.writtenSize = size
        return status
    }

    private static func size(of url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }

    private static let log = Logger(subsystem: "io.github.ruan330.thunderflow", category: "agent")
}
