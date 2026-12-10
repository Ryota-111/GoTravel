import Foundation

/// 「AI と一緒に作る」で、ChatGPT や Claude に貼ってもらうお願いの文（4.0）。
///
/// Travory は AI のサービスとつながず、お願いの文を作ってコピーするだけにする（旅行の中身を外に送らないため。
/// 送るかどうかは、ユーザーが文を見てから決める）。
/// 返事は「旅程の文章から取り込む」（`ItineraryTextParser`）がそのまま読める形で書いてもらう：
///
/// ```
/// Day 1（12/2）
/// 09:00 首里城を見学｜場所：首里城公園｜ゆいレール首里駅から歩いて15分
/// ```
struct ItineraryPrompt: Equatable {

    /// 一緒に行く人
    enum Party: String, CaseIterable, Identifiable {
        case solo = "ひとり"
        case couple = "ふたり"
        case friends = "友だち"
        case family = "家族"
        case kids = "子ども連れ"
        var id: String { rawValue }
    }

    /// 1日の詰め込み具合
    enum Pace: String, CaseIterable, Identifiable {
        case relaxed = "のんびり"
        case normal = "ふつう"
        case packed = "たくさん回る"
        var id: String { rawValue }
    }

    /// したいこと（いくつでも選べる）
    static let interestChoices = ["食べ歩き", "観光地", "自然・景色", "買い物", "温泉", "体験", "カフェ", "夜景", "写真映え", "雨でも楽しめる"]

    var destination: String
    /// 旅行の日（1日目から）
    var dates: [Date]
    var party: Party? = nil
    var pace: Pace = .normal
    var interests: [String] = []
    /// 自由に書くお願い（「首里城は必ず」「車は使わない」など）
    var request: String = ""
    /// もう入っている予定（日ごと。時刻と名前だけ）。入れるかはユーザーが選ぶ
    var existing: [[ExistingItem]] = []

    struct ExistingItem: Equatable {
        var time: String
        var title: String
    }

    /// 日数（1日目から何日まで）
    var dayCount: Int { max(dates.count, 1) }

    // MARK: - 旅行計画から

    /// 旅行計画の行き先・日付と、（選んだときは）もう入っている予定から作る
    init(plan: TravelPlan, includesExisting: Bool) {
        destination = plan.destination.trimmingCharacters(in: .whitespacesAndNewlines)
        dates = (1...max(plan.dayCount, 1)).map { plan.date(forDay: $0) }
        guard includesExisting else { return }
        existing = (1...max(plan.dayCount, 1)).map { day in
            let items = plan.daySchedules.first { $0.dayNumber == day }?.scheduleItems ?? []
            return items.sorted { $0.time < $1.time }.map { item in
                ExistingItem(time: Self.timeText(item.time, zone: ScheduleClock.timeZone(identifier: item.timeZoneIdentifier)),
                             title: item.title)
            }
        }
    }

    init(destination: String, dates: [Date]) {
        self.destination = destination
        self.dates = dates
    }

    // MARK: - お願いの文

    var text: String {
        if AppLanguage.isKorean { return koreanText }
        return AppLanguage.isEnglish ? englishText : japaneseText
    }

    /// 韓国語で開いているときのお願いの文（4.2）。返事の形は日本語・英語と同じで、「｜場所：」だけ「| 장소:」にする
    var koreanText: String {
        var lines: [String] = []
        let place = destination.isEmpty ? "여행지" : destination
        let length = dayCount <= 1 ? "당일치기" : "\(dayCount - 1)박 \(dayCount)일"
        lines.append("\(place) \(length) 여행 일정을 짜 주세요.")
        lines.append("")
        lines.append("[조건]")
        if let first = dates.first {
            lines.append("- 날짜: \(Self.koreanDay(first)) ~ \(Self.koreanDay(dates.last ?? first)) (\(dayCount)일간)")
        }
        if let party { lines.append("- 함께 가는 사람: \(party.rawValue.localizedForDisplay)") }
        lines.append("- 페이스: \(pace.rawValue.localizedForDisplay)")
        if !interests.isEmpty { lines.append("- 하고 싶은 것: \(interests.map(\.localizedForDisplay).joined(separator: ", "))") }
        let wish = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !wish.isEmpty { lines.append("- 요청 사항: \(wish)") }

        if existing.contains(where: { !$0.isEmpty }) {
            lines.append("")
            lines.append("[이미 정해진 일정] (이 시간은 비워 두고, 앞뒤로 일정을 넣어 주세요)")
            for (index, items) in existing.enumerated() where !items.isEmpty {
                lines.append(Self.header(day: index + 1, date: dates.indices.contains(index) ? dates[index] : nil, english: true))
                for item in items { lines.append("\(item.time) \(item.title)") }
            }
        }

        lines.append("")
        lines.append("[답변 방법]")
        lines.append("평소처럼 대화하듯이, 추천하는 이유와 주의할 점, 고민되는 부분에 대한 질문 등을 써 주세요.")
        lines.append("그다음, 여행 앱 Travory에 가져올 수 있도록 답변 마지막에 전체 일정을 ```로 감싼 코드 블록으로 정리해 주세요.")
        lines.append("앞으로 제가 수정을 부탁할 때도 매번, 수정한 전체 일정을 같은 형식의 코드 블록으로 마지막에 써 주세요.")
        lines.append("")
        lines.append("코드 블록 안에 쓰는 방법:")
        lines.append("- 날짜 제목은 \"Day 1 (12/2)\" 형식으로 한 줄에 쓴다")
        lines.append("- 일정은 한 줄에 하나. 줄 맨 앞에 \"09:00\"처럼 시작 시각(24시간제)만 쓰고, 그 뒤에 일정 이름")
        lines.append("- 가는 곳이 있는 일정은 이름 뒤에 \"| 장소:\"와 지도에서 찾을 수 있는 정식 시설명이나 가게 이름을 쓴다")
        lines.append("- 설명이나 이동 방법은 그 뒤에 \"|\"로 구분해 같은 줄에 짧게 쓴다")
        lines.append("- 관광지나 가게 일정은 설명에 영업시간과 입장료·요금의 기준도 쓴다(아는 범위에서)")
        lines.append("- 이미 정해진 일정은 쓰지 않는다")
        lines.append("")
        lines.append("예:")
        lines.append(Self.header(day: 1, date: dates.first, english: true))
        lines.append("09:00 슈리성 관람 | 장소: 슈리성 공원 | 8:30~18:00 · 입장료 400엔 · 유이레일 슈리역에서 걸어서 15분")
        lines.append("12:00 오키나와 소바 점심 | 장소: 슈리 소바 | 인기 가게라서 일찍 가기")
        return lines.joined(separator: "\n")
    }

    /// 英語で開いているときのお願いの文（4.1）。返事の形は日本語と同じで、「｜場所：」だけ「| Place:」にする
    /// （取り込みはどちらも読める。`ItineraryTextParser.placeName`）
    var englishText: String {
        var lines: [String] = []
        let place = destination.isEmpty ? "my destination" : destination
        let length = dayCount <= 1 ? "a day trip" : "a \(dayCount)-day trip"
        lines.append("Please plan \(length) to \(place).")
        lines.append("")
        lines.append("[Conditions]")
        if let first = dates.first {
            lines.append("- Dates: \(Self.englishDay(first)) to \(Self.englishDay(dates.last ?? first)) (\(dayCount) days)")
        }
        if let party { lines.append("- Traveling with: \(party.rawValue.localizedForDisplay)") }
        lines.append("- Pace: \(pace.rawValue.localizedForDisplay)")
        if !interests.isEmpty { lines.append("- Interests: \(interests.map(\.localizedForDisplay).joined(separator: ", "))") }
        let wish = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !wish.isEmpty { lines.append("- Requests: \(wish)") }

        if existing.contains(where: { !$0.isEmpty }) {
            lines.append("")
            lines.append("[Plans already decided] (keep these times free and plan around them)")
            for (index, items) in existing.enumerated() where !items.isEmpty {
                lines.append(Self.header(day: index + 1, date: dates.indices.contains(index) ? dates[index] : nil, english: true))
                for item in items { lines.append("\(item.time) \(item.title)") }
            }
        }

        lines.append("")
        lines.append("[How to reply]")
        lines.append("Reply in a normal conversational way: why you recommend things, what to watch out for, and any questions you have.")
        lines.append("Then, so I can import it into the travel app Travory, put the whole itinerary at the end of your reply in a code block wrapped in ```.")
        lines.append("Whenever I ask for changes, always end with the whole updated itinerary in the same kind of code block.")
        lines.append("")
        lines.append("Inside the code block:")
        lines.append("- Write each day heading on its own line, like \"Day 1 (12/2)\"")
        lines.append("- One plan per line. Start the line with the start time only (24-hour, like \"09:00\"), then the name of the plan")
        lines.append("- If a plan has a place to go, add \"| Place:\" after the name, with the official name of the place or restaurant as it appears on a map")
        lines.append("- Put a short description or how to get there after another \"|\" on the same line")
        lines.append("- For sights and shops, include the opening hours and the admission fee or typical price in the description (as far as you know)")
        lines.append("- Don't include the plans that are already decided")
        lines.append("")
        lines.append("Example:")
        lines.append(Self.header(day: 1, date: dates.first, english: true))
        lines.append("09:00 Visit Shuri Castle | Place: Shuri Castle Park | 8:30–18:00 · Admission ¥400 · 15 min walk from Shuri Station")
        lines.append("12:00 Okinawa soba lunch | Place: Shuri Soba | Popular, so go early")
        return lines.joined(separator: "\n")
    }

    private var japaneseText: String {
        var lines: [String] = []
        let place = destination.isEmpty ? "旅行先" : destination
        lines.append("\(place)への\(Self.lengthText(dayCount))の旅行の日程を考えてください。")
        lines.append("")
        lines.append("【条件】")
        if let first = dates.first {
            lines.append("・日にち：\(Self.dayText(first))〜\(Self.dayText(dates.last ?? first))（\(dayCount)日間）")
        }
        if let party { lines.append("・一緒に行く人：\(party.rawValue)") }
        lines.append("・ペース：\(pace.rawValue)")
        if !interests.isEmpty { lines.append("・したいこと：\(interests.joined(separator: "、"))") }
        let wish = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !wish.isEmpty { lines.append("・お願い：\(wish)") }

        if existing.contains(where: { !$0.isEmpty }) {
            lines.append("")
            lines.append("【もう決まっている予定】（この時間はあけて、前後に組み込んでください）")
            for (index, items) in existing.enumerated() where !items.isEmpty {
                lines.append(Self.header(day: index + 1, date: dates.indices.contains(index) ? dates[index] : nil))
                for item in items { lines.append("\(item.time) \(item.title)") }
            }
        }

        lines.append("")
        lines.append("【返事の書き方】")
        lines.append("ふだんどおりの会話の文で、おすすめの理由や気をつけること、迷ったところの質問などを書いてください。")
        lines.append("そのうえで、旅行アプリ Travory に取り込めるように、返事の最後に旅程の全体を ``` で囲んだコードブロックにまとめてください。")
        lines.append("このあと私が直しを頼んだときも、毎回、直したあとの旅程の全体を同じ形のコードブロックで最後に書いてください。")
        lines.append("")
        lines.append("コードブロックの中の書き方：")
        lines.append("・日の見出しは「Day 1（12/2）」の形で、1行に書く")
        lines.append("・予定は1行に1つ。行の頭に「09:00」のように始まりの時刻（24時間）だけを書き、そのあとに予定の名前")
        lines.append("・行き先がある予定は、名前のあとに「｜場所：」と、地図で探せる正式な施設名やお店の名前を書く")
        lines.append("・説明や移動のしかたは、そのあとに「｜」で区切って同じ行に短く書く")
        lines.append("・観光地やお店の予定は、説明に営業時間と入場料・料金の目安も書く（分かる範囲で）")
        lines.append("・もう決まっている予定は書かない")
        lines.append("")
        lines.append("例：")
        lines.append(Self.header(day: 1, date: dates.first))
        lines.append("09:00 首里城を見学｜場所：首里城公園｜8:30〜18:00・入場料400円・ゆいレール首里駅から歩いて15分")
        lines.append("12:00 沖縄そばのランチ｜場所：首里そば｜人気店なので早めに")
        return lines.joined(separator: "\n")
    }

    // MARK: - 書き方

    private static func lengthText(_ days: Int) -> String {
        days <= 1 ? "日帰り" : "\(days - 1)泊\(days)日"
    }

    private static func header(day: Int, date: Date?, english: Bool = false) -> String {
        guard let date else { return "Day \(day)" }
        return english ? "Day \(day) (\(slashDate(date)))" : "Day \(day)（\(slashDate(date))）"
    }

    private static func englishDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEE, MMM d"
        return formatter.string(from: date)
    }

    private static func koreanDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일(E)"
        return formatter.string(from: date)
    }

    private static func slashDate(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 1)/\(parts.day ?? 1)"
    }

    private static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "M月d日(E)"
        return formatter.string(from: date)
    }

    private static func timeText(_ date: Date, zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.timeZone = zone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
