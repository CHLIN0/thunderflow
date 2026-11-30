import Foundation
import Testing
import ThunderCore
import ThunderSession
import ThunderTestKit
import ThunderUI

@Suite("agent hub：固定入口的連結（F1）")
struct AgentHubTests {
    // MARK: A3 開始錄音

    @Test("開始錄音後 by-id/<UUID>、by-id/TF-…、current 都指向工作目錄裡這一場；hub 不存在時自動建立")
    func recordingStarted() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working)
        let id = try directory.loadMeta().id
        #expect(!FileManager.default.fileExists(atPath: roots.hub.root.path))
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 3, source: "系統音訊") }

        roots.entry.recordingStarted(id: id, reporter: reporter)

        let hub = roots.hub
        #expect(hub.target(hub.entryURL(for: id)) == directory.url.standardPath)
        #expect(hub.target(hub.aliasURL(for: id)) == directory.url.standardPath)
        #expect(hub.target(hub.currentURL) == directory.url.standardPath)
        let status = try LiveStatus.read(from: directory)
        #expect(status.state == .recording)
        #expect(status.id == id)
    }

    @Test("連結是符號連結；by-id 裡不留下暫存檔")
    func atomicLinks() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working)
        let id = try directory.loadMeta().id
        try roots.hub.link(id, to: directory.url)
        try roots.hub.link(id, to: directory.url)
        let names = try FileManager.default.contentsOfDirectory(atPath: roots.hub.byIDDirectory.path).sorted()
        #expect(names == [AgentHub.shortCode(for: id), id.uuidString].sorted())
        let type = try FileManager.default.attributesOfItem(atPath: roots.hub.entryURL(for: id).path)[.type] as? FileAttributeType
        #expect(type == .typeSymbolicLink)
    }

    @Test("按停止之後 current 消失，by-id 還在；狀態是 finishing")
    func stopping() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.working)
        let id = try directory.loadMeta().id
        let reporter = LiveStatusReporter(directory: directory) { .init(state: .recording, elapsed: 3, source: "系統音訊") }
        roots.entry.recordingStarted(id: id, reporter: reporter)

        roots.entry.recordingStopping(reporter: reporter)

        #expect(!exists(roots.hub.currentURL))
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == directory.url.standardPath)
        #expect(try LiveStatus.read(from: directory).state == .finishing)
    }

    // MARK: A5 重新整理

    @Test("重新整理：在 Library 同一層被改名的場次，入口與別名跟著新的資料夾")
    func renamedInFinder() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let directory = try AgentFixture.session(in: roots.library, folder: "2026-12-02 1030 Building Agents", state: .complete)
        let id = try directory.loadMeta().id
        roots.entry.refresh()
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == directory.url.standardPath)

        let renamed = roots.library.appendingPathComponent("改過名字 ✨ 的場次", isDirectory: true)
        try FileManager.default.moveItem(at: directory.url, to: renamed)
        roots.entry.refresh()

        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == renamed.standardPath)
        #expect(roots.hub.target(roots.hub.aliasURL(for: id)) == renamed.standardPath)
    }

    @Test("重新整理：確認不見（不在清單、目標不存在）的入口與別名被移除；移到垃圾桶的也一樣")
    func removesMissing() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let kept = try AgentFixture.session(in: roots.library, folder: "kept", state: .complete)
        let gone = try AgentFixture.session(in: roots.library, folder: "gone", state: .complete)
        let keptID = try kept.loadMeta().id
        let goneID = try gone.loadMeta().id
        roots.entry.refresh()
        #expect(exists(roots.hub.entryURL(for: goneID)))

        // 移到 Library 以外（垃圾桶）
        let trash = roots.tmp.url.appendingPathComponent("Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: gone.url, to: trash.appendingPathComponent("gone"))
        roots.entry.refresh()

        #expect(!exists(roots.hub.entryURL(for: goneID)))
        #expect(!exists(roots.hub.aliasURL(for: goneID)))
        #expect(roots.hub.target(roots.hub.entryURL(for: keptID)) == kept.url.standardPath)
    }

    @Test("重新整理：工作目錄與 Library 的場次都有入口（錄音中、結束處理中的也是）；兩邊都有時指向 Library 的")
    func bothRoots() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let recording = try AgentFixture.session(in: roots.working, state: .recording)
        let id = UUID()
        try AgentFixture.session(in: roots.working, id: id, state: .finalizing)
        let published = try AgentFixture.session(in: roots.library, id: id, folder: "published", state: .finalizing)
        roots.entry.refresh()
        #expect(roots.hub.target(roots.hub.entryURL(for: try recording.loadMeta().id)) == recording.url.standardPath)
        #expect(roots.hub.target(roots.hub.entryURL(for: id)) == published.url.standardPath)
    }

    @Test("根目錄讀不到（不存在）時一條連結都不移除，只新增與修正")
    func unreadableRootKeepsLinks() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let inLibrary = try AgentFixture.session(in: roots.library, folder: "a", state: .complete)
        let libraryID = try inLibrary.loadMeta().id
        roots.entry.refresh()

        // Library 暫時不在（例如 iCloud 雲碟沒有掛上）：那一場的資料夾也跟著不在
        let away = roots.tmp.url.appendingPathComponent("Away", isDirectory: true)
        try FileManager.default.moveItem(at: roots.library, to: away)
        let recording = try AgentFixture.session(in: roots.working, state: .recording)
        roots.entry.refresh()

        #expect(exists(roots.hub.entryURL(for: libraryID)))
        #expect(exists(roots.hub.aliasURL(for: libraryID)))
        #expect(roots.hub.target(roots.hub.entryURL(for: try recording.loadMeta().id)) == recording.url.standardPath)

        // 回來之後恢復正常
        try FileManager.default.moveItem(at: away, to: roots.library)
        roots.entry.refresh()
        #expect(roots.hub.target(roots.hub.entryURL(for: libraryID)) == inLibrary.url.standardPath)
    }

    @Test("根目錄沒有權限讀時一條連結都不移除")
    func permissionDeniedKeepsLinks() throws {
        let roots = try AgentFixture.Roots()
        defer {
            chmod(roots.library.path, 0o755)
            roots.tmp.remove()
        }
        let gone = try AgentFixture.session(in: roots.working, state: .finalizing)
        let goneID = try gone.loadMeta().id
        roots.entry.refresh()
        try FileManager.default.removeItem(at: gone.url)
        #expect(chmod(roots.library.path, 0o000) == 0)

        roots.entry.refresh()

        #expect(exists(roots.hub.entryURL(for: goneID)))
    }

    // MARK: A6 短碼相同的兩場

    @Test("短碼相同的兩場：先占的保留別名，第二場不覆蓋但仍有 UUID 入口；先占的消失後，下次重新整理第二場接手")
    func sameShortCode() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let (firstID, secondID) = AgentFixture.twins
        #expect(AgentHub.shortCode(for: firstID) == AgentHub.shortCode(for: secondID))
        let first = try AgentFixture.session(in: roots.library, id: firstID, folder: "first", state: .complete)
        try roots.hub.link(firstID, to: first.url)
        let second = try AgentFixture.session(in: roots.working, id: secondID, state: .recording)

        let alias = roots.hub.aliasURL(for: secondID)
        // 開始錄第二場的那一刻：不覆蓋
        #expect(try roots.hub.link(secondID, to: second.url) == false)
        #expect(roots.hub.target(alias) == first.url.standardPath)
        roots.entry.refresh()

        #expect(roots.hub.target(alias) == first.url.standardPath)
        #expect(roots.hub.target(roots.hub.entryURL(for: secondID)) == second.url.standardPath)
        #expect(roots.hub.target(roots.hub.entryURL(for: firstID)) == first.url.standardPath)

        // 先占的那一場移到 Library 以外
        try FileManager.default.moveItem(at: first.url, to: roots.tmp.url.appendingPathComponent("first-trashed"))
        roots.entry.refresh()

        #expect(roots.hub.target(alias) == second.url.standardPath)
        #expect(!exists(roots.hub.entryURL(for: firstID)))
    }

    @Test("先占別名的那一場在 Library 裡改了名字：別名跟著它走，不會被短碼相同的另一場搶走")
    func ownerRenamedKeepsAlias() throws {
        let roots = try AgentFixture.Roots()
        defer { roots.tmp.remove() }
        let (firstID, secondID) = AgentFixture.twins
        let first = try AgentFixture.session(in: roots.library, id: firstID, folder: "zzz first", state: .complete)
        try roots.hub.link(firstID, to: first.url)
        let second = try AgentFixture.session(in: roots.library, id: secondID, folder: "aaa second", state: .complete)
        try roots.hub.link(secondID, to: second.url)

        let renamed = roots.library.appendingPathComponent("bbb first renamed", isDirectory: true)
        try FileManager.default.moveItem(at: first.url, to: renamed)
        roots.entry.refresh()

        #expect(roots.hub.target(roots.hub.aliasURL(for: firstID)) == renamed.standardPath)
        #expect(roots.hub.target(roots.hub.entryURL(for: secondID)) == second.url.standardPath)
    }
}
