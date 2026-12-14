import Testing
import Foundation
@testable import GoTravel

/// 年末のリプレイ（4.3）。その年の終わった旅行だけで、ランキングと月ごとの数を出す
struct YearReplayTests {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func trip(_ title: String, _ start: Date, days: Int, lat: Double, lon: Double, cost: Double = 0) -> TravelPlan {
        TravelPlan(id: title, title: title, startDate: start, endDate: start.addingTimeInterval(Double(days - 1) * 86_400),
                   destination: title, latitude: lat, longitude: lon,
                   daySchedules: [DaySchedule(dayNumber: 1, date: start, scheduleItems: cost > 0
                                              ? [ScheduleItem(time: start, title: "宿", cost: cost)] : [])])
    }

    private func region(_ lat: Double, _ lon: Double) -> TripRegion? {
        switch (Int(lat), Int(lon)) {
        case (26, 127): return TripRegion(countryCode: "JP", prefectureName: "沖縄県")
        case (43, 141): return TripRegion(countryCode: "JP", prefectureName: "北海道")
        case (21, -157): return TripRegion(countryCode: "US", prefectureName: nil)
        default: return nil
        }
    }

    private func replay(_ plans: [TravelPlan], year: Int, now: Date) -> YearReplay {
        let summary = TripStats.summary(plans: plans, places: [], outings: [], region: region,
                                        period: .year(year), now: now, calendar: calendar)
        return YearReplay.make(plans: plans, summary: summary, year: year, region: region, now: now, calendar: calendar)
    }

    @Test("長かった旅・使った金額・よく行った場所の順に並べ、ほかの年とこれからの旅行は入れない")
    func rankings() {
        let now = date(2026, 12, 10)
        let plans = [
            trip("沖縄 春", date(2026, 3, 20), days: 3, lat: 26.2, lon: 127.6, cost: 50_000),
            trip("沖縄 夏", date(2026, 8, 10), days: 5, lat: 26.3, lon: 127.7, cost: 80_000),
            trip("札幌", date(2026, 8, 25), days: 3, lat: 43.0, lon: 141.3),
            trip("ハワイ", date(2026, 10, 1), days: 6, lat: 21.3, lon: -157.8, cost: 300_000),
            trip("去年の札幌", date(2025, 2, 1), days: 4, lat: 43.0, lon: 141.3),
            trip("年末の沖縄", date(2026, 12, 28), days: 3, lat: 26.2, lon: 127.6),
        ]
        let r = replay(plans, year: 2026, now: now)

        #expect(r.trips.map(\.title) == ["沖縄 春", "沖縄 夏", "札幌", "ハワイ"])
        // 同じ日数なら早い旅行が上
        #expect(r.longestTrips.map(\.title) == ["ハワイ", "沖縄 夏", "沖縄 春", "札幌"])
        // 金額を入れていない札幌は入れない
        #expect(r.topSpendTrips.map(\.title) == ["ハワイ", "沖縄 夏", "沖縄 春"])
        #expect(r.places.map(\.name).first == "沖縄県")
        #expect(r.places.first?.trips == 2)
        #expect(r.places.first?.prefecture == .okinawa)
        #expect(r.places.contains { $0.flag == "🇺🇸" && $0.trips == 1 })
        #expect(r.monthTrips[7] == 2)
        #expect(r.busiestMonths == [8])
    }

    @Test("見せる場面は、その年のデータで決まる")
    func slidesFollowData() {
        let now = date(2026, 12, 10)
        let one = replay([trip("札幌", date(2026, 8, 25), days: 3, lat: 43.0, lon: 141.3)], year: 2026, now: now)
        // 旅行が1つだけならランキングと月は出さず、金額が無ければ金額も出さない
        #expect(ReplaySlide.slides(for: one, coverCount: 0) == [.intro, .totals, .places, .map, .outro])

        let none = replay([], year: 2026, now: now)
        #expect(none.isEmpty)
        #expect(none.busiestMonths.isEmpty)
    }

    @Test("いちばん旅に出た月が同じ数で並べば、全部の月を早い順にあげる（4.3.1、ご報告から）")
    func tiedBusiestMonths() {
        let now = date(2026, 12, 10)
        let plans = [
            trip("沖縄 夏", date(2026, 8, 1), days: 3, lat: 26.2, lon: 127.7),
            trip("沖縄 春", date(2026, 3, 1), days: 3, lat: 26.2, lon: 127.7),
            trip("札幌", date(2026, 8, 20), days: 3, lat: 43.0, lon: 141.3),
            trip("京都", date(2026, 3, 20), days: 2, lat: 35.0, lon: 135.8),
            trip("ハワイ", date(2026, 5, 1), days: 5, lat: 21.3, lon: -157.8),
        ]
        let r = replay(plans, year: 2026, now: now)
        #expect(r.busiestMonths == [3, 8])
        #expect(replay(plans.reversed(), year: 2026, now: now).busiestMonths == [3, 8])
    }

    @Test("ランキングで数が同じなら同じ順位にする（4.3.1）")
    func tiedRanks() {
        #expect(YearReplay.ranks(of: [5, 5, 3, 2, 2]) == [1, 1, 3, 4, 4])
        #expect(YearReplay.ranks(of: [4, 3, 2]) == [1, 2, 3])
        #expect(YearReplay.ranks(of: []) == [])
    }

    @Test("よく行った場所の回数が同じなら、初めて行った順で、何度作っても同じ順になる（4.3、ご報告から）")
    func tiedPlacesKeepOrder() {
        let now = date(2026, 12, 10)
        // 1つの旅行で沖縄と北海道に行き、同じ日に始まるハワイもある。どれも1回
        var both = trip("沖縄と札幌", date(2026, 5, 1), days: 4, lat: 26.2, lon: 127.6)
        both.daySchedules[0].scheduleItems.append(
            ScheduleItem(time: date(2026, 5, 3), title: "札幌", latitude: 43.0, longitude: 141.3))
        let hawaii = trip("ハワイ", date(2026, 5, 1), days: 5, lat: 21.3, lon: -157.8)

        let first = replay([both, hawaii], year: 2026, now: now).places.map(\.id)
        #expect(first.count == 3)
        for _ in 0..<20 {
            #expect(replay([hawaii, both], year: 2026, now: now).places.map(\.id) == first)
            #expect(replay([both, hawaii], year: 2026, now: now).places.map(\.id) == first)
        }
    }
}

