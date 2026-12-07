import Foundation
import Testing
import ThunderCore
import ThunderSession
import ThunderTestKit
import ThunderUI

/// 在自己的執行緒上做會等待的事（測試的 async 函式不占住執行緒池），做完把 `done` 設成 true。
private func onThread(_ done: LockedValue<Bool>, _ work: @escaping @Sendable () -> Void) {
    Thread.detachNewThread {
        work()
        done.withValue { $0 = true }
    }
}

/// 在交錯的時機點上（自己的執行緒，不是測試的執行緒池）等另一條執行緒做完，最多 `seconds` 秒。
/// 那條執行緒被排在後面（等同一個順序點）時，一定等到時限；沒有被排在後面時，很快就做完。
private func waitOnThread(_ done: LockedValue<Bool>, seconds: Double = 1) {
    let deadline = Date().addingTimeInterval(seconds)
    while !done.value, Date() < deadline { usleep(5_000) }
}

@Suite("agent 入口：所有寫入依序、照當下的真實狀態（盲審 R1）")
struct AgentOrderingTests {
    // MARK: R1-1

    @Test("重新整理掃描之後，結束處理把資料夾搬進 Library、寫好新的入口：重新整理不把入口改回已經不在的舊位置")
    func refreshDoesNotRegressPublishedLink() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .finalizing)
        let id = try directory.loadMeta().id
        try roots.hub.link(id, to: directory.url)
        let published = roots.library.appendingPathComponent("2026-12-02 1030 Building Agents", isDirectory: true)
        let other = roots.entry
        let wrote = LockedValue(false)
        let entry = AgentEntry(hub: roots.hub, workingRoot: roots.working, libraryRoot: roots.library) { point in
            guard point == .refreshScanned else { return }
            // 結束處理的發布：先搬，再（從另一條執行緒）修正入口
            try? FileManager.default.moveItem(at: directory.url, to: published)
            onThread(wrote) { other.sessionChanged(SessionDirectory(url: published)) }
            waitOnThread(wrote)
        }
        let refreshed = LockedValue(false)
        onThread(refreshed) { entry.refresh() }

        #expect(await waitUntil(timeout: .seconds(10)) { refreshed.value && wrote.value })
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == published.standardPath)
        #expect(roots.hub.target(roots.hub.aliasURL(for: id)) == published.standardPath)
    }

    @Test("連結不會指向不存在的資料夾：入口丟出錯誤、什麼都不建；current 也不建")
    func neverLinksMissingTarget() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let missing = roots.working.appendingPathComponent("gone", isDirectory: true)
        let id = UUID()
        #expect(throws: (any Error).self) { try roots.hub.link(id, to: missing) }
        #expect(!exists(roots.hub.entryURL(for: id)))
        #expect(!exists(roots.hub.aliasURL(for: id)))
        #expect(throws: (any Error).self) { try roots.hub.setCurrent(missing) }
        #expect(!exists(roots.hub.currentURL))
    }

    // MARK: R1-2

    @Test("開始的工作排在停止之後才做（較晚執行）：不重建 current、不把狀態寫回 recording")
    func startAfterStopDoesNotResurrectCurrent() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working)
        let id = try directory.loadMeta().id
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 3, source: "系統音訊") }
        defer { reporter.stop() }

        roots.entry.recordingStopping(reporter: reporter)
        roots.entry.recordingStarted(id: id, reporter: reporter)

        #expect(!exists(roots.hub.currentURL))
        #expect(try LiveStatus.read(from: directory).state == .finishing)
    }

    @Test("按停止之後，錄音中的狀態不會再被寫回：之後的 update 不寫")
    func reporterCannotRegressAfterFinish() throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let directory = try AgentFixture.session(in: tmp.url, state: .complete)
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 3, source: "系統音訊") }
        reporter.finish()
        // 結束處理寫好 finished
        try LiveStatus.make(directory: directory).write(to: directory)

        _ = try? reporter.update()
        reporter.tick(at: .now + .seconds(60))

        #expect(try LiveStatus.read(from: directory).state == .finished)
    }

    // MARK: R1-3

    @Test("「複製給 agent」算好狀態之後，結束處理做完並寫了 finished：最後留下的是 finished，不是較舊的 finishing")
    func copyDoesNotOverwriteFinished() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.library, folder: "copy", state: .finalizing, liveLines: nil)
        let other = roots.entry
        let wrote = LockedValue(false)
        let entry = AgentEntry(hub: roots.hub, workingRoot: roots.working, libraryRoot: roots.library) { point in
            guard point == .copyComputed else { return }
            // 結束處理的最後一步：session.json 改成 complete，再（從另一條執行緒）寫狀態
            var meta = try! directory.loadMeta()
            meta.state = .complete
            try! directory.saveMeta(meta)
            onThread(wrote) { other.sessionChanged(directory) }
            waitOnThread(wrote)
        }
        let copied = LockedValue(false)
        onThread(copied) { _ = try? entry.prepareCopy(directory) }

        #expect(await waitUntil(timeout: .seconds(10)) { copied.value && wrote.value })
        #expect(try LiveStatus.read(from: directory).state == .finished)
    }

    @Test("結束處理沒有剩下的步驟（已經做完）時也寫一次狀態：finished")
    func finalizeWithNothingPendingWritesStatus() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.library, folder: "done", state: .complete, liveLines: nil) {
            $0.completedSteps = ["blocks", "transcript", "audio", "publish", "summary"]
        }
        try await roots.entry.finalize(directory, with: roots.finalizer())
        #expect(try LiveStatus.read(from: directory).state == .finished)
    }

    // MARK: R1-4（App 的順序：不等待地交出去，照交出去的順序做）

    @Test("不等待地交出去的工作照交出去的順序做：開始、停止之後 current 不在，之後的同步呼叫看得到兩件都做完")
    func queuedWorkRunsInOrder() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working)
        let id = try directory.loadMeta().id
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 3, source: "系統音訊") }
        defer { reporter.stop() }

        roots.entry.recordingStarted(id: id, reporter: reporter, wait: false)
        roots.entry.recordingStopping(reporter: reporter, wait: false)
        roots.entry.refresh()

        #expect(!exists(roots.hub.currentURL))
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == directory.url.standardPath)
        #expect(try LiveStatus.read(from: directory).state == .finishing)
    }

    // MARK: R2-1、R2-2（第 2 輪盲審）

    /// 一個在 `refreshScanned` 停住、直到 `release` 變成 true 的重新整理（最多 20 秒）。
    private func heldRefresh(_ roots: AgentFixture.Roots, entered: LockedValue<Bool>, release: LockedValue<Bool>) -> AgentEntry {
        AgentEntry(hub: roots.hub, workingRoot: roots.working, libraryRoot: roots.library) { point in
            guard point == .refreshScanned else { return }
            entered.withValue { $0 = true }
            waitOnThread(release, seconds: 20)
        }
    }

    @Test("重新整理的掃描很慢（例如 Library 在 iCloud）時，另一場的結束處理照樣往下做，不被它擋住")
    func slowRefreshDoesNotHoldFinalization() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .finalizing, journal: true)
        let entered = LockedValue(false)
        let release = LockedValue(false)
        defer { release.withValue { $0 = true } }
        // 在自己的執行緒上重新整理：不靠背景佇列什麼時候排到（整套測試一起跑時很忙）
        let held = heldRefresh(roots, entered: entered, release: release)
        let refreshed = LockedValue(false)
        onThread(refreshed) { held.refresh() }
        #expect(await waitUntil(timeout: .seconds(30)) { entered.value })

        let entry = roots.entry
        let final = Task.detached { try await entry.finalize(directory, with: roots.finalizer()) }
        let progressed = await waitUntil(timeout: .seconds(10)) {
            FileManager.default.fileExists(atPath: directory.transcriptURL.path)
        }
        release.withValue { $0 = true }
        _ = try await final.value
        #expect(progressed)
    }

    @Test("按了停止（排進去就返回）之後才開始的結束處理：第一筆寫入之前，current 已經移除、狀態已經是 finishing")
    func stoppingPrecedesFirstFinalizationWrite() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .finalizing, journal: true)
        let id = try directory.loadMeta().id
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 3, source: "系統音訊") }
        defer { reporter.stop() }
        roots.entry.recordingStarted(id: id, reporter: reporter)
        let entered = LockedValue(false)
        let release = LockedValue(false)
        defer { release.withValue { $0 = true } }
        // 在自己的執行緒上重新整理：不靠背景佇列什麼時候排到（整套測試一起跑時很忙）
        let held = heldRefresh(roots, entered: entered, release: release)
        let refreshed = LockedValue(false)
        onThread(refreshed) { held.refresh() }
        #expect(await waitUntil(timeout: .seconds(30)) { entered.value })

        roots.entry.recordingStopping(reporter: reporter, wait: false)
        let entry = roots.entry
        let final = Task.detached { try await entry.finalize(directory, with: roots.finalizer()) }
        let started = await waitUntil(timeout: .seconds(10)) { (try? directory.loadMeta().completedSteps.isEmpty) == false }
        let currentExists = exists(roots.hub.currentURL)
        let state = try? LiveStatus.read(from: directory).state
        release.withValue { $0 = true }
        _ = try await final.value
        #expect(started)
        #expect(!currentExists)
        #expect(state == .finishing)
    }

    @Test("開始、停止、再開始第二場：第一場的結束處理不動第二場的 current")
    func secondRecordingKeepsCurrent() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let first = try AgentFixture.session(in: roots.working, state: .finalizing, journal: true)
        let second = try AgentFixture.session(in: roots.working)
        let firstReporter = LiveStatusReporter(directory: first) { .init(state: .recording, elapsed: 3, source: "系統音訊") }
        let secondReporter = LiveStatusReporter(directory: second) { .init(state: .recording, elapsed: 0, source: "系統音訊") }
        defer {
            firstReporter.stop()
            secondReporter.stop()
        }
        roots.entry.recordingStarted(id: try first.loadMeta().id, reporter: firstReporter, wait: false)
        roots.entry.recordingStopping(reporter: firstReporter, wait: false)
        roots.entry.recordingStarted(id: try second.loadMeta().id, reporter: secondReporter, wait: false)
        _ = try await roots.entry.finalize(first, with: roots.finalizer())
        #expect(roots.hub.target(roots.hub.currentURL) == second.url.standardPath)
        #expect(try LiveStatus.read(from: second).state == .recording)
        #expect(!secondReporter.isFinished)
    }

    @Test("順序點上停止的前面還排著別的工作時：結束處理等停止做完才開始寫，第一筆寫入之前 current 已經移除、狀態是 finishing")
    func finalizationWaitsForQueuedStop() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .finalizing, journal: true)
        let id = try directory.loadMeta().id
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 3, source: "系統音訊") }
        defer { reporter.stop() }
        roots.entry.recordingStarted(id: id, reporter: reporter)
        // 順序點上先排一件做到一半的工作（另一場的「複製給 agent」停在算好狀態的時候）
        let other = try AgentFixture.session(in: roots.library, folder: "other", state: .complete, liveLines: nil)
        let entered = LockedValue(false)
        let release = LockedValue(false)
        defer { release.withValue { $0 = true } }
        let holding = AgentEntry(hub: roots.hub, workingRoot: roots.working, libraryRoot: roots.library) { point in
            guard point == .copyComputed else { return }
            entered.withValue { $0 = true }
            waitOnThread(release, seconds: 20)
        }
        let copied = LockedValue(false)
        onThread(copied) { _ = try? holding.prepareCopy(other) }
        #expect(await waitUntil { entered.value })

        roots.entry.recordingStopping(reporter: reporter, wait: false)
        let log = LockedValue<[(Bool, LiveStatus.State?)]>([])
        let hub = roots.hub
        let entry = roots.entry
        let final = Task.detached {
            try await entry.finalize(directory, with: roots.finalizer()) { _, current in
                // 每一步寫完之後當下的樣子（第一步之前的寫入看 blocks.jsonl 的有無）
                log.withValue { $0.append((exists(hub.currentURL), try? LiveStatus.read(from: current).state)) }
            }
        }
        // 停止還排在後面時，結束處理不能先寫
        let wroteEarly = await waitUntil(timeout: .seconds(1)) { FileManager.default.fileExists(atPath: directory.blocksURL.path) }
        let currentWhenWritten = exists(roots.hub.currentURL)
        release.withValue { $0 = true }
        _ = try await final.value
        #expect(!wroteEarly || !currentWhenWritten)
        #expect(log.value.allSatisfy { !$0.0 })
        #expect(await waitUntil { copied.value })
    }
}
