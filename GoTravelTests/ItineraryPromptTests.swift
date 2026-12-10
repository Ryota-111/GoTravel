import Testing
import Foundation
@testable import GoTravel

/// 「AI と一緒に作る」のお願いの文（4.0）。お願いした書き方の返事を、取り込みがそのまま読めること
struct ItineraryPromptTests {

    private func date(_ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    @Test func promptHasConditionsAndFormat() {
        var prompt = ItineraryPrompt(destination: "沖縄", dates: [date(12, 2), date(12, 3), date(12, 4)])
        prompt.party = .couple
        prompt.pace = .relaxed
        prompt.interests = ["食べ歩き", "自然・景色"]
        prompt.request = "首里城は必ず"
        let text = prompt.text
        #expect(text.contains("沖縄への2泊3日の旅行"))
        #expect(text.contains("12月2日(水)〜12月4日(金)（3日間）"))
        #expect(text.contains("・一緒に行く人：ふたり"))
        #expect(text.contains("・ペース：のんびり"))
        #expect(text.contains("・したいこと：食べ歩き、自然・景色"))
        #expect(text.contains("・お願い：首里城は必ず"))
        #expect(text.contains("Day 1（12/2）"))
        // 決まっている予定を選んでいなければ、その見出しは出さない
        #expect(!text.contains("もう決まっている予定】"))
        // 会話の文は残してもらい、旅程は毎回最後にコードブロックで
        #expect(text.contains("ふだんどおりの会話の文"))
        #expect(text.contains("毎回、直したあとの旅程の全体"))
        #expect(text.contains("営業時間と入場料"))
        #expect(!text.contains("前置きやまとめ"))
    }

    /// 会話をまとめてコピーして旅程の囲みが2つあるときは、最後（直したあと）の旅程を読む
    @Test func readsTheLastItineraryBlock() {
        let reply = """
        こんな旅程はいかがでしょう。
        ```
        Day 1（12/2）
        09:00 首里城を見学
        ```
        直しました！ 朝はゆっくりにしています。
        ```text
        Day 1（12/2）
        10:30 首里城を見学｜場所：首里城公園
        12:00 沖縄そばのランチ
        ```
        ほかに直したいところはありますか？
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days.count == 1)
        #expect(days[0].items.map(\.title) == ["首里城を見学", "沖縄そばのランチ"])
        #expect(days[0].items[0].hour == 10)
    }

    @Test func dayTripAndEmptyDestination() {
        let text = ItineraryPrompt(destination: "", dates: [date(5, 1)]).text
        #expect(text.hasPrefix("旅行先への日帰りの旅行"))
        #expect(!text.contains("一緒に行く人"))
    }

    @Test func existingPlansAreListedByDay() {
        var prompt = ItineraryPrompt(destination: "京都", dates: [date(12, 20), date(12, 21)])
        prompt.existing = [[.init(time: "08:00", title: "新幹線で京都へ")], [], ]
        let text = prompt.text
        #expect(text.contains("【もう決まっている予定】"))
        #expect(text.contains("Day 1（12/20）\n08:00 新幹線で京都へ"))
        #expect(!text.contains("Day 2（12/21）\n"))
    }

    /// お願いした形で返ってきた返事を、そのまま日ごとの予定に読めること
    @Test func replyInRequestedFormatIsReadable() {
        let reply = """
        Day 1（12/2）
        09:00 首里城を見学｜場所：首里城公園｜ゆいレール首里駅から歩いて15分
        12:00 沖縄そばのランチ｜場所：首里そば｜人気店なので早めに

        Day 2（12/3）
        08:30 美ら海水族館｜場所：沖縄美ら海水族館｜車で約2時間
        14:00 古宇利島をドライブ
        場所：古宇利大橋
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days.count == 2)
        #expect(days[0].dayNumber == 1 && days[0].month == 12 && days[0].day == 2)
        #expect(days[0].items.map(\.title) == ["首里城を見学", "沖縄そばのランチ"])
        #expect(days[0].items.map(\.location) == ["首里城公園", "首里そば"])
        #expect(days[0].items[0].notes == "ゆいレール首里駅から歩いて15分")
        #expect(days[0].items[0].endHour == nil)
        #expect(days[1].items.map(\.title) == ["美ら海水族館", "古宇利島をドライブ"])
        #expect(days[1].items.map(\.location) == ["沖縄美ら海水族館", "古宇利大橋"])
        #expect(days[1].items[0].hour == 8 && days[1].items[0].minute == 30)
        #expect(days[1].items[1].notes == nil)
    }

    /// 場所の名前は予定に入る（座標はあれば）
    @Test func locationGoesIntoScheduleItem() {
        let start = date(12, 2)
        let plan = TravelPlan(id: "p", title: "沖縄", startDate: start, endDate: date(12, 3), destination: "沖縄",
                              userId: "me", updatedAt: start)
        let days = ItineraryTextParser.parse("Day 1\n09:00 首里城を見学｜場所：首里城公園\n12:00 ランチ")
        let ids = Set(days.flatMap(\.items).map(\.id))
        let point = PlaceCoordinate(latitude: 26.217, longitude: 127.719)
        let result = ItineraryImport.apply(days, dayNumbers: [1], selected: ids, to: plan,
                                           coordinates: [days[0].items[0].id: point]) { _ in .current }
        let items = result.plan.daySchedules.first { $0.dayNumber == 1 }?.scheduleItems ?? []
        #expect(result.added == 2)
        #expect(items[0].location == "首里城公園")
        #expect(items[0].latitude == 26.217 && items[0].longitude == 127.719)
        #expect(items[1].location == nil && items[1].latitude == nil)
    }

    /// ChatGPT からコピーすると行の終わりに「\」が残る。名前やメモに入れない
    @Test func trailingBackslashesAreRemoved() {
        let days = ItineraryTextParser.parse("Day 1（12/2）\\\n09:00 首里城を見学｜場所：首里城公園｜歩いて15分\\\n12:00 ランチ \\\n")
        #expect(days.count == 1)
        #expect(days[0].items.map(\.title) == ["首里城を見学", "ランチ"])
        #expect(days[0].items[0].location == "首里城公園")
        #expect(days[0].items[0].notes == "歩いて15分")
    }

    /// アプリの画面の文字（「Canvas」「4.1」など）は、最後の予定のメモに入れない
    @Test func appLeftoversAreNotNotes() {
        let reply = """
        Day 1（12/2）
        18:00 夕食｜場所：首里そば
        Canvas
        4.1
        4.3
        GPT-4o
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days[0].items.last?.notes == nil)
    }

    /// ChatGPT の返事を丸ごとコピーすると、最後に地図の札や操作の説明が付いてくる。メモに入れない
    @Test func chatGPTMapLeftoversAreNotNotes() {
        let reply = """
        Day 1（12/2）\\
        17:00 アメ横商店街で食べ歩き｜場所：アメ横商店街｜海鮮串、たこ焼き\\
        18:30 アメ横で夕食｜場所：アメ横商店街｜気になるお店に入って東京グルメを満喫する

        canvas

        4.1

        4.3

        Use two fingers to move the map

        Use ⌘ + scroll to zoom the map

        Fish Market Tsukiji Outer Market4.1•Wholesale market

        Nakamise Shopping Street4.3•Tourist attraction 営業時間外
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days.count == 1)
        #expect(days[0].items.count == 2)
        #expect(days[0].items[0].notes == "海鮮串、たこ焼き")
        #expect(days[0].items[1].notes == "気になるお店に入って東京グルメを満喫する")
        #expect(ItineraryTextParser.cleanedPaste("a\\\nb \\\nc") == "a\nb\nc")
    }

    /// 空いた行のあとの文は、前の予定のメモにしない
    @Test func blankLineEndsNotes() {
        let days = ItineraryTextParser.parse("Day 1\n09:00 首里城\n歩いて15分\n\n楽しい旅を！")
        #expect(days[0].items[0].notes == "歩いて15分")
    }

    /// コードブロックで返ってきたら、囲みの中だけを読む（前置き・まとめの時刻を予定にしない）
    @Test func readsOnlyInsideCodeBlock() {
        let reply = """
        おすすめの旅程です！ 9:00 に出発すると楽です。

        ```text
        Day 1（12/2）
        09:00 首里城を見学｜場所：首里城公園
        ```

        楽しい旅を！ 4.1
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days.count == 1)
        #expect(days[0].items.map(\.title) == ["首里城を見学"])
        #expect(days[0].items[0].notes == nil)
    }

    /// 韓国語のお願いの文（4.2）で頼んだ形の返事も、場所まで読めること。「2일차」の見出しも読む
    @Test func koreanReplyIsReadable() {
        let text = ItineraryPrompt(destination: "오키나와", dates: [date(12, 2), date(12, 3)]).koreanText
        #expect(text.hasPrefix("오키나와 1박 2일 여행 일정을 짜 주세요."))
        #expect(text.contains("Day 1 (12/2)"))
        let reply = """
        좋아요!
        ```
        Day 1 (12/2)
        09:00 슈리성 관람 | 장소: 슈리성 공원 | 유이레일 슈리역에서 걸어서 15분
        2일차
        12:00 오키나와 소바 점심 | 장소 : 슈리 소바
        ```
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days.map(\.dayNumber) == [1, 2])
        #expect(days.flatMap(\.items).map(\.title) == ["슈리성 관람", "오키나와 소바 점심"])
        #expect(days.flatMap(\.items).map(\.location) == ["슈리성 공원", "슈리 소바"])
    }

    /// 英語のお願いの文（4.1）で頼んだ形の返事も、場所まで読めること
    @Test func englishReplyIsReadable() {
        let text = ItineraryPrompt(destination: "Okinawa", dates: [date(12, 2), date(12, 3)]).englishText
        #expect(text.hasPrefix("Please plan a 2-day trip to Okinawa."))
        #expect(text.contains("Day 1 (12/2)"))
        let reply = """
        Here you go!
        ```
        Day 1 (12/2)
        09:00 Visit Shuri Castle | Place: Shuri Castle Park | 15 min walk from Shuri Station
        12:00 Okinawa soba lunch | location: Shuri Soba
        ```
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days.count == 1)
        #expect(days[0].dayNumber == 1)
        #expect(days[0].items.map(\.title) == ["Visit Shuri Castle", "Okinawa soba lunch"])
        #expect(days[0].items.map(\.location) == ["Shuri Castle Park", "Shuri Soba"])
        #expect(days[0].items[0].notes == "15 min walk from Shuri Station")
    }

    @Test func serviceURLsCarryThePrompt() {
        let url = AIService.chatGPT.url(prompt: "沖縄 2泊3日")
        #expect(url?.host == "chatgpt.com")
        let items = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems
        #expect(items?.first { $0.name == "q" }?.value == "沖縄 2泊3日")
        #expect(AIService.claude.url(prompt: "x")?.absoluteString == "https://claude.ai/new?q=x")
    }

    @Test("営業時間と入場料もお願いし、返事のメモに「8:30〜18:00」のような時刻があっても名前で切らない（4.2）")
    func hoursAndFeesInNotes() {
        let reply = """
        Day 1（12/2）
        09:00 首里城を見学｜場所：首里城公園｜8:30〜18:00・入場料400円・ゆいレール首里駅から歩いて15分
        12:00 Okinawa soba lunch | Place: Shuri Soba | 11:00–15:00 · about ¥900
        """
        let days = ItineraryTextParser.parse(reply)
        #expect(days[0].items.map(\.title) == ["首里城を見学", "Okinawa soba lunch"])
        #expect(days[0].items[0].notes == "8:30〜18:00・入場料400円・ゆいレール首里駅から歩いて15分")
        #expect(days[0].items[1].notes == "11:00〜15:00 · about ¥900")
        #expect(days[0].items.map(\.location) == ["首里城公園", "Shuri Soba"])
    }
}
