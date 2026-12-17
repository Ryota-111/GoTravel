import Foundation
import Testing
@testable import GoTravel

struct PlanTextParserTests {
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }
    /// 2026-12-16（水）10:00
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))! }

    func parse(_ text: String) -> PlanTextParser.Result { PlanTextParser.parse(text, now: now, calendar: calendar) }
    func ymd(_ date: Date?) -> String {
        guard let date else { return "nil" }
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(p.year!)-\(p.month!)-\(p.day!)"
    }
    func hm(_ date: Date?) -> String {
        guard let date else { return "nil" }
        let p = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", p.hour!, p.minute!)
    }

    @Test func japaneseTomorrowAtThree() {
        let r = parse("明日15時に歯医者")
        #expect(r.title == "歯医者")
        #expect(ymd(r.day) == "2026-12-17")
        #expect(hm(r.start) == "15:00")
        #expect(r.end == nil)
        #expect(r.recurrence == .none)
    }

    @Test func japaneseVariants() {
        #expect(hm(parse("あさって 午後3時半 美容院").start) == "15:30")
        #expect(ymd(parse("あさって 午後3時半 美容院").day) == "2026-12-18")
        #expect(hm(parse("明日 3時 打ち合わせ").start) == "15:00")
        #expect(hm(parse("明日 朝9時 ジョギング").start) == "9:00")
        #expect(hm(parse("明日 夜7時 飲み会").start) == "19:00")
        #expect(hm(parse("明日 １５：３０ 会議").start) == "15:30")
        #expect(parse("明日の15時から歯医者").title == "歯医者")
        #expect(parse("歯医者 明日 15時").title == "歯医者")
    }

    @Test func japaneseRange() {
        let r = parse("12月20日 15時〜17時 映画")
        #expect(ymd(r.day) == "2026-12-20")
        #expect(hm(r.start) == "15:00")
        #expect(hm(r.end) == "17:00")
        #expect(r.title == "映画")
        let r2 = parse("明日 午後1時から3時まで 面談")
        #expect(hm(r2.start) == "13:00")
        #expect(hm(r2.end) == "15:00")
        #expect(r2.title == "面談")
        let r3 = parse("明日 10:00-11:30 会議")
        #expect(hm(r3.start) == "10:00")
        #expect(hm(r3.end) == "11:30")
    }

    @Test func japaneseDates() {
        #expect(ymd(parse("金曜 飲み会").day) == "2026-12-18")
        #expect(ymd(parse("水曜日 ジム").day) == "2026-12-16")
        #expect(ymd(parse("来週の月曜 会議").day) == "2026-12-21")
        #expect(ymd(parse("今週の月曜 会議").day) == "2026-12-14")
        #expect(ymd(parse("1/5 初詣").day) == "2027-1-5")
        #expect(ymd(parse("2027年3月1日 引っ越し").day) == "2027-3-1")
        #expect(ymd(parse("3日後 返却").day) == "2026-12-19")
        #expect(ymd(parse("20日 支払い").day) == "2026-12-20")
        #expect(ymd(parse("10日 支払い").day) == "2027-1-10")
        #expect(parse("20日 支払い").title == "支払い")
    }

    @Test func recurrence() {
        let r = parse("毎週金曜 19時 ヨガ")
        #expect(r.recurrence == .weekly)
        #expect(ymd(r.day) == "2026-12-18")
        #expect(hm(r.start) == "19:00")
        #expect(r.title == "ヨガ")
        #expect(parse("毎日 7時 薬").recurrence == .daily)
        #expect(parse("平日 朝8時 出社").recurrence == .weekdays)
        #expect(parse("隔週 ゴミ当番").recurrence == .weekly.with(interval: 2))
        #expect(parse("毎月25日 給料日").recurrence == .monthly)
        #expect(ymd(parse("毎月25日 給料日").day) == "2026-12-25")
    }

    @Test func noDateOrTime() {
        let r = parse("牛乳を買う")
        #expect(r.title == "牛乳を買う")
        #expect(ymd(r.day) == "2026-12-16")
        #expect(r.start == nil)
        #expect(!r.hasExplicitDay)
    }

    /// 日付を書かず、時刻がもう過ぎていれば明日
    @Test func passedTimeMovesToTomorrow() {
        let r = parse("8時 ジム")
        #expect(ymd(r.day) == "2026-12-17")
        #expect(hm(r.start) == "8:00")
        #expect(ymd(r.start) == "2026-12-17")
        #expect(ymd(parse("11時 ジム").day) == "2026-12-16")
    }

    /// 「1時間」「3日間」は時刻や日付ではない
    @Test func durationsStayInTitle() {
        let r = parse("ジム1時間")
        #expect(r.start == nil)
        #expect(r.title == "ジム1時間")
        #expect(!parse("3日間 合宿").hasExplicitDay)
    }

    @Test func english() {
        let r = parse("tomorrow 3pm dentist")
        #expect(r.title == "dentist")
        #expect(ymd(r.day) == "2026-12-17")
        #expect(hm(r.start) == "15:00")
        let r2 = parse("Lunch with Ken on Friday at 12:30")
        #expect(r2.title == "Lunch with Ken")
        #expect(ymd(r2.day) == "2026-12-18")
        #expect(hm(r2.start) == "12:30")
        let r3 = parse("Meeting next monday 3-4pm")
        #expect(r3.title == "Meeting")
        #expect(ymd(r3.day) == "2026-12-21")
        #expect(hm(r3.start) == "15:00")
        #expect(hm(r3.end) == "16:00")
        #expect(ymd(parse("Dec 24 party").day) == "2026-12-24")
        #expect(parse("Yoga every friday 7pm").recurrence == .weekly)
        #expect(parse("Yoga every friday 7pm").title == "Yoga")
        #expect(hm(parse("Lunch tomorrow at noon").start) == "12:00")
    }

    /// 1行で入れる画面に出している例が、そのとおり読めること
    @Test func examplesShownOnScreen() {
        let en = parse("Dinner Friday 7pm-9pm")
        #expect(en.title == "Dinner")
        #expect(hm(en.start) == "19:00")
        #expect(hm(en.end) == "21:00")
        let jog = parse("Jogging every Monday 7am")
        #expect(jog.title == "Jogging")
        #expect(jog.recurrence == .weekly)
        #expect(ymd(jog.day) == "2026-12-21")
        #expect(hm(jog.start) == "7:00")
        let ko = parse("금요일 저녁 7시~9시 회식")
        #expect(ko.title == "회식")
        #expect(hm(ko.start) == "19:00")
        #expect(hm(ko.end) == "21:00")
        let ja = parse("毎週月曜 朝7時 ジョギング")
        #expect(ja.title == "ジョギング")
        #expect(hm(ja.start) == "7:00")
    }

    @Test func korean() {
        let r = parse("내일 오후 3시 치과")
        #expect(r.title == "치과")
        #expect(ymd(r.day) == "2026-12-17")
        #expect(hm(r.start) == "15:00")
        let r2 = parse("다음 주 월요일 10시 반에 회의")
        #expect(r2.title == "회의")
        #expect(ymd(r2.day) == "2026-12-21")
        #expect(hm(r2.start) == "10:30")
        #expect(parse("매주 금요일 요가").recurrence == .weekly)
        #expect(parse("매주 금요일 요가").title == "요가")
        #expect(ymd(parse("12월 24일 파티").day) == "2026-12-24")
    }
}

@MainActor
struct QuickPlanEntryTests {
    @Test func makesDailyPlanFromSentence() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10))!
        let parsed = PlanTextParser.parse("毎週金曜 19時〜20時半 ヨガ", now: now, calendar: calendar)
        let plan = QuickPlanEntry.makePlan(from: parsed)
        #expect(plan.title == "ヨガ")
        #expect(plan.planType == .daily)
        #expect(plan.recurrence == .weekly)
        #expect(plan.time != nil)
        #expect(plan.endTime != nil)
        #expect(plan.reminders == PlanReminderDefaults.shared.reminders(for: .daily))
    }

    @Test func confirmationMentionsTitleAndRepeat() {
        let parsed = PlanTextParser.parse("毎日 牛乳を買う")
        let text = QuickPlanEntry.confirmation(QuickPlanEntry.makePlan(from: parsed), now: Date())
        #expect(text.contains("牛乳を買う"))
        #expect(text.contains(PlanRecurrence.daily.displayName))
    }
}
