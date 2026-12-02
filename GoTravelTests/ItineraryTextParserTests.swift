import Testing
import Foundation
@testable import GoTravel

/// 旅程の文章から予定を読む（4.0）。ChatGPT などがよく出す書き方を読めること
struct ItineraryTextParserTests {

    @Test func chatGPTStyleMarkdown() {
        let text = """
        ## 沖縄2泊3日のおすすめプラン

        ### 1日目（12/1）
        - **9:00** 那覇空港に到着
        - **10:30** 首里城見学：琉球王国の歴史を感じられます
          レンタカーで約30分
        - **12:30** 国際通りでランチ

        ### 2日目（12/2）
        - 9:00〜12:00 美ら海水族館
        - 14:00 古宇利島ドライブ
        """
        let days = ItineraryTextParser.parse(text)
        #expect(days.count == 2)
        #expect(days[0].dayNumber == 1)
        #expect(days[0].month == 12 && days[0].day == 1)
        #expect(days[0].items.map(\.title) == ["那覇空港に到着", "首里城見学", "国際通りでランチ"])
        #expect(days[0].items[1].hour == 10 && days[0].items[1].minute == 30)
        // 「：」の後ろと、次の行の説明はメモに
        #expect(days[0].items[1].notes == "琉球王国の歴史を感じられます\nレンタカーで約30分")
        #expect(days[1].items[0].title == "美ら海水族館")
        #expect(days[1].items[0].endHour == 12 && days[1].items[0].endMinute == 0)
    }

    @Test func japaneseTimesAndFullWidth() {
        let text = """
        【Day 1】
        ９：００　ホテル出発
        9時半 朝ごはん
        午後2時 チェックイン
        14時15分〜15時 お茶
        """
        let items = ItineraryTextParser.parse(text).first?.items ?? []
        #expect(items.map(\.title) == ["ホテル出発", "朝ごはん", "チェックイン", "お茶"])
        #expect(items.map(\.hour) == [9, 9, 14, 14])
        #expect(items.map(\.minute) == [0, 30, 0, 15])
        #expect(items[3].endHour == 15)
    }

    @Test func noDayHeadersBecomeOneDay() {
        let days = ItineraryTextParser.parse("8:00 起きる\n9:00 出発")
        #expect(days.count == 1)
        #expect(days[0].dayNumber == nil)
        #expect(days[0].items.count == 2)
    }

    @Test func sentencesWithoutLeadingTimeAreNotItems() {
        // 文中の時刻や、時刻の無い文は予定にしない
        let days = ItineraryTextParser.parse("おすすめは首里城（10:00〜）です。\n楽しい旅を！")
        #expect(days.isEmpty)
    }

    @Test func headerWithTimeIsAnItem() {
        // 「1日目 9:00 出発」は見出しではなく予定
        #expect(ItineraryTextParser.dayHeader("1日目 9:00 出発") == nil)
        #expect(ItineraryTextParser.item("9:00 出発")?.title == "出発")
    }

    @Test func monthDayHeaders() {
        let a = ItineraryTextParser.dayHeader("12月3日（水）")
        #expect(a?.month == 12 && a?.day == 3)
        let b = ItineraryTextParser.dayHeader("■ 1/15 (金)")
        #expect(b == nil || (b?.month == 1 && b?.day == 15))
        let c = ItineraryTextParser.dayHeader(ItineraryTextParser.stripDecorations("■ 1/15 (金)"))
        #expect(c?.month == 1 && c?.day == 15)
    }

    @Test func lateNightWraps() {
        #expect(ItineraryTextParser.item("25:00 夜景")?.hour == 1)
    }

    @Test func katakanaStaysFullWidth() {
        #expect(ItineraryTextParser.normalized("ホテル　１０：００") == "ホテル 10:00")
    }
}

/// 読んだ予定を旅行の日程に入れる（4.0）
struct ItineraryImportTests {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func plan() -> TravelPlan {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let end = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3))!
        return TravelPlan(title: "沖縄", startDate: start, endDate: end, destination: "沖縄")
    }

    @Test func dayNumbersFromHeaders() {
        let days = ItineraryTextParser.parse("1日目\n9:00 A\n2日目\n9:00 B\n5日目\n9:00 C")
        #expect(ItineraryImport.dayNumbers(for: days, plan: plan(), defaultDay: 1) == [1, 2, nil])
    }

    @Test func dayNumbersFromDates() {
        let days = ItineraryTextParser.parse("12/2（水）\n9:00 A\n12月3日\n9:00 B")
        #expect(ItineraryImport.dayNumbers(for: days, plan: plan(), defaultDay: 1) == [2, 3])
    }

    @Test func noHeadersUsesOpenDay() {
        let days = ItineraryTextParser.parse("9:00 A\n10:00 B")
        #expect(ItineraryImport.dayNumbers(for: days, plan: plan(), defaultDay: 2) == [2])
    }

    @Test func applyAddsOnlySelectedWithTimes() {
        let days = ItineraryTextParser.parse("1日目\n9:00〜10:30 首里城\n12:00 そば")
        let selected: Set<String> = [days[0].items[0].id]
        let result = ItineraryImport.apply(days, dayNumbers: [1], selected: selected, to: plan()) { _ in self.tokyo }
        #expect(result.added == 1)
        let item = result.plan.daySchedules.first { $0.dayNumber == 1 }?.scheduleItems.first
        #expect(item?.title == "首里城")
        let calendar = ScheduleClock.calendar(in: tokyo)
        #expect(calendar.component(.hour, from: item!.time) == 9)
        #expect(calendar.component(.day, from: item!.time) == 1)
        #expect(calendar.component(.hour, from: item!.endTime!) == 10)
        #expect(item?.timeZoneIdentifier == "Asia/Tokyo")
    }
}

/// 共有メニューから新しい旅行を作るときの候補（4.0）
struct ItineraryNewPlanTests {

    @Test func titleFromFirstHeading() {
        let text = "もちろんです！\n## 沖縄2泊3日モデルコース\n### 1日目\n9:00 到着"
        #expect(ItineraryImport.suggestedTitle(from: text) == "沖縄2泊3日モデルコース")
        #expect(ItineraryImport.suggestedTitle(from: "1日目\n9:00 到着") == nil)
    }

    @Test func dayCount() {
        let days = ItineraryTextParser.parse("1日目\n9:00 A\n3日目\n9:00 B")
        #expect(ItineraryImport.suggestedDayCount(for: days) == 3)
    }

    @Test func startDateFromHeader() {
        let calendar = Calendar.current
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        // 2日目に 1/16 とあれば、出発は 1/15（年をまたいで来年）
        let days = ItineraryTextParser.parse("1日目\n9:00 A\n2日目（1/16）\n9:00 B")
        let start = ItineraryImport.suggestedStartDate(for: days, today: today, calendar: calendar)
        #expect(start == calendar.date(from: DateComponents(year: 2027, month: 1, day: 15)))
        #expect(ItineraryImport.suggestedStartDate(for: ItineraryTextParser.parse("9:00 A"), today: today) == nil)
    }
}
