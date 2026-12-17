import Testing
import Foundation
import SwiftUI
@testable import GoTravel

/// カレンダーの旅行の帯・時間割・予定を探す（4.4）
struct CalendarViewsTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: 帯

    @Test("旅行の帯：週をまたぐと行ごとに切れ、続く側は丸めない。重なる旅行は下の段へ")
    func bands() {
        let trip = CalendarSpan(id: "a", title: "沖縄", color: .green, start: day(12, 12), end: day(12, 16))
        let other = CalendarSpan(id: "b", title: "京都", color: .green, start: day(12, 14), end: day(12, 14))
        // 12/7（月）〜12/13（日）の行と、12/14〜12/20 の行
        let week1 = (7...13).map { Optional(day(12, $0)) }
        let week2 = (14...20).map { Optional(day(12, $0)) }

        let first = CalendarBandLayout.segments(for: [trip], days: week1, calendar: calendar)
        #expect(first.count == 1)
        #expect(first[0].startColumn == 5 && first[0].endColumn == 6)
        #expect(!first[0].continuesLeft && first[0].continuesRight)

        let second = CalendarBandLayout.segments(for: [trip, other], days: week2, calendar: calendar)
        let a = second.first { $0.span.id == "a" }!
        let b = second.first { $0.span.id == "b" }!
        #expect(a.startColumn == 0 && a.endColumn == 2 && a.continuesLeft && !a.continuesRight)
        #expect(a.lane == 0 && b.lane == 1)
    }

    @Test("月の外の日（nil）には帯を引かない")
    func bandsOutsideMonth() {
        let trip = CalendarSpan(id: "a", title: "年越し", color: .green, start: day(12, 30), end: day(12, 31).addingTimeInterval(86_400 * 2))
        let week: [Date?] = [day(12, 28), day(12, 29), day(12, 30), day(12, 31), nil, nil, nil]
        let segments = CalendarBandLayout.segments(for: [trip], days: week, calendar: calendar)
        #expect(segments.count == 1)
        #expect(segments[0].startColumn == 2 && segments[0].endColumn == 3 && segments[0].continuesRight)
    }

    // MARK: 時間割

    private func timed(_ id: String, _ start: (Int, Int), _ end: (Int, Int)?) -> CalendarTimelineItem {
        let plan = Plan(id: id, title: id, startDate: day(12, 14), endDate: day(12, 14), places: [], planType: .daily,
                        time: day(12, 14, hour: start.0, minute: start.1),
                        endTime: end.map { day(12, 14, hour: $0.0, minute: $0.1) })
        return CalendarTimelineItem(time: plan.time!, title: id, subtitle: nil, type: .dailyPlan,
                                    relatedPlan: plan, relatedTravelPlan: nil, hasTime: true)
    }

    @Test("重なった予定は横に分け、重ならない予定は幅いっぱい")
    func scheduleLayout() {
        let items = [timed("a", (9, 0), (10, 30)), timed("b", (10, 0), (11, 0)), timed("c", (13, 0), nil)]
        let blocks = CalendarScheduleView.layout(items, on: day(12, 14), calendar: calendar)
        let a = blocks.first { $0.id.hasSuffix(":a") }!
        let b = blocks.first { $0.id.hasSuffix(":b") }!
        let c = blocks.first { $0.id.hasSuffix(":c") }!
        #expect(a.start == 540 && a.realEnd == 630)
        #expect(a.columns == 2 && b.columns == 2 && a.column == 0 && b.column == 1)
        // 終わりを決めていない予定は1時間
        #expect(c.columns == 1 && c.column == 0 && c.realEnd == 14 * 60)
    }

    @Test("終わりが始まりより前の予定も1時間にする")
    func scheduleLayoutBadEnd() {
        let blocks = CalendarScheduleView.layout([timed("a", (20, 0), (8, 0))], on: day(12, 14), calendar: calendar)
        #expect(blocks.first?.realEnd == 21 * 60)
    }

    @Test("時間割は予定の前後2時間だけ出し、あいだはたたむ。接するまとまりはつなげる。予定が無ければ 9〜18時")
    func timeAxisRanges() {
        let ranges = TimeAxis.visibleRanges(for: [(9 * 60, 10 * 60), (20 * 60, 21 * 60)])
        #expect(ranges.map { [$0.0, $0.1] } == [[7, 12], [18, 23]])
        let touching = TimeAxis.visibleRanges(for: [(10 * 60, 11 * 60), (15 * 60, 16 * 60)])
        #expect(touching.map { [$0.0, $0.1] } == [[8, 18]])
        let edges = TimeAxis.visibleRanges(for: [(30, 90), (23 * 60, 24 * 60)])
        #expect(edges.map { [$0.0, $0.1] } == [[0, 4], [21, 24]])
        #expect(TimeAxis.visibleRanges(for: []).map { [$0.0, $0.1] } == [[9, 18]])
    }

    @Test("たたんだ時間には高さが無く、押しても時刻にならない")
    func timeAxisMapping() {
        let axis = TimeAxis(ranges: [(7, 12), (18, 23)], hourHeight: 44)
        #expect(axis.y(minutes: 7 * 60) == 0)
        #expect(axis.y(minutes: 12 * 60) == 220)
        #expect(axis.y(minutes: 18 * 60) == 220 + TimeAxis.gap)
        #expect(axis.y(minutes: 15 * 60) == nil)
        #expect(axis.minutes(atY: 229) == nil)
        #expect(axis.minutes(atY: 220 + TimeAxis.gap + 22) == 18 * 60 + 30)
        #expect(axis.height == 220 + TimeAxis.gap + 220)
    }

    // MARK: 探す

    @Test("名前・場所・行き先から探せ、言葉が2つなら両方を含むものだけ。続いている旅行は今日へ移る")
    func search() {
        let today = day(12, 15, hour: 12)
        let place = PlannedPlace(name: "鎌倉駅", latitude: 0, longitude: 0)
        let plans = [
            Plan(id: "p1", title: "歯医者", startDate: day(12, 20), endDate: day(12, 20), places: [], planType: .daily),
            Plan(id: "p2", title: "さんぽ", startDate: day(11, 3), endDate: day(11, 3), places: [place]),
        ]
        let trips = [TravelPlan(title: "冬休み", startDate: day(12, 14), endDate: day(12, 17), destination: "沖縄")]

        let byPlace = CalendarSearch.results(query: "鎌倉", plans: plans, travelPlans: trips, tags: [], today: today, calendar: calendar)
        #expect(byPlace.map(\.title) == ["さんぽ"])
        #expect(byPlace.first?.isUpcoming(today: today, calendar: calendar) == false)

        let byDestination = CalendarSearch.results(query: "沖縄", plans: plans, travelPlans: trips, tags: [], today: today, calendar: calendar)
        #expect(byDestination.first?.date == today)
        #expect(byDestination.first?.isUpcoming(today: today, calendar: calendar) == true)

        #expect(CalendarSearch.results(query: "歯医者 沖縄", plans: plans, travelPlans: trips, tags: [], today: today, calendar: calendar).isEmpty)
        #expect(CalendarSearch.results(query: "", plans: plans, travelPlans: trips, tags: [], today: today, calendar: calendar).count == 3)
    }

    /// すぐ作る画面で前の予定を選んだとき、日付は今の日のまま時刻だけを引き継ぐ
    @Test func quickAddKeepsDayAndTakesTime() {
        let previous = day(11, 3, hour: 19)
        let target = day(12, 20)
        let result = QuickAddPlanSheet.onDay(target, time: previous.addingTimeInterval(30 * 60), calendar: calendar)
        #expect(calendar.isDate(result, inSameDayAs: target))
        #expect(calendar.component(.hour, from: result) == 19)
        #expect(calendar.component(.minute, from: result) == 30)
    }

    /// 時間割をなぞった長さ。15分きざみに広げ、上へなぞっても同じ。動かさなければ1時間
    @Test func timeSelectionRange() {
        let down = TimeSelection(dayIndex: 0, anchor: 10 * 60 + 7, current: 11 * 60 + 20, moved: true)
        #expect(down.range(calendarStep: 15) == (start: 600, end: 690))
        let up = TimeSelection(dayIndex: 0, anchor: 11 * 60 + 20, current: 10 * 60 + 7, moved: true)
        #expect(up.range(calendarStep: 15) == (start: 600, end: 690))
        let tiny = TimeSelection(dayIndex: 0, anchor: 600, current: 603, moved: true)
        #expect(tiny.range(calendarStep: 15) == (start: 600, end: 615))
        let held = TimeSelection(dayIndex: 0, anchor: 22 * 60 + 20, current: 22 * 60 + 20, moved: false)
        #expect(held.range(calendarStep: 15) == (start: 1335, end: 1395))
        let late = TimeSelection(dayIndex: 0, anchor: 23 * 60 + 50, current: 23 * 60 + 50, moved: false)
        #expect(late.range(calendarStep: 15).end == 24 * 60)
    }

    /// なぞる指がたたんだ切れ目や外に出たら、近いほうの出している時刻にする
    @Test func timeAxisNearestMinutes() {
        let axis = TimeAxis(ranges: [(9, 12), (18, 21)], hourHeight: 40)
        #expect(axis.nearestMinutes(atY: -20) == 9 * 60)
        #expect(axis.nearestMinutes(atY: 40) == 10 * 60)
        #expect(axis.nearestMinutes(atY: 120 + 4) == 12 * 60)
        #expect(axis.nearestMinutes(atY: 120 + 14) == 18 * 60)
        #expect(axis.nearestMinutes(atY: 999) == 21 * 60)
    }

    /// 動かした予定の終わりがたたんだ時間に入ったら、近いほうの出している時間の端に描く
    @Test func timeAxisNearestY() {
        let axis = TimeAxis(ranges: [(9, 12), (18, 21)], hourHeight: 40)
        #expect(axis.nearestY(minutes: 10 * 60) == 40)
        #expect(axis.nearestY(minutes: 13 * 60) == 120)
        #expect(axis.nearestY(minutes: 17 * 60) == 120 + TimeAxis.gap)
        #expect(axis.nearestY(minutes: 23 * 60) == axis.height)
        #expect(axis.nearestY(minutes: 6 * 60) == 0)
    }

    /// 動かせるのは時刻のある「予定」だけ
    @Test func onlyTimedDailyPlansMove() {
        let timed = Plan(title: "ジム", startDate: day(12, 16), endDate: day(12, 16), places: [], planType: .daily,
                         time: day(12, 16, hour: 20))
        let item = CalendarTimelineItem(time: day(12, 16, hour: 20), title: "ジム", subtitle: nil, type: .dailyPlan,
                                        relatedPlan: timed, relatedTravelPlan: nil, hasTime: true)
        #expect(CalendarScheduleView.isMovable(item))
        let outing = CalendarTimelineItem(time: day(12, 16, hour: 10), title: "さんぽ", subtitle: nil, type: .outingPlan,
                                          relatedPlan: timed, relatedTravelPlan: nil, hasTime: true)
        #expect(!CalendarScheduleView.isMovable(outing))
    }
}
