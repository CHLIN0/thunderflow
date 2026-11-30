import Foundation
import Testing
import ThunderCore
import ThunderSession
import ThunderTestKit
import ThunderUI

/// 每一步之後當下的入口與狀態。
private final class StepLog: Sendable {
    struct Entry: Sendable {
        var step: FinalizationStep
        var directory: SessionDirectory
        var target: String?
        var status: LiveStatus?
    }

    private let entries = LockedValue<[Entry]>([])
    var all: [Entry] { entries.value }

    func record(_ step: FinalizationStep, _ directory: SessionDirectory, hub: AgentHub, id: UUID) {
        let entry = Entry(
            step: step, directory: directory, target: hub.target(hub.entryURL(for: id)),
            status: try? LiveStatus.read(from: directory))
        entries.withValue { $0.append(entry) }
    }
}

@Suite("agent 入口：結束處理的每一步之後（F1）")
struct AgentFinalizationTests {
    // MARK: A4

    @Test("結束處理每一步之後 by-id 指向當下的資料夾：搬進 Library、自動命名改名之後都跟上")
    func followsEveryStep() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, title: "", state: .finalizing, journal: true)
        let id = try directory.loadMeta().id
        try roots.hub.link(id, to: directory.url)
        let log = StepLog()
        let hub = roots.hub

        let final = try await roots.entry.finalize(
            directory, with: roots.finalizer(ScriptedTextModel(answer: AgentFixture.summaryAnswer))
        ) { step, current in log.record(step, current, hub: hub, id: id) }

        #expect(log.all.map(\.step) == FinalizationStep.allCases)
        for entry in log.all {
            #expect(entry.target == entry.directory.url.standardPath, "\(entry.step)")
        }
        let published = try #require(log.all.first { $0.step == .publish })
        #expect(published.directory.url.deletingLastPathComponent().standardPath == roots.library.standardPath)
        // 沒有標題的場次在摘要做好時改名
        #expect(final.url.lastPathComponent.hasSuffix("自動命名的標題"))
        #expect(hub.target(hub.entryURL(for: id)) == final.url.standardPath)
        #expect(hub.target(hub.aliasURL(for: id)) == final.url.standardPath)
    }

    @Test("使用者重新產生摘要（沒有標題的場次會改名）之後，修正入口就跟上新的資料夾")
    func followsRegeneratedSummary() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, title: "", state: .finalizing, journal: true)
        let id = try directory.loadMeta().id
        let published = try await roots.entry.finalize(directory, with: roots.finalizer())
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == published.url.standardPath)

        let renamed = try await roots.finalizer(ScriptedTextModel(answer: AgentFixture.summaryAnswer))
            .regenerateSummary(published)
        roots.entry.sessionChanged(renamed)

        #expect(renamed != published)
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == renamed.url.standardPath)
    }

    // MARK: A7

    @Test("寫好 transcript.md、刪掉即時逐字稿之後，還在 finishing 時 files.transcript 就有值、files.live 是 null；完成時是 finished")
    func transcriptBeforeFinished() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .finalizing, journal: true)
        let id = try directory.loadMeta().id
        let log = StepLog()
        let hub = roots.hub

        try await roots.entry.finalize(directory, with: roots.finalizer()) { step, current in
            log.record(step, current, hub: hub, id: id)
        }

        let blocks = try #require(log.all.first { $0.step == .blocks }?.status)
        #expect(blocks.state == .finishing)
        #expect(blocks.files.live == "live-transcript.txt")
        #expect(blocks.files.transcript == nil)
        let transcript = try #require(log.all.first { $0.step == .transcript }?.status)
        #expect(transcript.state == .finishing)
        #expect(transcript.files.transcript == "transcript.md")
        #expect(transcript.files.live == nil)
        #expect(transcript.transcriptLines == 0)
        let last = try #require(log.all.last?.status)
        #expect(last.state == .finished)
        #expect(last.files.transcript == "transcript.md")
    }

    @Test("結束處理後面的步驟失敗時（搬進 Library 失敗）：狀態寫成 finishing，files.transcript 有值")
    func laterStepFails() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .finalizing, journal: true)
        // Library 的位置是一個檔案：搬不進去
        let blocked = roots.tmp.url.appendingPathComponent("NotAFolder")
        try Data("x".utf8).write(to: blocked)

        await #expect(throws: (any Error).self) {
            try await roots.entry.finalize(directory, with: roots.finalizer(library: blocked))
        }

        let status = try LiveStatus.read(from: directory)
        #expect(status.state == .finishing)
        #expect(status.files.transcript == "transcript.md")
        #expect(status.files.live == nil)
    }

    @Test("摘要失敗（可以重試）時場次照樣完成：狀態是 finished")
    func summaryFails() async throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working, state: .finalizing, journal: true)
        let model = ScriptedTextModel { _, _ in .failure(.http(status: 503, message: "offline")) }
        let final = try await roots.entry.finalize(directory, with: roots.finalizer(model))
        let status = try LiveStatus.read(from: final)
        #expect(status.state == .finished)
        #expect(status.files.summary == nil)
    }
}
