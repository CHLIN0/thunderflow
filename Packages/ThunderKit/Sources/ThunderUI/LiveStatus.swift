import Foundation
import ThunderCore
import ThunderSession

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
    public static func make(
        meta: SessionMeta, directory: SessionDirectory, state: State, elapsed: TimeInterval, source: String? = nil,
        now: Date = Date()
    ) -> LiveStatus {
        LiveStatus(
            id: meta.id, short: "", title: "", event: "", speaker: "", state: state, startedAt: meta.startedAt,
            updatedAt: now, elapsed: 0, transcriptLines: 0, source: "", keywords: [], files: Files())
    }

    /// 不是錄音中的這個 App 自己在錄的場次：照 `session.json` 的狀態。
    public static func state(for meta: SessionMeta) -> State { .finished }

    /// 照 `session.json` 組出狀態（不是正在錄的那一場）。讀不到 `session.json` 時丟出錯誤。
    public static func make(directory: SessionDirectory, now: Date = Date()) throws -> LiveStatus {
        let meta = try directory.loadMeta()
        return make(meta: meta, directory: directory, state: state(for: meta), elapsed: meta.durationSeconds, now: now)
    }

    /// 原子寫入 `<資料夾>/live-status.json`。
    public func write(to directory: SessionDirectory) throws {}

    /// 讀 `<資料夾>/live-status.json`。
    public static func read(from directory: SessionDirectory) throws -> LiveStatus {
        throw CocoaError(.fileReadNoSuchFile)
    }

    /// 檔案的實體行數；不存在時是 0。
    public static func lineCount(at url: URL) -> Int { 0 }
}

/// 錄音中寫 `live-status.json`：狀態變化時立刻寫；即時逐字稿多了行時最多每 `minimumInterval` 寫一次。
///
/// 不在錄音路徑上：由自己的計時器（或測試直接呼叫 `tick`）驅動，只讀檔案與 `snapshot` 給的數值。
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

    public let directory: SessionDirectory

    public init(
        directory: SessionDirectory, minimumInterval: Duration = .seconds(2),
        snapshot: @escaping @Sendable () -> Snapshot, now: @escaping @Sendable () -> Date = { Date() },
        write: @escaping Writer = { try $0.write(to: $1) }
    ) {
        self.directory = directory
    }

    /// 計時器每一次：即時逐字稿的行數變了、而且離上次寫入至少 `minimumInterval`，就寫一次。回傳有沒有寫。
    @discardableResult
    public func tick(at now: ContinuousClock.Instant) -> Bool { false }

    /// 狀態變了（開始、暫停、繼續、換來源）：立刻寫一次最新的。寫不進去時丟出錯誤。
    @discardableResult
    public func update(at now: ContinuousClock.Instant = .now) throws -> LiveStatus {
        throw CocoaError(.fileWriteUnknown)
    }

    /// 按了停止：之後的狀態是 finishing，寫一次，停止計時器。
    public func finish(at now: ContinuousClock.Instant = .now) {}

    /// 開始計時器（在自己的佇列上）。
    public func start(every interval: Duration = .milliseconds(250)) {}

    /// 停止計時器。
    public func stop() {}
}
