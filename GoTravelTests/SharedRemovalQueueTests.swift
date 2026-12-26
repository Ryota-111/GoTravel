import Testing
import Foundation
@testable import GoTravel

/// 共有をやめた・抜けたときの片付けの控え（4.4.1）と、共有レコードに書いてよいかの判断
@MainActor
struct SharedRemovalQueueTests {

    private struct Offline: Error {}

    private final class Server {
        var isOnline = false
        var removed: [String] = []
    }

    private func makeQueue(_ server: Server) -> SharedRemovalQueue {
        let defaults = UserDefaults(suiteName: "SharedRemovalQueueTests-\(UUID().uuidString)")!
        return SharedRemovalQueue(defaults: defaults) { entry in
            guard server.isOnline else { throw Offline() }
            server.removed.append(entry.id)
        }
    }

    @Test("圏外で片付けられなかった共有は覚えておき、つながったら片付ける")
    func retriesUntilRemoved() async {
        let server = Server()
        let queue = makeQueue(server)
        queue.add(.init(kind: .ownedPlan, id: "p1", userId: "me"))
        await queue.run()
        #expect(queue.contains(id: "p1"))

        server.isOnline = true
        await queue.run()
        #expect(!queue.contains(id: "p1"))
        #expect(server.removed == ["p1"])
        await queue.run()
        #expect(server.removed == ["p1"])
    }

    @Test("もう一度共有する前に、残っている片付けを終わらせる。終わらなければ共有しない")
    func finishBeforeSharingAgain() async throws {
        let server = Server()
        let queue = makeQueue(server)
        queue.add(.init(kind: .ownedPlan, id: "p1", userId: "me"))
        await #expect(throws: Offline.self) { try await queue.finish(id: "p1") }
        #expect(queue.contains(id: "p1"))
        server.isOnline = true
        try await queue.finish(id: "p1")
        #expect(!queue.contains(id: "p1"))
        // 控えに無いものは何もしない
        try await queue.finish(id: "p2")
        #expect(server.removed == ["p1"])
    }

    @Test("突き合わせに使った内容からサーバーが進んでいたら、書かない")
    func publishBasis() {
        let date = Date(timeIntervalSince1970: 1_700_000_000.1234567)
        let basis = SharedPublishBasis.updatedAt(date)
        // CloudKit は1ミリ秒より細かい部分を落とす
        #expect(basis.allowsWriting(over: Date(timeIntervalSince1970: 1_700_000_000.123)))
        #expect(!basis.allowsWriting(over: date.addingTimeInterval(1)))
        #expect(SharedPublishBasis.overwrite.allowsWriting(over: date.addingTimeInterval(1)))
        // 更新時刻の無い古いレコードには書ける
        #expect(basis.allowsWriting(over: nil))
    }
}
