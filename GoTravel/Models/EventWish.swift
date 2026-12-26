import Foundation

/// 行きたいイベント（4.5、ご要望から）。
///
/// 「行く日は決めていないけれど、行けたら行きたい」展示・フェス・期間限定のお店などを、いつまでやっているかと一緒に控える。
/// 行く日が決まったら予定にする（`draftPlan`）。日付の決まっている予定（`Plan`）とは分ける。
/// 予定に混ぜると、行くと決めていないものがカレンダーや通知に出てしまうため
struct EventWish: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    /// 始まる日。決まっていない・分からなければ nil
    var startDate: Date?
    /// 終わる日。1日だけのものは始まる日と同じ
    var endDate: Date?
    /// 場所の名前（地図で選ばず、打っただけでもよい）
    var placeName: String = ""
    /// 地図で選んだ場所。予定にするとき、行き先にそのまま入る
    var place: PlannedPlace?
    var linkURL: String = ""
    var memo: String = ""
    var createdAt = Date()
    /// 予定にしたとき、その予定の id
    var planId: String?
    /// 終わりが近づいたら知らせるか。nil なら知らせる
    /// （**あとから項目を足すときは、必ず無くても読める形にする**。前の版で入れたものが読めなくなるため）
    var notifiesBeforeEnd: Bool?

    // MARK: いまの様子

    enum Status: Equatable {
        /// 期間が決まっていない
        case undated
        /// まだ始まっていない（あと何日で始まるか）
        case upcoming(days: Int)
        /// やっている（あと何日で終わるか。0 なら今日まで）
        case open(daysLeft: Int)
        case ended
    }

    func status(now: Date = Date(), calendar: Calendar = .current) -> Status {
        guard let last = endDate ?? startDate else { return .undated }
        func days(to date: Date) -> Int { calendar.dayDifference(from: now, to: date) }
        if days(to: last) < 0 { return .ended }
        if let startDate, days(to: startDate) > 0 { return .upcoming(days: days(to: startDate)) }
        return .open(daysLeft: days(to: last))
    }

    /// 終わりが近いか（1週間以内）。色を変えて知らせる
    func isClosingSoon(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if case .open(let days) = status(now: now, calendar: calendar) { return days <= 7 }
        return false
    }

    /// 片付いたもの（終わった・予定にした）。一覧の下にまとめる
    func isDone(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        planId != nil || status(now: now, calendar: calendar) == .ended
    }

    /// 並べる順：終わりが近いものから。期間の決まっていないものは、そのあとに新しい順
    static func sorted(_ events: [EventWish]) -> [EventWish] {
        events.sorted { lhs, rhs in
            switch (lhs.endDate ?? lhs.startDate, rhs.endDate ?? rhs.startDate) {
            case let (l?, r?): return l == r ? lhs.createdAt < rhs.createdAt : l < r
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.createdAt > rhs.createdAt
            }
        }
    }

    // MARK: 文字

    /// 「12/20(日)〜1/11(月)」。1日だけなら「12/20(日)」、無ければ nil
    var periodText: String? {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M/d(E)", template: "MMMdE")
        switch (startDate, endDate) {
        case let (start?, end?):
            return Calendar.current.isDate(start, inSameDayAs: end)
                ? formatter.string(from: start) : "\(formatter.string(from: start))〜\(formatter.string(from: end))"
        case let (start?, nil): return "\(formatter.string(from: start))〜"
        case let (nil, end?): return "〜\(formatter.string(from: end))"
        case (nil, nil): return nil
        }
    }

    // MARK: お知らせ

    struct Notice: Equatable {
        var id: String
        var title: String
        var body: String
        var date: Date
    }

    static let noticePrefix = "eventWish_"

    /// 終わる日の1週間前の朝10時と、前日の18時に知らせる（旅行のお知らせと同じ時刻）。
    /// 1日だけのものは、その日の1週間前と前日。まだ始まっていないうちに「あと1週間で終わります」とは言わない。
    /// 予定にしたものは、予定のほうで知らせるので何も出さない
    func notices(now: Date = Date(), calendar: Calendar = .current) -> [Notice] {
        guard notifiesBeforeEnd != false, planId == nil, let last = endDate ?? startDate else { return [] }
        let lastDay = calendar.startOfDay(for: last)
        let firstDay = startDate.map { calendar.startOfDay(for: $0) }
        let isSingleDay = endDate == nil || firstDay == lastDay
        func at(daysBefore days: Int, hour: Int) -> Date? {
            guard let day = calendar.date(byAdding: .day, value: -days, to: lastDay),
                  let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), date > now else { return nil }
            if !isSingleDay, let firstDay, date < firstDay { return nil }
            return date
        }
        var result: [Notice] = []
        if let date = at(daysBefore: 7, hour: 10) {
            result.append(Notice(id: "\(Self.noticePrefix)\(id)_week",
                                 title: isSingleDay ? String(localized: "行きたいイベントが1週間後です") : String(localized: "行きたいイベントがあと1週間で終わります"),
                                 body: isSingleDay ? String(localized: "「\(title)」は\(Self.dayText(last))です。行くなら、予定にしておきましょう。")
                                     : String(localized: "「\(title)」は\(Self.dayText(last))までです。行く日を決めて、予定にしませんか？"),
                                 date: date))
        }
        if let date = at(daysBefore: 1, hour: 18) {
            result.append(Notice(id: "\(Self.noticePrefix)\(id)_day",
                                 title: isSingleDay ? String(localized: "行きたいイベントは明日です") : String(localized: "行きたいイベントは明日までです"),
                                 body: isSingleDay ? String(localized: "「\(title)」は明日です。") : String(localized: "「\(title)」は明日で終わります。"),
                                 date: date))
        }
        return result
    }

    private static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M/d(E)", template: "MMMdE")
        return formatter.string(from: date)
    }

    // MARK: 予定にする

    /// 予定を作る画面に渡す下書き。日付は、やっている期間のうちいちばん早い日から選び始める
    func draftPlan(now: Date = Date(), calendar: Calendar = .current) -> Plan {
        let today = calendar.startOfDay(for: now)
        let day = max(startDate.map { calendar.startOfDay(for: $0) } ?? today, today)
        var notes: [String] = []
        // 地図で選んでいない場所は、行き先に入れられないので説明に書く
        if place == nil, !placeName.isEmpty { notes.append(String(localized: "場所：\(placeName)")) }
        if let periodText { notes.append(String(localized: "期間：\(periodText)")) }
        if !memo.isEmpty { notes.append(memo) }
        return Plan(title: title, startDate: day, endDate: day, places: place.map { [$0] } ?? [], planType: .outing,
                    description: notes.isEmpty ? nil : notes.joined(separator: "\n"),
                    linkURL: linkURL.isEmpty ? nil : linkURL)
    }
}
