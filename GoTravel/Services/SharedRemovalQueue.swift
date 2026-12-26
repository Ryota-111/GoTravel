import Foundation
import os

/// 共有をやめた・抜けたときの、サーバーの片付けの控え（4.4.1）。
///
/// 以前は片付けを1回頼むだけで、圏外だと失敗したまま忘れていた。すると同行者の一覧には旅行が残り続け、
/// 自分の側でも、ゴミ箱から完全に消えたあとの同期で、消したはずの旅行が一覧に戻ることがあった。
/// 終わるまで端末に覚えておき、起動したとき・アプリに戻ったときにやり直す。
///
/// 控えに残っているあいだは、その共有を手元に取り込まない（`contains`）。
/// 退会のときの片付けは別（`AccountDeletionCleanup`。その人の写真をすべて消すなど、範囲が違うため）
@MainActor
final class SharedRemovalQueue {
    static let shared = SharedRemovalQueue()

    struct Entry: Codable, Equatable {
        enum Kind: String, Codable {
            /// 持ち主が共有をやめた・旅行を消した（共有レコードごと消す）
            case ownedPlan
            /// 参加していた旅行から抜けた（自分だけを外す）
            case joinedPlan
            /// 持ち主がカテゴリの共有をやめた
            case ownedCategory
            /// 参加していたカテゴリから抜けた
            case joinedCategory
        }
        var kind: Kind
        /// 旅行計画かカテゴリの id
        var id: String
        var userId: String
        /// 抜けるときに共有のアルバムから消す、自分の写真
        var photoKeys: [String]?
    }

    private let defaults: UserDefaults
    private let remove: (Entry) async throws -> Void
    private static let storageKey = "SharedRemovalQueue_v1"
    private var running: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, remove: @escaping (Entry) async throws -> Void = SharedRemovalQueue.removeFromServer) {
        self.defaults = defaults
        self.remove = remove
    }

    var entries: [Entry] {
        guard let data = defaults.data(forKey: Self.storageKey) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    /// まだ片付いていないか
    func contains(id: String) -> Bool {
        entries.contains { $0.id == id }
    }

    /// 控えてから片付け始める。同じものがもうあれば、新しいほうにする
    func add(_ entry: Entry) {
        guard !CoreDataManager.isEmptyDataMode else { return }
        save(entries.filter { $0.id != entry.id } + [entry])
        Task { await run() }
    }

    /// 控えているものを順に片付ける。片付いたものだけを外す。
    /// 動いている最中に呼ばれたら、それが終わってから残りをやる
    func run() async {
        let previous = running
        let task = Task { @MainActor in
            await previous?.value
            for entry in entries {
                do {
                    try await remove(entry)
                    save(entries.filter { $0 != entry })
                } catch {
                    CloudKitService.shareLogger.error("""
                        共有の片付けに失敗。次にやり直す kind=\(entry.kind.rawValue, privacy: .public) \
                        id=\(entry.id, privacy: .public) error=\(String(describing: error), privacy: .public)
                        """)
                }
            }
        }
        running = task
        await task.value
    }

    /// もう一度共有する・参加する前に、残っている片付けを終わらせる。
    /// 公開のあとに片付けが届くと、作ったばかりの共有が消えるため。終わらなければ投げる
    func finish(id: String) async throws {
        await running?.value
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        try await remove(entry)
        save(entries.filter { $0.id != id })
    }

    private func save(_ entries: [Entry]) {
        if entries.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    /// もう無いものは片付いたとみなす（`CloudKitService` の側で、無ければ何もしない）
    private static func removeFromServer(_ entry: Entry) async throws {
        let cloud = CloudKitService.shared
        switch entry.kind {
        case .ownedPlan:
            try await cloud.deleteSharedTravelPlan(planId: entry.id)
            try? await cloud.deleteAllSharedAlbumPhotos(planId: entry.id)
        case .joinedPlan:
            if let keys = entry.photoKeys, !keys.isEmpty { try await cloud.deleteSharedAlbumPhotos(keys: keys) }
            try await cloud.removeSharedMember(planId: entry.id, userId: entry.userId)
        case .ownedCategory:
            try await AccountDeletionCleanup.removeOwnedCategory(categoryId: entry.id)
        case .joinedCategory:
            try await cloud.updateSharedCategory(categoryId: entry.id) { $0.sharedWith.removeAll { $0 == entry.userId } }
        }
    }
}
