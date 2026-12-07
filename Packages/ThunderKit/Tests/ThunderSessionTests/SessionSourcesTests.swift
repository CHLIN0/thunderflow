import Foundation
import Testing
import ThunderCore
import ThunderSession
import ThunderTestKit

@Suite("錄音中讀得到這一場用過的來源（給 live-status.json，F1）")
struct SessionSourcesTests {
    @Test("換過來源之後，錄音中就讀得到用過的全部來源（和結束時寫進 session.json 的相同）")
    func sourcesWhileRecording() async throws {
        let tmp = try TemporaryDirectory()
        defer { tmp.remove() }
        let (session, _) = try Fixture.makeSession(in: tmp.url, engine: ScriptedEngine(.captions(every: 2))) { $0.source = "系統音訊" }
        session.start()
        #expect(session.sources == "系統音訊")
        session.recordInterruption(reason: .sourceChanged, lostSeconds: 0.1, source: "MacBook Pro 麥克風")
        session.recordInterruption(reason: .sourceChanged, lostSeconds: 0.1, source: "系統音訊")
        #expect(session.sources == "系統音訊、MacBook Pro 麥克風")
        let meta = try await session.finish()
        #expect(meta.source == session.sources)
    }
}
