import Testing
@testable import GoTravel

/// 今日の予定の「いま」の印（4.4。「1つ先の予定がピックアップされる」とのご報告から）
struct ScheduleNowPointerTests {
    private func slots(_ items: [(Int?, Int?)], now: Int) -> [ScheduleNowPointer.Slot] {
        items.map { ScheduleNowPointer.Slot(start: $0.0, end: $0.1, now: now) }
    }

    private let lunch = (14 * 60, 15 * 60)   // 14:00〜15:00
    private let museum = (16 * 60, nil as Int?) // 16:00〜

    @Test("最中の予定に印を付ける（次の予定ではなく）")
    func ongoingItem() {
        let items: [(Int?, Int?)] = [(9 * 60, 10 * 60), (lunch.0, lunch.1), (museum.0, museum.1)]
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 14 * 60 + 30)) == 1)
    }

    @Test("終わったあと、次が始まるまでは次の予定")
    func betweenItems() {
        let items: [(Int?, Int?)] = [(lunch.0, lunch.1), (museum.0, museum.1)]
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 15 * 60 + 20)) == 1)
    }

    @Test("終わりの無い予定は、次の予定が始まるまで続く")
    func openEnded() {
        let items: [(Int?, Int?)] = [(10 * 60, nil), (13 * 60, nil)]
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 12 * 60)) == 0)
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 13 * 60)) == 1)
        // 最後の予定は2時間で済む
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 14 * 60 + 59)) == 1)
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 15 * 60 + 1)) == nil)
    }

    @Test("始まる前は最初の予定、時刻の無い予定には付けない")
    func beforeAndUndecided() {
        let items: [(Int?, Int?)] = [(nil, nil), (10 * 60, 11 * 60)]
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 8 * 60)) == 1)
    }

    @Test("日付をまたいで終わる予定は、夜中も続いている")
    func overnight() {
        let items: [(Int?, Int?)] = [(22 * 60, 1 * 60)]
        #expect(ScheduleNowPointer.currentIndex(slots(items, now: 23 * 60 + 30)) == 0)
    }
}
