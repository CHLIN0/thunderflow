import Foundation
import ThunderCore
import ThunderSession
import os

/// 給 AI agent 的固定入口（agent hub，DESIGN.md 5.9 節，F1）：場次資料夾會搬移、改名，入口的路徑不變。
///
///     <hub>/
///     ├── by-id/<UUID>      符號連結，指向這一場「目前」的資料夾（唯一有保證的入口）
///     ├── by-id/TF-XXXXXX   短碼的別名，指向同一個資料夾（先占先贏，不保證每一場都有）
///     └── current           符號連結，指向正在錄（含暫停）的那一場；沒有在錄時不存在
///
/// 寫連結一律先建暫存連結再 rename 取代，不會留下半套的狀態；hub 不存在時自動建立。
/// 短碼的別名已經被另一場占用、而那一場的資料夾還在時不覆蓋：這一場就沒有別名（記一筆 log），
/// 占用的那一場確認不見之後，下一次 `refresh` 時接手。
public struct AgentHub: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// 短碼：`TF-` 加上 UUID 字串的前 6 個十六進位字元（大寫）。只是給人看的別名，不保證唯一。
    public static func shortCode(for id: UUID) -> String {
        "TF-" + id.uuidString.uppercased().prefix(6)
    }

    public var byIDDirectory: URL { root.appendingPathComponent("by-id", isDirectory: true) }
    public var currentURL: URL { root.appendingPathComponent("current") }

    /// 這一場的入口：`by-id/<UUID>`。
    public func entryURL(for id: UUID) -> URL { byIDDirectory.appendingPathComponent(id.uuidString) }

    /// 這一場的短碼別名：`by-id/TF-XXXXXX`。
    public func aliasURL(for id: UUID) -> URL { byIDDirectory.appendingPathComponent(Self.shortCode(for: id)) }

    /// 符號連結指向的路徑；不是符號連結（或不存在）時是 nil。
    public func destination(of link: URL) -> URL? {
        guard let path = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// 建立或修正這一場的入口（`by-id/<UUID>`）與短碼別名。入口寫不進去時丟出錯誤；別名寫不進去只記 log。
    ///
    /// - Returns: 這一場現在有沒有短碼別名。
    @discardableResult
    public func link(_ id: UUID, to directory: URL) throws -> Bool {
        let previous = destination(of: entryURL(for: id))
        try FileManager.default.createDirectory(at: byIDDirectory, withIntermediateDirectories: true)
        try replaceLink(at: entryURL(for: id), pointingTo: directory)
        return linkAlias(id, to: directory, previous: previous, takeOver: false)
    }

    /// `current` 指向 `directory`。
    public func setCurrent(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try replaceLink(at: currentURL, pointingTo: directory)
    }

    /// 移除 `current`（不存在也不算錯）。
    public func clearCurrent() {
        unlink(currentURL.path)
    }

    /// 重新整理：照工作目錄與 Library 底下一層的場次（`SessionLibrary.list(root:)`）建立或修正每一場的連結。
    ///
    /// - 同一場兩邊都有（搬進 Library 的途中）時指向 Library 的那一份。
    /// - 兩個根目錄都列得出來時，才移除確認不見的連結：不在這次的清單裡、而且指向的資料夾不存在。
    ///   有一邊讀不到（不存在、iCloud 暫時不在、沒有權限）時這次只新增與修正，不移除、也不接手別人的別名。
    ///
    /// - Parameter afterScan: 掃描完、還沒寫任何連結時呼叫（測試用來安排交錯的時機）。
    public func refresh(working: URL, library: URL, afterScan: (() -> Void)? = nil) {
        let readable = Self.isListable(working) && Self.isListable(library)
        var located: [UUID: URL] = [:]
        for item in SessionLibrary.list(root: working) { located[item.id] = item.directory.url }
        for item in SessionLibrary.list(root: library) { located[item.id] = item.directory.url }
        afterScan?()
        do {
            try FileManager.default.createDirectory(at: byIDDirectory, withIntermediateDirectories: true)
        } catch {
            Self.log.error("agent hub 建不起來：\(error.localizedDescription, privacy: .public)")
            return
        }
        // 先修正每一場的入口，記下原本指向哪裡：別名的主人要看它原本的位置才認得出來（改名之後別名指向的已經不在了）
        var previous: [UUID: URL] = [:]
        for (id, directory) in located {
            previous[id] = destination(of: entryURL(for: id))
            // 掃描之後才被搬走的：不寫（搬走它的那一方會寫新的位置）
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            do {
                try replaceLink(at: entryURL(for: id), pointingTo: directory)
            } catch {
                Self.log.error("寫不進 \(id.uuidString, privacy: .public) 的入口：\(error.localizedDescription, privacy: .public)")
            }
        }
        // 別名：原本的主人先，再輪到其他場次（照 UUID 排序，每次結果一樣）
        let ordered = located.keys.sorted { $0.uuidString < $1.uuidString }
        let owners = ordered.filter { id in
            guard let alias = destination(of: aliasURL(for: id)) else { return false }
            return Self.same(alias, previous[id]) || Self.same(alias, located[id])
        }
        for id in owners + ordered.filter({ !owners.contains($0) }) {
            guard let directory = located[id], FileManager.default.fileExists(atPath: directory.path) else { continue }
            linkAlias(id, to: directory, previous: previous[id], takeOver: readable)
        }
        guard readable else { return }
        removeMissing(keeping: Set(located.keys))
    }

    // MARK: 內部

    private static let log = Logger(subsystem: "io.github.ruan330.thunderflow", category: "agent")

    /// 短碼別名：沒有就建；原本就是這一場的（指向它現在或原本的資料夾）就修正；
    /// 指向的資料夾還在而且是別的場次就不動；指向的資料夾不在了，`takeOver` 時才接手。
    @discardableResult
    private func linkAlias(_ id: UUID, to directory: URL, previous: URL?, takeOver: Bool) -> Bool {
        let alias = aliasURL(for: id)
        if let current = destination(of: alias), !Self.same(current, directory), !Self.same(current, previous) {
            let occupant = try? SessionDirectory(url: current).loadMeta().id
            if FileManager.default.fileExists(atPath: current.path), occupant != id {
                Self.log.info(
                    "\(Self.shortCode(for: id), privacy: .public) 已經被另一場占用：\(id.uuidString, privacy: .public) 沒有短碼別名")
                return false
            }
            if !FileManager.default.fileExists(atPath: current.path), !takeOver { return false }
        }
        do {
            try replaceLink(at: alias, pointingTo: directory)
            return true
        } catch {
            Self.log.error("寫不進 \(Self.shortCode(for: id), privacy: .public) 的別名：\(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// 移除確認不見的連結：入口不在 `keeping` 裡而且指向的資料夾不存在；別名指向的資料夾不存在。
    private func removeMissing(keeping: Set<UUID>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: byIDDirectory.path)) ?? []
        for name in names where !name.hasPrefix(".") {
            let link = byIDDirectory.appendingPathComponent(name)
            guard let target = destination(of: link), !FileManager.default.fileExists(atPath: target.path) else { continue }
            if let id = UUID(uuidString: name), keeping.contains(id) { continue }
            unlink(link.path)
        }
    }

    /// 先在同一個資料夾建暫存的符號連結，再用 rename(2) 取代：讀的人只會看到舊的或新的連結。
    /// 目標的資料夾不存在時丟出錯誤、什麼都不動：不寫指向不存在的位置的連結（例如重新整理掃描之後才被搬走的資料夾）。
    private func replaceLink(at link: URL, pointingTo directory: URL) throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { throw Self.posixError(ENOENT, path: directory.path) }
        if destination(of: link).map({ Self.same($0, directory) }) == true { return }
        let temporary = link.deletingLastPathComponent().appendingPathComponent(".\(link.lastPathComponent).\(UUID().uuidString).tmp")
        guard symlink(directory.path, temporary.path) == 0 else { throw Self.posixError(errno, path: temporary.path) }
        guard rename(temporary.path, link.path) == 0 else {
            let code = errno
            unlink(temporary.path)
            throw Self.posixError(code, path: link.path)
        }
    }

    private static func same(_ lhs: URL, _ rhs: URL?) -> Bool {
        guard let rhs else { return false }
        return lhs.standardizedFileURL.path == rhs.standardizedFileURL.path
    }

    private static func isListable(_ root: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil
    }

    private static func posixError(_ code: Int32, path: String) -> NSError {
        NSError(
            domain: NSPOSIXErrorDomain, code: Int(code),
            userInfo: [NSFilePathErrorKey: path, NSLocalizedDescriptionKey: "\(path)：\(String(cString: strerror(code)))"])
    }
}
