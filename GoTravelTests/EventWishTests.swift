import Testing
import Foundation
import CoreData
@testable import GoTravel

/// 行きたいイベントと、ホームの並び（4.5）
@MainActor
struct EventWishTests {

    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()

    private func day(_ d: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }

    private func status(_ start: Int?, _ end: Int?) -> EventWish.Status {
        EventWish(title: "a", startDate: start.map { day($0) }, endDate: end.map { day($0) }).status(now: day(20, 22), calendar: calendar)
    }

    @Test("始まる前・開催中・最終日・終了・期間未定を、日付で見分ける")
    func statuses() {
        #expect(status(25, 27) == .upcoming(days: 5))
        #expect(status(10, 23) == .open(daysLeft: 3))
        // 最終日の夜でも、まだ終わっていない
        #expect(status(10, 20) == .open(daysLeft: 0))
        #expect(status(10, 19) == .ended)
        #expect(status(nil, nil) == .undated)
    }

    @Test("終わりが近い順に並び、期間の決まっていないものは後ろ")
    func order() {
        let events = [EventWish(title: "未定"), EventWish(title: "遅い", startDate: day(1), endDate: day(30)),
                      EventWish(title: "近い", startDate: day(15), endDate: day(21))]
        #expect(EventWish.sorted(events).map(\.title) == ["近い", "遅い", "未定"])
    }

    @Test("予定にするとき、日付は期間の中のこれからの日から始まり、場所とメモが入る")
    func draft() {
        let place = PlannedPlace(name: "公園", latitude: 35, longitude: 139)
        let open = EventWish(title: "市", startDate: day(1), endDate: day(30), placeName: "公園", place: place, linkURL: "https://example.com", memo: "前売りあり")
        let plan = open.draftPlan(now: day(20, 9), calendar: calendar)
        #expect(plan.startDate == day(20) && plan.places.map(\.name) == ["公園"] && plan.linkURL == "https://example.com")
        #expect(plan.description?.contains("前売りあり") == true)
        let later = EventWish(title: "市", startDate: day(25), endDate: day(30), placeName: "広場").draftPlan(now: day(20), calendar: calendar)
        // 地図で選んでいない場所は説明に入る
        #expect(later.startDate == day(25) && later.places.isEmpty && later.description?.contains("広場") == true)
    }

    private func makeContext() throws -> NSManagedObjectContext {
        let model = CoreDataManager.shared.persistentContainer.managedObjectModel
        let container = NSPersistentContainer(name: "EventWishTest", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        return container.viewContext
    }

    @Test("保存して読み直せる。直すと置き換わり、人ごとに分かれる")
    func store() throws {
        let context = try makeContext()
        let store = EventWishStore(context: context)
        store.setup(userId: "me")
        var event = EventWish(title: "市", startDate: day(1), endDate: day(30), placeName: "公園",
                              place: PlannedPlace(name: "公園", latitude: 35, longitude: 139), memo: "前売りあり")
        store.save(event)
        event.title = "冬の市"
        event.notifiesBeforeEnd = false
        store.save(event)
        store.markPlanned(event.id, planId: "p")

        let reopened = EventWishStore(context: context)
        reopened.setup(userId: "me")
        let read = try #require(reopened.events.first)
        #expect(reopened.events.count == 1)
        #expect(read.title == "冬の市" && read.planId == "p" && read.notifiesBeforeEnd == false)
        #expect(read.startDate == day(1) && read.endDate == day(30) && read.place?.latitude == 35)
        reopened.setup(userId: "other")
        #expect(reopened.events.isEmpty)

        store.delete(event)
        #expect(store.events.isEmpty)
    }

    @Test("書き出したファイルに入り、読み込むと戻る。もう一度読み込んでも2つにならない")
    func exportAndImport() throws {
        let source = try makeContext()
        EventWishEntity.create(from: EventWish(id: "e", title: "市", endDate: day(30)), userId: "old", context: source)
        try source.save()
        let file = DataExportService.collect(userId: "old", context: source)
        #expect(file.events.map(\.title) == ["市"])
        let read = try TravoryExport.decoder().decode(TravoryExport.self, from: TravoryExport.encoder().encode(file))

        let target = try makeContext()
        for _ in 0..<2 { _ = DataExportService.apply(read, userId: "me", context: target, imagesFolder: nil) }
        #expect(try EventWishEntity.fetchByUser(userId: "me", context: target).compactMap { $0.toEvent()?.title } == ["市"])
    }

    private func notices(_ event: EventWish, now: Date) -> [String] {
        event.notices(now: now, calendar: calendar).map { notice in
            let parts = calendar.dateComponents([.day, .hour], from: notice.date)
            return "\(notice.id.split(separator: "_").last!) \(parts.day!)日\(parts.hour!)時"
        }
    }

    @Test("終わる日の1週間前の朝と、前日の夜に知らせる。過ぎた分・予定にしたもの・切ったものは知らせない")
    func noticeDates() {
        var event = EventWish(title: "市", startDate: day(1), endDate: day(25))
        #expect(notices(event, now: day(10)) == ["week 18日10時", "day 24日18時"])
        #expect(notices(event, now: day(20)) == ["day 24日18時"])
        #expect(notices(event, now: day(24, 19)).isEmpty)
        // まだ始まっていないうちに「あと1週間で終わります」とは言わない
        #expect(notices(EventWish(title: "祭", startDate: day(23), endDate: day(25)), now: day(10)) == ["day 24日18時"])
        // 1日だけのものは、その日の前に知らせる
        #expect(notices(EventWish(title: "花火", startDate: day(25), endDate: day(25)), now: day(10)) == ["week 18日10時", "day 24日18時"])
        #expect(notices(EventWish(title: "未定"), now: day(10)).isEmpty)
        event.notifiesBeforeEnd = false
        #expect(notices(event, now: day(10)).isEmpty)
        event.notifiesBeforeEnd = nil
        event.planId = "p"
        #expect(notices(event, now: day(10)).isEmpty)
    }

    @Test("ホームは、はじめは今までどおり。並びと隠した欄を覚え、最後の1つは隠せない")
    func homeLayout() {
        var layout = HomeLayout()
        #expect(layout.visible == [.travel, .plans])
        layout.setVisible(true, .events)
        layout.move(.plans, by: -1)
        layout.move(.plans, by: -1)
        layout.setVisible(false, .travel)
        #expect(layout.visible == [.plans, .events])
        #expect(HomeLayout(rawValue: layout.rawValue) == layout)
        layout.setVisible(false, .events)
        layout.setVisible(false, .plans)
        #expect(layout.visible == [.plans])
        // 壊れた値・知らない欄・全部隠した値でも、ホームは空にならない
        #expect(HomeLayout(rawValue: "") == HomeLayout())
        #expect(HomeLayout(rawValue: "future,plans").visible == [.plans, .travel])
        #expect(!HomeLayout(rawValue: "-travel,-events,-plans").visible.isEmpty)
    }
}
