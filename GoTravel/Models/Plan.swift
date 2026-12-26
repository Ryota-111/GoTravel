import Foundation
import SwiftUI

// MARK: - Plan Type
enum PlanType: String, Codable, CaseIterable {
    case outing
    case daily
    /// 記念日。時刻も場所も持たず、毎年めぐってくる日付そのもの。
    /// 「あと◯日」「何回目か」が主役で、何をするかは持たない
    case anniversary

    var displayName: String {
        switch self {
        case .outing:      return String(localized: "おでかけ")
        // 4.4 で「日常」から「予定」にした。ほかのカレンダーのように日時を決めて入れるふつうの予定で、
        // 「日常」だと普段の暮らしのことだけに見えて紛らわしかった。
        // 「予定」は画面の見出しなどで「Plans」と訳している言葉と同じなので、別のキーで訳を持つ
        case .daily:       return String(localized: "planType.daily", defaultValue: "予定")
        case .anniversary: return String(localized: "記念日")
        }
    }

    var icon: String {
        switch self {
        case .outing:      return "figure.walk"
        case .daily:       return "clock.fill"
        case .anniversary: return "heart.fill"
        }
    }

    /// 選ぶとこの先で何を聞かれるか。
    ///
    /// 3つの違いが分からないという声への答えがこれ。
    /// **違いは名前ではなく入力項目そのもの**なので、選んだ結果を先に見せる。
    /// 説明を別の場所に置くと読まれないため、選択の真下に出す
    var inputSummary: String {
        switch self {
        case .outing:      return String(localized: "日程と、行きたい場所を登録します")
        case .daily:       return String(localized: "日付・時刻と、繰り返しを登録します")
        case .anniversary: return String(localized: "日付だけ。毎年くり返して、あと何日かを数えます")
        }
    }

    /// 名前欄に薄く出す例。何を入れる箱なのかは、説明文より例のほうが早い
    var titlePlaceholder: String {
        switch self {
        case .outing:      return String(localized: "鎌倉さんぽ")
        case .daily:       return String(localized: "ジム")
        case .anniversary: return String(localized: "結婚記念日")
        }
    }
}

// MARK: - Recurrence

/// 繰り返し。旅行計画には絶対に無い概念で、日常の用事と記念日にだけある。
///
/// 「完了にすると次回分を作る」方式にしている。
/// 未来の分をあらかじめ大量に作ると、1件直したいだけのときに
/// どれを直せばいいのか分からなくなるため
struct PlanRecurrence: Hashable, Codable, RawRepresentable {
    /// 何ごとに繰り返すか（4.4 で毎日・平日と、2週ごとのような間隔を足した）
    enum Unit: String, CaseIterable {
        case day, weekday, week, month, year
    }

    /// nil は繰り返さない
    let unit: Unit?
    /// 何日・何週・何か月・何年ごとか（平日は1だけ）
    let interval: Int
    /// 本当は何日か（31日・30日・29日）。短い月に合わせて早めた回だけが持つ（4.4.1）。
    ///
    /// 次の回は前の回の日付から決めるので、これが無いと 1/31 → 2/28 → 3/28 と、短い月のあとずっとずれたままになる
    /// （2/29 の毎年は、うるう年でも 2/28 のままになる）。同じ繰り返しかどうかの比較には使わない
    let anchorDay: Int?

    init(unit: Unit?, interval: Int = 1, anchorDay: Int? = nil) {
        self.unit = unit
        self.anchorDay = (unit == .month || unit == .year) ? anchorDay.flatMap { (29...31).contains($0) ? $0 : nil } : nil
        self.interval = (unit == nil || unit == .weekday) ? 1 : max(1, min(interval, 99))
    }

    static func == (lhs: PlanRecurrence, rhs: PlanRecurrence) -> Bool {
        lhs.unit == rhs.unit && lhs.interval == rhs.interval
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(unit)
        hasher.combine(interval)
    }

    static let none = PlanRecurrence(unit: nil)
    static let daily = PlanRecurrence(unit: .day)
    static let weekdays = PlanRecurrence(unit: .weekday)
    static let weekly = PlanRecurrence(unit: .week)
    static let monthly = PlanRecurrence(unit: .month)
    static let yearly = PlanRecurrence(unit: .year)

    /// 選べる繰り返し（間隔は別に選ぶ）
    static let choices: [PlanRecurrence] = [.none, .daily, .weekdays, .weekly, .monthly, .yearly]

    /// 同じ種類で間隔だけ変えたもの
    func with(interval: Int) -> PlanRecurrence { PlanRecurrence(unit: unit, interval: interval) }

    /// 間隔を選べるか（繰り返さない・平日は選べない）
    var hasInterval: Bool { unit != nil && unit != .weekday }

    // MARK: 保存する文字
    //
    // 1回ごとの毎週・毎月・毎年は今までと同じ "weekly" などにする（前の版でも読める）。
    // 毎日は "daily"、平日は "weekdays"、間を空けるときは "weekly:2" のように後ろに間隔を付ける。
    // 前の版はこれを知らないので繰り返さない予定として読む（次の回はこの版の端末が作る）
    // 短い月に合わせて早めた回だけ "monthly:1@31" のように本当の日を付ける（4.4.1。4.4 は "monthly" として読む）

    var rawValue: String {
        guard let unit else { return "none" }
        let base: String
        switch unit {
        case .day: base = "daily"
        case .weekday: base = "weekdays"
        case .week: base = "weekly"
        case .month: base = "monthly"
        case .year: base = "yearly"
        }
        if let anchorDay { return "\(base):\(interval)@\(anchorDay)" }
        return interval == 1 ? base : "\(base):\(interval)"
    }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: ":", maxSplits: 1).map(String.init)
        let details = parts.count == 2 ? parts[1].split(separator: "@", maxSplits: 1).map(String.init) : []
        let interval = details.first.flatMap(Int.init) ?? 1
        let anchorDay = details.count == 2 ? Int(details[1]) : nil
        switch parts.first ?? "" {
        case "none", "": self = .none
        case "daily": self.init(unit: .day, interval: interval)
        case "weekdays": self = .weekdays
        case "weekly": self.init(unit: .week, interval: interval)
        case "monthly": self.init(unit: .month, interval: interval, anchorDay: anchorDay)
        case "yearly": self.init(unit: .year, interval: interval, anchorDay: anchorDay)
        default: return nil
        }
    }

    /// 知らない値（もっと新しい版で足した繰り返し）は、繰り返さない予定として読む
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = PlanRecurrence(rawValue: value) ?? .none
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// 名前。「毎日」などは文の中で使う訳（小文字の every day など）が別にあるので、ボタン用に別のキーで訳を持つ
    var displayName: String {
        guard let unit else { return String(localized: "なし") }
        switch unit {
        case .day: return interval == 1 ? String(localized: "recurrence.daily", defaultValue: "毎日")
            : String(localized: "recurrence.everyDays", defaultValue: "\(interval)日ごと")
        case .weekday: return String(localized: "recurrence.weekdays", defaultValue: "平日")
        case .week: return interval == 1 ? String(localized: "recurrence.weekly", defaultValue: "毎週")
            : String(localized: "recurrence.everyWeeks", defaultValue: "\(interval)週ごと")
        case .month: return interval == 1 ? String(localized: "recurrence.monthly", defaultValue: "毎月")
            : String(localized: "recurrence.everyMonths", defaultValue: "\(interval)か月ごと")
        case .year: return interval == 1 ? String(localized: "recurrence.yearly", defaultValue: "毎年")
            : String(localized: "recurrence.everyYears", defaultValue: "\(interval)年ごと")
        }
    }

    /// 次回の日付。同じ曜日・同じ日を保つよう、カレンダー計算に任せる
    func nextDate(after date: Date) -> Date? {
        nextDate(after: date, calendar: .current)
    }

    func nextDate(after date: Date, calendar: Calendar) -> Date? {
        guard let unit else { return nil }
        switch unit {
        case .day: return calendar.date(byAdding: .day, value: interval, to: date)
        case .weekday:
            // 土日をとばした次の日
            var next = calendar.date(byAdding: .day, value: 1, to: date)
            while let day = next, calendar.isDateInWeekend(day) {
                next = calendar.date(byAdding: .day, value: 1, to: day)
            }
            return next
        case .week: return calendar.date(byAdding: .weekOfYear, value: interval, to: date)
        case .month: return anchored(calendar.date(byAdding: .month, value: interval, to: date), from: date, calendar: calendar)
        case .year: return anchored(calendar.date(byAdding: .year, value: interval, to: date), from: date, calendar: calendar)
        }
    }

    /// 次の回の日付と、次の回が持つ繰り返し。短い月に合わせて早めたら、本当の日を次の回に覚えさせる（4.4.1）
    func next(after date: Date, calendar: Calendar = .current) -> (date: Date, recurrence: PlanRecurrence)? {
        guard let next = nextDate(after: date, calendar: calendar) else { return nil }
        let wanted = intendedDay(of: date, calendar: calendar)
        let isShortened = calendar.component(.day, from: next) < wanted
        return (next, PlanRecurrence(unit: unit, interval: interval, anchorDay: isShortened ? wanted : nil))
    }

    /// この回の、本当の日。覚えている日を使うのは、日付が月の最後の日のままのときだけ
    /// （早めた回の日付を自分で別の日に直したら、その日で続ける）
    private func intendedDay(of date: Date, calendar: Calendar) -> Int {
        let day = calendar.component(.day, from: date)
        guard let anchorDay, anchorDay > day,
              let days = calendar.range(of: .day, in: .month, for: date), day == days.upperBound - 1 else { return day }
        return anchorDay
    }

    /// 早めた回の次は、その月にあれば本当の日に戻す
    private func anchored(_ next: Date?, from date: Date, calendar: Calendar) -> Date? {
        guard let next, let days = calendar.range(of: .day, in: .month, for: next) else { return next }
        let day = min(intendedDay(of: date, calendar: calendar), days.upperBound - 1)
        return calendar.date(byAdding: .day, value: day - calendar.component(.day, from: next), to: next)
    }
}

struct Plan: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var startDate: Date
    var endDate: Date
    var places: [PlannedPlace]
    var cardColor: Color?
    var localImageFileName: String?
    var userId: String?
    var createdAt: Date
    var planType: PlanType = .outing
    var time: Date?
    /// 終わりの時刻。日常の用事だけが持つ任意の値。
    /// 日付は `startDate` 側が持つので、ここで見るのは時分だけ
    var endTime: Date?
    var description: String?
    var linkURL: String?
    var scheduleItems: [PlanScheduleItem] = [] // スケジュール項目（おでかけプラン用）
    /// 済んだかどうか。用事は「終わったか」が意味を持つ
    var isCompleted: Bool = false
    /// 付いているタグ（`PlanTag.id`）。予定の分類はこれが本命で、
    /// 一覧の絞り込みも、色による見分けもタグが受け持つ。
    ///
    /// 名前ではなくIDを持つのは、後からタグの名前や色を変えても
    /// 付けた予定を全部書き換えずに済むようにするため。
    /// **先頭が代表タグ**で、一覧のカードにはこれが出る
    var tagIDs: [String] = []
    var recurrence: PlanRecurrence = .none
    /// 鳴らす通知。**nil は「まだ設定していない」**で、種別ごとの既定が使われる。
    /// 空配列は「通知しない」。この2つを分けないと、
    /// 設定を足す前からある予定の通知を勝手に止めてしまう
    var reminders: [PlanReminder]?

    // MARK: カテゴリ（カレンダー）（3.0。`PlanCategory`）
    //
    // 予定はどれか1つのカテゴリに入る。共有したカテゴリの予定は、メンバー全員で見て書ける。
    // 通知・済みの印・写真は各自のもの

    /// 入っているカテゴリ。nil は「自分用」
    var categoryId: String?
    var lastEditedBy: String?
    /// 最後に中身を書き換えた日時。共有の突き合わせで、どちらが新しいかに使う
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, startDate, endDate, places, cardColorHex, localImageFileName, userId, createdAt
        case planType, time, endTime, description, linkURL, scheduleItems, isCompleted, tagIDs, recurrence
        case reminders
        case categoryId, lastEditedBy, updatedAt
    }

    var cardColorHex: String? {
        guard let color = cardColor else { return nil }
        let uiColor = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r*255), Int(g*255), Int(b*255))
    }

    init(id: String = UUID().uuidString,
         title: String,
         startDate: Date,
         endDate: Date,
         places: [PlannedPlace],
         cardColor: Color? = nil,
         localImageFileName: String? = nil,
         userId: String? = nil,
         createdAt: Date = Date(),
         planType: PlanType = .outing,
         time: Date? = nil,
         endTime: Date? = nil,
         description: String? = nil,
         linkURL: String? = nil,
         scheduleItems: [PlanScheduleItem] = [],
         isCompleted: Bool = false,
         tagIDs: [String] = [],
         recurrence: PlanRecurrence = .none,
         reminders: [PlanReminder]? = nil) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.places = places
        self.cardColor = cardColor
        self.localImageFileName = localImageFileName
        self.userId = userId
        self.createdAt = createdAt
        self.planType = planType
        self.time = time
        self.endTime = endTime
        self.description = description
        self.linkURL = linkURL
        self.scheduleItems = scheduleItems
        self.isCompleted = isCompleted
        self.tagIDs = tagIDs
        self.recurrence = recurrence
        self.reminders = reminders
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try container.decode(String.self, forKey: .title)
        startDate = try container.decode(Date.self, forKey: .startDate)
        endDate = try container.decode(Date.self, forKey: .endDate)
        places = try container.decode([PlannedPlace].self, forKey: .places)
        localImageFileName = try container.decodeIfPresent(String.self, forKey: .localImageFileName)
        userId = try container.decodeIfPresent(String.self, forKey: .userId)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        planType = try container.decodeIfPresent(PlanType.self, forKey: .planType) ?? .outing
        time = try container.decodeIfPresent(Date.self, forKey: .time)
        endTime = try container.decodeIfPresent(Date.self, forKey: .endTime)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        linkURL = try container.decodeIfPresent(String.self, forKey: .linkURL)
        scheduleItems = try container.decodeIfPresent([PlanScheduleItem].self, forKey: .scheduleItems) ?? []
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        tagIDs = try container.decodeIfPresent([String].self, forKey: .tagIDs) ?? []
        recurrence = try container.decodeIfPresent(PlanRecurrence.self, forKey: .recurrence) ?? .none
        reminders = try container.decodeIfPresent([PlanReminder].self, forKey: .reminders)
        categoryId = try container.decodeIfPresent(String.self, forKey: .categoryId)
        lastEditedBy = try container.decodeIfPresent(String.self, forKey: .lastEditedBy)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        if let hex = try container.decodeIfPresent(String.self, forKey: .cardColorHex) {
            cardColor = Color(hex: hex)
        } else {
            cardColor = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(startDate, forKey: .startDate)
        try container.encode(endDate, forKey: .endDate)
        try container.encode(places, forKey: .places)
        try container.encodeIfPresent(cardColorHex, forKey: .cardColorHex)
        try container.encodeIfPresent(localImageFileName, forKey: .localImageFileName)
        try container.encodeIfPresent(userId, forKey: .userId)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(planType, forKey: .planType)
        try container.encodeIfPresent(time, forKey: .time)
        try container.encodeIfPresent(endTime, forKey: .endTime)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(linkURL, forKey: .linkURL)
        try container.encode(scheduleItems, forKey: .scheduleItems)
        try container.encode(isCompleted, forKey: .isCompleted)
        try container.encode(tagIDs, forKey: .tagIDs)
        try container.encode(recurrence, forKey: .recurrence)
        try container.encodeIfPresent(reminders, forKey: .reminders)
        try container.encodeIfPresent(categoryId, forKey: .categoryId)
        try container.encodeIfPresent(lastEditedBy, forKey: .lastEditedBy)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }
}

extension Color {
    init?(hex: String) {
        let r, g, b: CGFloat
        if hex.hasPrefix("#") {
            let start = hex.index(hex.startIndex, offsetBy: 1)
            let hexColor = String(hex[start...])
            if hexColor.count == 6 {
                let scanner = Scanner(string: hexColor)
                var hexNumber: UInt64 = 0
                if scanner.scanHexInt64(&hexNumber) {
                    r = CGFloat((hexNumber & 0xff0000) >> 16) / 255
                    g = CGFloat((hexNumber & 0x00ff00) >> 8) / 255
                    b = CGFloat(hexNumber & 0x0000ff) / 255
                    self.init(red: r, green: g, blue: b)
                    return
                }
            }
        }
        return nil
    }

    func toHex() -> String? {
        let uiColor = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r*255), Int(g*255), Int(b*255))
    }
}

// MARK: - 時刻の表示

extension Plan {
    /// 「14:00 〜 15:30」。終わりの時刻が無ければ開始だけを返す。
    /// 時刻そのものが無ければ nil（＝終日）
    var timeRangeText: String? {
        guard let time else { return nil }

        let start = DateFormatter.japaneseTime.string(from: time)
        guard let endTime else { return start }

        return start + " 〜 " + DateFormatter.japaneseTime.string(from: endTime)
    }
}

// MARK: - 複数日のスケジュール

extension Plan {
    /// 予定の日数（1始まり）
    var dayCount: Int {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: startDate),
            to: calendar.startOfDay(for: endDate)
        ).day ?? 0
        return max(days + 1, 1)
    }

    /// 前に作った予定を、別の日に作り直す。
    ///
    /// カレンダーの日付を長押しして履歴から選んだときに使う。
    /// 「またジム」「また同じ店」のような繰り返しを、打ち直さずに置けるようにする。
    ///
    /// **日付だけを差し替えて、中身はそのまま持っていく。**
    /// 期間の長さ（2泊3日など）も保つので、おでかけの予定でも形が崩れない。
    ///
    /// 引き継がないものが3つある。
    /// - `id`：別の予定として扱う
    /// - `isCompleted`：前回終えたことは、今回の予定には関係ない
    /// - `localImageFileName`：写真のファイル名を共有すると、
    ///   片方を消したときにもう片方の写真まで消える。**必要なら呼び出し側で複製する**
    func recreated(on newStartDate: Date) -> Plan {
        let calendar = Calendar.current
        let newStart = calendar.startOfDay(for: newStartDate)
        let oldStart = calendar.startOfDay(for: startDate)
        let offsetDays = calendar.dateComponents([.day], from: oldStart, to: newStart).day ?? 0

        /// 元の日付との差だけ、そのままずらす。時刻は元のまま残る
        func shifted(_ date: Date?) -> Date? {
            guard let date else { return nil }
            return calendar.date(byAdding: .day, value: offsetDays, to: date)
        }

        var copy = self
        copy.id = UUID().uuidString
        copy.createdAt = Date()
        copy.isCompleted = false
        copy.localImageFileName = nil

        copy.startDate = shifted(startDate) ?? newStartDate
        copy.endDate = shifted(endDate) ?? newStartDate
        copy.time = shifted(time)
        copy.endTime = shifted(endTime)

        // タイムスケジュールも同じ幅でずらす。
        // 2日目に入れた予定は、新しい2日目に残る
        copy.scheduleItems = scheduleItems.map { item in
            var moved = item
            moved.id = UUID().uuidString
            moved.time = shifted(item.time) ?? item.time
            return moved
        }

        // 場所は座標なので日付に関係なくそのまま使える
        copy.places = places.map { place in
            var moved = place
            moved.id = UUID().uuidString
            return moved
        }

        return copy
    }

    /// 2日以上にまたがるか。日付の選択欄や見出しを出すかの判定に使う
    var isMultiDay: Bool { dayCount > 1 }

    /// スケジュール項目が何日目かを返す（1始まり）。
    /// 日付を指定できなかった頃のデータは期間外の日付を持つため、1日目として扱う
    func dayNumber(for item: PlanScheduleItem) -> Int {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startDate)
        let itemDay = calendar.startOfDay(for: item.time)

        guard itemDay >= start else { return 1 }

        let diff = calendar.dateComponents([.day], from: start, to: itemDay).day ?? 0
        return min(diff + 1, dayCount)
    }

    /// 指定の日番号に対応する日付
    func date(forDay dayNumber: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: dayNumber - 1, to: startDate) ?? startDate
    }
}

// MARK: - Plan Type Color

extension PlanType {
    /// 種別の色。3つとも全テーマで同じ色を使う。
    /// 予定カードの小さなタグや点にだけ出るので、白黒テーマでも色が付いてよい
    func color(_ theme: ThemePreset) -> Color {
        switch self {
        case .outing:      return theme.outingPlanColor
        case .daily:       return theme.dailyPlanColor
        case .anniversary: return theme.anniversaryPlanColor
        }
    }
}
