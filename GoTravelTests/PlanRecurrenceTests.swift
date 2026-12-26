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

/// 短い月で早めた回のあと、本当の日に戻る（4.4.1）
struct PlanRecurrenceMonthEndTests {

    private func occurrences(_ recurrence: PlanRecurrence, from start: String, count: Int) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        var date = formatter.date(from: start)!
        // 保存して読み直しても続くことも、いっしょに確かめる
        var current = recurrence
        return (0..<count).compactMap { _ in
            guard let next = current.next(after: date, calendar: calendar) else { return nil }
            date = next.date
            current = PlanRecurrence(rawValue: next.recurrence.rawValue)!
            return formatter.string(from: date)
        }
    }

    @Test("31日の毎月は、短い月のあとに31日へ戻る")
    func monthEndReturns() {
        #expect(occurrences(.monthly, from: "2027-01-31", count: 4) == ["2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31"])
        #expect(occurrences(PlanRecurrence(unit: .month, interval: 3), from: "2027-08-31", count: 3)
                == ["2027-11-30", "2028-02-29", "2028-05-31"])
        // 28日の予定は、28日のまま
        #expect(occurrences(.monthly, from: "2027-02-28", count: 2) == ["2027-03-28", "2027-04-28"])
    }

    @Test("2月29日の毎年は、うるう年に29日へ戻る")
    func leapDayReturns() {
        #expect(occurrences(.yearly, from: "2028-02-29", count: 4) == ["2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"])
    }

    @Test("早めた回の日付を自分で直したら、その日で続ける")
    func movedOccurrenceKeepsItsDay() {
        #expect(occurrences(PlanRecurrence(unit: .month, anchorDay: 31), from: "2027-02-10", count: 2) == ["2027-03-10", "2027-04-10"])
    }

    @Test("覚えている日は、同じ繰り返しかどうかの比較に使わない。いらない回には書かない")
    func anchorIsHidden() {
        let anchored = PlanRecurrence(unit: .month, anchorDay: 31)
        #expect(anchored == .monthly)
        #expect(anchored.rawValue == "monthly:1@31")
        #expect(PlanRecurrence.monthly.rawValue == "monthly")
        #expect(PlanRecurrence(rawValue: "monthly:2") == PlanRecurrence(unit: .month, interval: 2))
        #expect(PlanRecurrence(unit: .week, anchorDay: 31).anchorDay == nil)
    }
}
