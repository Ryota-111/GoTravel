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
