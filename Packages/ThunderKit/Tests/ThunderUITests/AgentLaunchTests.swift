import Foundation
import Testing
import ThunderCore
import ThunderSession
import ThunderTestKit
import ThunderUI

@Suite("agent 入口：App 啟動、異常結束與「複製給 agent」（F1）")
struct AgentLaunchTests {
    // MARK: A10 異常結束後重啟

    @Test("啟動時 current 被移除；留在工作目錄、state 是 recording 的場次改寫成 interrupted，by-id 仍指向它")
    func interruptedOnLaunch() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .recording)
        let id = try directory.loadMeta().id
        // 上次錄音中當掉：狀態檔停在 recording、current 還在
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 30, source: "系統音訊") }
        roots.entry.recordingStarted(id: id, reporter: reporter)
        #expect(exists(roots.hub.currentURL))

        roots.entry.launched()

        #expect(!exists(roots.hub.currentURL))
        #expect(try LiveStatus.read(from: directory).state == .interrupted)
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == directory.url.standardPath)
    }

    @Test("「之後再說」：再啟動一次仍是 interrupted，不做結束處理；選「完成」之後照一般流程走到 finished")
    func finishAfterInterrupted() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .recording, journal: true)
        let id = try directory.loadMeta().id
        roots.entry.launched()
        roots.entry.launched()
        #expect(try LiveStatus.read(from: directory).state == .interrupted)
        #expect(try directory.loadMeta().state == .recording)
        #expect(FileManager.default.fileExists(atPath: directory.liveTranscriptURL.path))

        // 「完成」：App 照當機復原的做法收尾，再做一般的結束處理
        let interrupted = try #require(try SessionRecovery.findInterrupted(in: roots.working).first)
        try SessionRecovery.recover(interrupted)
        let final = try await roots.entry.finalize(directory, with: roots.finalizer())

        let status = try LiveStatus.read(from: final)
        #expect(status.state == .finished)
        #expect(status.files.transcript == "transcript.md")
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == final.url.standardPath)
    }

    // MARK: A11 這個功能之前就存在的場次

    @Test("沒有 live-status.json 的舊場次：啟動時不補寫（只建入口）")
    func noBackfillOnLaunch() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let old = try AgentFixture.session(in: roots.library, folder: "old", state: .complete, liveLines: nil)
        roots.entry.launched()
        #expect(!FileManager.default.fileExists(atPath: LiveStatus.url(in: old).path))
    }

    @Test("「複製給 agent」：舊場次這時才寫出 live-status.json 與 by-id，回傳的狀態就是寫出去的")
    func prepareCopyWritesStatus() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let old = try AgentFixture.session(in: roots.library, folder: "old", state: .complete, liveLines: nil) {
            $0.durationSeconds = 125.6
        }
        let id = try old.loadMeta().id
        try Data("x".utf8).write(to: old.transcriptURL)

        let status = try roots.entry.prepareCopy(old)

        #expect(status.state == .finished)
        #expect(status.elapsed == 125)
        #expect(status.files.transcript == "transcript.md")
        #expect(try LiveStatus.read(from: old) == status)
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == old.url.standardPath)
    }

    @Test("「複製給 agent」：錄音中的那一場用錄音當下的狀態")
    func prepareCopyWhileRecording() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .recording)
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .paused, elapsed: 42, source: "系統音訊") }
        let status = try roots.entry.prepareCopy(directory, reporter: reporter)
        #expect(status.state == .paused)
        #expect(status.elapsed == 42)
        #expect(try LiveStatus.read(from: directory).state == .paused)
    }

    @Test("「複製給 agent」：場次資料夾寫不進去時丟出錯誤（不複製）")
    func prepareCopyFailsWhenFolderReadOnly() throws {
        let roots = try AgentFixture.Roots()
        defer {
            chmod(roots.library.appendingPathComponent("old").path, 0o755)
            roots.tmp.remove()
        }
        let old = try AgentFixture.session(in: roots.library, folder: "old", state: .complete, liveLines: nil)
        #expect(chmod(old.url.path, 0o555) == 0)
        #expect(throws: (any Error).self) { try roots.entry.prepareCopy(old) }
    }

    @Test("「複製給 agent」：hub 建不起來時丟出錯誤（不複製）")
    func prepareCopyFailsWhenHubBlocked() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let old = try AgentFixture.session(in: roots.library, folder: "old", state: .complete, liveLines: nil)
        // hub 的位置是一個檔案
        try Data("x".utf8).write(to: roots.hub.root)
        #expect(throws: (any Error).self) { try roots.entry.prepareCopy(old) }
    }
}
