import Testing
import Foundation
@testable import GoTravel

/// Siri・ショートカットで読み上げる文（4.0）
@MainActor
struct TripIntentTextTests {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func okinawa() -> TravelPlan {
        var plan = TravelPlan(id: "t1", title: "沖縄 3泊4日", startDate: at(12, 2, 0), endDate: at(12, 5, 0),
                              destination: "沖縄", userId: "me", updatedAt: at(11, 1, 0))
        let zone = TimeZone.current.identifier
        plan.daySchedules = [
            DaySchedule(dayNumber: 1, date: at(12, 2, 0), scheduleItems: [
                ScheduleItem(id: "b", time: at(12, 2, 10, 30), title: "レンタカーを借りる", timeZoneIdentifier: zone),
                ScheduleItem(id: "a", time: at(12, 2, 7), title: "羽田空港を出発", timeZoneIdentifier: zone),
                ScheduleItem(id: "c", time: at(12, 2, 18, 30), title: "海を見ながら夕食", timeZoneIdentifier: zone),
            ]),
        ]
        return plan
    }

    @Test func beforeTheTrip() {
        let text = TripIntentText.nextTrip(okinawa(), now: at(11, 30, 9))
        #expect(text.hasPrefix("次の旅行は沖縄 3泊4日。12月2日(水)〜12月5日(土)で、出発まであと2日です。"))
        #expect(text.contains("1日目の最初の予定は 7:00 羽田空港を出発 です。") || text.contains("1日目の最初の予定は 07:00 羽田空港を出発 です。"))
    }

    @Test func tomorrow() {
        #expect(TripIntentText.nextTrip(okinawa(), now: at(12, 1, 20)).contains("出発まで明日です。"))
    }

    @Test func duringTheTripSkipsFinishedPlans() {
        let text = TripIntentText.nextTrip(okinawa(), now: at(12, 2, 12))
        #expect(text.hasPrefix("沖縄 3泊4日の旅行中です（1日目）。"))
        #expect(!text.contains("羽田空港を出発"))
        #expect(!text.contains("レンタカーを借りる"))
        #expect(text.contains("海を見ながら夕食"))
    }

    @Test func emptyDay() {
        let text = TripIntentText.day(okinawa(), dayNumber: 3, now: at(11, 1, 9))
        #expect(text == "沖縄 3泊4日 3日目（12月4日(金)）\n予定はまだありません。")
    }

    @Test func orderPutsUpcomingFirst() {
        var past = okinawa(); past.id = "p"; past.startDate = at(1, 1, 0); past.endDate = at(1, 2, 0)
        var later = okinawa(); later.id = "l"; later.startDate = at(12, 20, 0); later.endDate = at(12, 21, 0)
        let order = TripIntentData.ordered([later, past, okinawa()], now: at(11, 30, 9)).map(\.id)
        #expect(order == ["t1", "l", "p"])
    }
}

/// Siri の「今日の予定」「次の予定」に、普段の予定（日常・おでかけ・記念日）も入ること（4.1）
@MainActor
struct PlanIntentTextTests {

    private func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func plan(_ title: String, _ month: Int, _ day: Int, time: (Int, Int)? = nil, endDay: Int? = nil,
                      type: PlanType = .daily) -> Plan {
        var plan = Plan(title: title, startDate: at(month, day, 0), endDate: at(month, endDay ?? day, 0), places: [],
                        createdAt: at(1, 1, 0))
        plan.planType = type
        plan.time = time.map { at(month, day, $0.0, $0.1) }
        return plan
    }

    @Test func todayListsEverydayPlansInOrder() {
        let plans = [plan("ジム", 12, 5, time: (20, 0)), plan("歯医者", 12, 5, time: (10, 30)),
                     plan("結婚記念日", 12, 5, type: .anniversary), plan("明日の用事", 12, 6, time: (9, 0))]
        let text = PlanIntentText.today(trips: [], plans: plans, now: at(12, 5, 9))
        #expect(text == "今日の予定\n終日 結婚記念日\n10:30 歯医者\n20:00 ジム")
    }

    @Test func todaySkipsFinishedPlans() {
        let plans = [plan("歯医者", 12, 5, time: (10, 30)), plan("ジム", 12, 5, time: (20, 0))]
        #expect(PlanIntentText.today(trips: [], plans: plans, now: at(12, 5, 12)) == "今日の予定\n20:00 ジム")
        #expect(PlanIntentText.today(trips: [], plans: plans, now: at(12, 5, 22)) == "今日はこのあとの予定はありません。")
        #expect(PlanIntentText.today(trips: [], plans: [], now: at(12, 5, 9)) == "今日の予定はありません。")
    }

    @Test func nextPlan() {
        let plans = [plan("ジム", 12, 5, time: (20, 0)), plan("鎌倉さんぽ", 12, 7, type: .outing)]
        #expect(PlanIntentText.next(trips: [], plans: plans, now: at(12, 5, 9)) == "次の予定は今日 20:00 のジムです。")
        #expect(PlanIntentText.next(trips: [], plans: plans, now: at(12, 5, 21)).hasPrefix("次の予定は12月7日(月)（終日）の鎌倉さんぽ"))
        #expect(PlanIntentText.next(trips: [], plans: plans, now: at(12, 6, 21)) == "次の予定は明日（終日）の鎌倉さんぽです。")
        #expect(PlanIntentText.next(trips: [], plans: [], now: at(12, 5, 9)) == "これからの予定はまだありません。")
    }

    /// 今日ずっと続いている予定より、これから始まる時刻の予定を先に
    @Test func timedPlanBeatsOngoingAllDay() {
        let plans = [plan("北海道の出張", 12, 4, endDay: 12, type: .outing), plan("ジム", 12, 5, time: (20, 0))]
        #expect(PlanIntentText.next(trips: [], plans: plans, now: at(12, 5, 9)) == "次の予定は今日 20:00 のジムです。")
    }
}
