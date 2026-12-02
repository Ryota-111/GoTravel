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
        lines.append("・もう決まっている予定は書かない")
        lines.append("")
        lines.append("例：")
        lines.append(Self.header(day: 1, date: dates.first))
        lines.append("09:00 首里城を見学｜場所：首里城公園｜ゆいレール首里駅から歩いて15分")
        lines.append("12:00 沖縄そばのランチ｜場所：首里そば｜人気店なので早めに")
        return lines.joined(separator: "\n")
    }

    // MARK: - 書き方

    private static func lengthText(_ days: Int) -> String {
        days <= 1 ? "日帰り" : "\(days - 1)泊\(days)日"
    }

    private static func header(day: Int, date: Date?) -> String {
        guard let date else { return "Day \(day)" }
        return "Day \(day)（\(slashDate(date))）"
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
