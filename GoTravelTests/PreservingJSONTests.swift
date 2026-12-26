import Testing
import Foundation
@testable import GoTravel

/// 読めない項目があっても、ほかの項目を失わない（4.4.1）
struct PreservingJSONTests {

    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func objects(_ data: Data?) throws -> [[String: Any]] {
        let data = try #require(data)
        let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        return try #require(list)
    }

    /// 1つの項目の値を書き換えて、この版では読めない形にする
    private func breaking(_ data: Data?, _ change: (inout [[String: Any]]) -> Void) throws -> Data {
        var list = try objects(data)
        change(&list)
        return try JSONSerialization.data(withJSONObject: list)
    }

    @Test("持ち物の1件が知らない種類でも、ほかの持ち物は読め、保存しても消えない")
    func unknownPackingKind() throws {
        let items = [PackingItem(name: "充電器"), PackingItem(name: "新しい種類"), PackingItem(name: "傘")]
        let stored = try breaking(PreservingJSON.encode(items, keeping: nil as Data?)) { $0[1]["kind"] = "future" }

        var read = PreservingJSON.decode(PackingItem.self, from: stored)
        #expect(read.map(\.name) == ["充電器", "傘"])

        read[0].isChecked = true
        let saved = PreservingJSON.encode(read, keeping: stored)
        #expect(try objects(saved).compactMap { $0["name"] as? String } == ["充電器", "傘", "新しい種類"])
        // もう一度保存しても増えない
        let again = PreservingJSON.encode(PreservingJSON.decode(PackingItem.self, from: saved), keeping: saved)
        #expect(try objects(again).count == 3)
        // 全部消しても、読めない分は残る
        #expect(try objects(PreservingJSON.encode([PackingItem](), keeping: stored)).count == 1)
    }

    @Test("日程の1件が読めなくても、同じ日のほかの予定は読め、保存すると同じ日に戻る")
    func unreadableScheduleItem() throws {
        let days = [DaySchedule(dayNumber: 1, date: day, scheduleItems: [ScheduleItem(time: day, title: "首里城"),
                                                                         ScheduleItem(time: day, title: "読めない")]),
                    DaySchedule(dayNumber: 2, date: day, scheduleItems: [ScheduleItem(time: day, title: "水族館")])]
        let stored = try breaking(PreservingJSON.encode(days, keeping: nil as Data?)) { list in
            var items = list[0]["scheduleItems"] as? [[String: Any]] ?? []
            items[1]["time"] = ["future": 1]
            list[0]["scheduleItems"] = items
        }
        let read = PreservingJSON.decode(DaySchedule.self, from: stored)
        #expect(read.map { $0.scheduleItems.map(\.title) } == [["首里城"], ["水族館"]])

        let saved = try objects(PreservingJSON.encode(read, keeping: stored))
        #expect(saved.count == 2)
        #expect((saved[0]["scheduleItems"] as? [[String: Any]])?.compactMap { $0["title"] as? String } == ["首里城", "読めない"])
    }

    @Test("一覧の形ですらないデータは、空で上書きしない")
    func corruptedDataIsKept() {
        let corrupted = Data("こわれた".utf8)
        #expect(PreservingJSON.decode(PackingItem.self, from: corrupted).isEmpty)
        #expect(PreservingJSON.encode([PackingItem](), keeping: corrupted) == corrupted)
    }

    @Test("全部読めるときは今までどおり。空にしたら欄も空になる")
    func readableDataIsUnchanged() {
        let stored = PreservingJSON.encode([PackingItem(name: "傘")], keeping: nil as Data?)
        #expect(PreservingJSON.encode([PackingItem](), keeping: stored) == nil)
        #expect(PreservingJSON.isFullyReadable(PackingItem.self, stored.flatMap { String(data: $0, encoding: .utf8) }))
        #expect(!PreservingJSON.isFullyReadable(PackingItem.self, "[{\"kind\":\"future\"}]"))
        #expect(PreservingJSON.isFullyReadable(PackingItem.self, nil))
    }
}
