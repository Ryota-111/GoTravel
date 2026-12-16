import Testing
import Foundation
@testable import GoTravel

/// 繰り返し（4.4 で毎日・平日・間隔を足した）
struct PlanRecurrenceTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }

    private func day(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 9))!
    }

    @Test("今までの繰り返しは前と同じ文字で保存する（前の版でも読める）")
    func legacyRawValues() {
        #expect(PlanRecurrence.none.rawValue == "none")
        #expect(PlanRecurrence.weekly.rawValue == "weekly")
        #expect(PlanRecurrence.monthly.rawValue == "monthly")
        #expect(PlanRecurrence.yearly.rawValue == "yearly")
        #expect(PlanRecurrence(rawValue: "weekly") == .weekly)
    }

    @Test("毎日・平日・間隔は新しい文字で保存し、読み戻せる")
    func newRawValues() {
        let everyTwoWeeks = PlanRecurrence(unit: .week, interval: 2)
        #expect(everyTwoWeeks.rawValue == "weekly:2")
        #expect(PlanRecurrence(rawValue: "weekly:2") == everyTwoWeeks)
        #expect(PlanRecurrence(rawValue: "daily") == .daily)
        #expect(PlanRecurrence(rawValue: "weekdays") == .weekdays)
        #expect(PlanRecurrence(rawValue: "hourly") == nil)
    }

    @Test("知らない繰り返しは、繰り返さない予定として読む")
    func unknownDecodesAsNone() throws {
        let data = Data(#"["hourly", "monthly:3"]"#.utf8)
        let decoded = try JSONDecoder().decode([PlanRecurrence].self, from: data)
        #expect(decoded == [.none, PlanRecurrence(unit: .month, interval: 3)])
        let encoded = try JSONEncoder().encode([PlanRecurrence.daily])
        #expect(String(data: encoded, encoding: .utf8) == #"["daily"]"#)
    }

    @Test("次の回")
    func nextDates() {
        // 2026/12/18 は金曜。平日の次は月曜
        #expect(calendar.component(.day, from: PlanRecurrence.weekdays.nextDate(after: day(12, 18), calendar: calendar)!) == 21)
        #expect(calendar.component(.day, from: PlanRecurrence.weekdays.nextDate(after: day(12, 16), calendar: calendar)!) == 17)
        #expect(calendar.component(.day, from: PlanRecurrence.daily.nextDate(after: day(12, 16), calendar: calendar)!) == 17)
        let twoWeeks = PlanRecurrence(unit: .week, interval: 2).nextDate(after: day(12, 16), calendar: calendar)!
        #expect(calendar.component(.day, from: twoWeeks) == 30)
        let threeMonths = PlanRecurrence(unit: .month, interval: 3).nextDate(after: day(12, 16), calendar: calendar)!
        #expect(calendar.component(.month, from: threeMonths) == 3)
        #expect(PlanRecurrence.none.nextDate(after: day(12, 16), calendar: calendar) == nil)
    }

    @Test("間隔は1〜99で、繰り返さない・平日は1だけ")
    func intervalBounds() {
        #expect(PlanRecurrence(unit: .day, interval: 0).interval == 1)
        #expect(PlanRecurrence(unit: .day, interval: 500).interval == 99)
        #expect(PlanRecurrence(unit: .weekday, interval: 3).interval == 1)
        #expect(!PlanRecurrence.weekdays.hasInterval)
        #expect(PlanRecurrence.weekly.with(interval: 2).displayName.contains("2"))
    }
}

struct PlanReminderChoiceTests {
    @Test func togglingKeepsFiringOrder() {
        let start: [PlanReminder] = [.tenMinutesBefore]
        let added = PlanReminder.toggling(.eveningBefore, in: start)
        #expect(added == [.eveningBefore, .tenMinutesBefore])
        #expect(PlanReminder.toggling(.tenMinutesBefore, in: added) == [.eveningBefore])
    }

    @Test func summaryNamesSingleOrCounts() {
        #expect(PlanReminder.summary([]) == String(localized: "なし"))
        #expect(PlanReminder.summary([.atStart]) == PlanReminder.atStart.displayName)
        #expect(PlanReminder.summary([.atStart, .tenMinutesBefore]).contains("2"))
    }

    /// 作るときに全部外したら、通知しない予定として残る（初期設定に戻らない）
    @Test func emptyChoiceMeansNoReminders() {
        let plan = Plan(title: "ジム", startDate: Date(), endDate: Date(), places: [], planType: .daily,
                        time: Date(), reminders: [])
        #expect(plan.effectiveReminders.isEmpty)
    }
}
