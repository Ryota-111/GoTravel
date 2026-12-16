import Foundation

/// 「明日15時 歯医者」のような1行から、予定の名前・日付・時刻・繰り返しを読み取る（4.4）。
///
/// アクションボタンやショートカットの「予定を入れる」で使う。端末の中で読むだけで、どこにも送らない。
/// 日本語・英語・韓国語の書き方を、言語の設定に関係なく読む（「tomorrow 3pm」も「내일 오후 3시」も）。
/// 読めなかった部分はそのまま名前に残す
enum PlanTextParser {

    struct Result: Equatable {
        /// 日付と時刻の言葉を除いた名前（空のこともある）
        var title: String
        /// 予定の日（その日の 0:00）
        var day: Date
        /// 始まり。時刻が無ければ nil（時間未定の予定にする）
        var start: Date?
        /// 終わり。「15時〜17時」のように書いたときだけ
        var end: Date?
        var recurrence: PlanRecurrence
        /// 日付を書いたか（書いていなければ今日。時刻が過ぎていれば明日）
        var hasExplicitDay: Bool
    }

    static func parse(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> Result {
        var text = normalize(input)
        let today = calendar.startOfDay(for: now)

        // 1. 繰り返し（「毎週金曜」の金曜は、あとで日付として読む）
        var recurrence = PlanRecurrence.none
        for (pattern, value) in recurrenceRules {
            if take(pattern, from: &text) != nil {
                recurrence = value
                break
            }
        }

        // 2. 時刻（「3-5pm」「3〜5時」は「3pm-5pm」「3時〜5時」にそろえてから）
        text = replace(#"(?<![\d:])(\d{1,2})(\s*(?:-|~|〜|–|to)\s*)(\d{1,2})\s*(am|pm|a\.m\.|p\.m\.|時|시)"#, in: text, with: "$1$4$2$3$4")
        var start: (h: Int, m: Int, marked: Bool)?
        var end: (h: Int, m: Int, marked: Bool)?
        if let match = take(timeRangePattern, from: &text) {
            start = time(from: match, suffix: "a")
            end = time(from: match, suffix: "b")
        } else if let match = take(singleTimePattern, from: &text) {
            start = time(from: match, suffix: "a")
        }
        if start == nil, take(#"(?:\bat\s+)?(?:\bnoon\b|正午|정오)(?:に|에)?"#, from: &text) != nil {
            start = (12, 0, true)
        }
        if let s = start, var e = end, e.h * 60 + e.m <= s.h * 60 + s.m, !e.marked, e.h + 12 < 24 {
            // 「午後3時〜5時」の5時は17時
            e.h += 12
            end = e
        }

        // 3. 日付
        var day: Date?
        for rule in dayRules {
            if let match = take(rule.pattern, from: &text), let found = rule.resolve(match, today, calendar) {
                day = found
                break
            }
        }

        // 4. 名前
        let title = cleanTitle(text)

        var resolvedDay = day ?? today
        var startDate = start.flatMap { calendar.date(bySettingHour: $0.h, minute: $0.m, second: 0, of: resolvedDay) }
        // 日付を書かず、時刻がもう過ぎていれば明日（夜に「7時 ジム」と入れたら翌朝）
        if day == nil, let s = startDate, s < now, let next = calendar.date(byAdding: .day, value: 1, to: resolvedDay) {
            resolvedDay = next
            startDate = calendar.date(byAdding: .day, value: 1, to: s)
        }
        var endDate = end.flatMap { calendar.date(bySettingHour: $0.h, minute: $0.m, second: 0, of: resolvedDay) }
        if let s = startDate, let e = endDate, e <= s { endDate = nil }
        if startDate == nil { endDate = nil }

        return Result(title: title, day: resolvedDay, start: startDate, end: endDate,
                      recurrence: recurrence, hasExplicitDay: day != nil)
    }

    // MARK: - 下ごしらえ

    /// 全角の数字や記号を半角に。カタカナは変えない（fullwidthToHalfwidth は半角カナにしてしまう）
    private static func normalize(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF10...0xFF19, 0xFF01...0xFF0F, 0xFF1A...0xFF20:
                out.unicodeScalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            case 0x3000:
                out += " "
            case 0xFF5E, 0x301C:   // ～ 〜
                out += "〜"
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // パターンは固定なので、作れなければ書き間違い
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    struct Match {
        let result: NSTextCheckingResult
        let text: String
        func group(_ name: String) -> String? {
            let range = result.range(withName: name)
            guard range.location != NSNotFound, let r = Range(range, in: text) else { return nil }
            return String(text[r])
        }
        func int(_ name: String) -> Int? { group(name).flatMap { Int($0) } }
    }

    /// 最初に合ったところを取り出し、名前に残らないよう空白に置きかえる
    private static func take(_ pattern: String, from text: inout String) -> Match? {
        let source = text
        guard let result = regex(pattern).firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
              let range = Range(result.range, in: source) else { return nil }
        text.replaceSubrange(range, with: " ")
        return Match(result: result, text: source)
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        regex(pattern).stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    // MARK: - 繰り返し

    private static let recurrenceRules: [(String, PlanRecurrence)] = [
        (#"毎日|\bdaily\b|\bevery\s*day\b|매일"#, .daily),
        (#"毎?平日|\b(?:every\s+)?weekdays?\b|매?\s*평일"#, .weekdays),
        (#"隔週|\bevery\s+other\s+week\b|\bbiweekly\b|격주"#, .weekly.with(interval: 2)),
        (#"毎週|\bweekly\b|\bevery\s+week\b|\bevery(?=\s+(?:mon|tues|wednes|thurs|fri|satur|sun)day)|매주"#, .weekly),
        (#"毎月|\bmonthly\b|\bevery\s+month\b|매월|매달"#, .monthly),
        (#"毎年|\byearly\b|\bannually\b|\bevery\s+year\b|매년"#, .yearly),
    ]

    // MARK: - 時刻

    /// 時刻1つ。`a` を付けた名前で取る（範囲のときは `b` も）
    private static func timePattern(_ s: String) -> String {
        let marker = "午前|午後|朝|昼|夕方|夜|深夜|오전|오후|아침|낮|점심|저녁|밤|새벽"
        let ap = #"am|pm|a\.m\.|p\.m\."#
        return #"(?:(?<pre\#(s)>\#(marker))\s*)?"#
            + #"(?:(?<h1\#(s)>\d{1,2}):(?<m1\#(s)>\d{2})|(?<h2\#(s)>\d{1,2})\s*(?:時(?!間)|시(?!간))(?:\s*(?<m2\#(s)>\d{1,2})\s*(?:分|분)|\s*(?<half\#(s)>半|반))?|(?<h3\#(s)>\d{1,2})(?=\s*(?:\#(ap))))"#
            + #"(?:\s*(?<ap\#(s)>\#(ap)))?"#
    }

    private static let sep = #"\s*(?:〜|~|-|–|から|より|부터|\bto\b|\buntil\b|\btill\b)\s*"#
    private static let timeRangePattern = #"(?:\b(?:at|from)\s+)?"# + timePattern("a") + sep + timePattern("b") + #"(?:まで|까지)?(?:に|에)?"#
    private static let singleTimePattern = #"(?:\b(?:at|from)\s+)?"# + timePattern("a") + #"(?:から|より|부터|に|에)?"#

    private static func time(from match: Match, suffix s: String) -> (h: Int, m: Int, marked: Bool)? {
        guard var hour = match.int("h1\(s)") ?? match.int("h2\(s)") ?? match.int("h3\(s)") else { return nil }
        var minute = match.int("m1\(s)") ?? match.int("m2\(s)") ?? 0
        if match.group("half\(s)") != nil { minute = 30 }
        let pre = match.group("pre\(s)") ?? ""
        let ap = (match.group("ap\(s)") ?? "").lowercased().replacingOccurrences(of: ".", with: "")
        guard hour <= 24, minute < 60 else { return nil }

        let afternoon = ["午後", "夕方", "夜", "오후", "저녁", "밤"].contains(pre) || ap == "pm"
        let morning = ["午前", "朝", "深夜", "오전", "아침", "새벽"].contains(pre) || ap == "am"
        let midday = ["昼", "낮", "점심"].contains(pre)
        if afternoon {
            if hour < 12 { hour += 12 }
        } else if morning {
            if hour == 12 { hour = 0 }
        } else if midday {
            if hour < 6 { hour += 12 }
        } else if (1...6).contains(hour) {
            // 午前か午後かを書いていない「3時」は、ふだんの予定ならほとんど午後
            hour += 12
        }
        if hour == 24 { hour = 0 }
        return (hour, minute, afternoon || morning || midday || hour >= 13)
    }

    // MARK: - 日付

    private struct DayRule {
        let pattern: String
        let resolve: (Match, Date, Calendar) -> Date?
    }

    private static func offset(_ days: Int) -> (Match, Date, Calendar) -> Date? {
        { _, today, calendar in calendar.date(byAdding: .day, value: days, to: today) }
    }

    private static let weekdaysJa = ["日": 1, "月": 2, "火": 3, "水": 4, "木": 5, "金": 6, "土": 7]
    private static let weekdaysKo = ["일": 1, "월": 2, "화": 3, "수": 4, "목": 5, "금": 6, "토": 7]
    private static let weekdaysEn = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7]
    private static let monthsEn = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
                                   "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12]

    private static let after = #"(?:の|に|は|에|의|,)?"#

    private static let dayRules: [DayRule] = [
        DayRule(pattern: #"(?:明後日|あさって|\bthe\s+day\s+after\s+tomorrow\b|\bday\s+after\s+tomorrow\b|모레)"# + after, resolve: offset(2)),
        DayRule(pattern: #"(?:明日|あした|あす|\btomorrow\b|내일)"# + after, resolve: offset(1)),
        DayRule(pattern: #"(?:今日|きょう|本日|今夜|今晩|\btoday\b|\btonight\b|오늘)"# + after, resolve: offset(0)),
        // 3日後・in 3 days・3일 후
        DayRule(pattern: #"(?:(?<n>\d{1,3})\s*日後|\bin\s+(?<n2>\d{1,3})\s+days?\b|(?<n3>\d{1,3})\s*일\s*(?:후|뒤))"# + after) { match, today, calendar in
            guard let n = match.int("n") ?? match.int("n2") ?? match.int("n3") else { return nil }
            return calendar.date(byAdding: .day, value: n, to: today)
        },
        // 来週の金曜・금요일・next friday
        DayRule(pattern: #"(?:(?<wk>再来週|来週|今週)\s*の?\s*)?(?<wd>[日月火水木金土])曜日?"# + after) { match, today, calendar in
            weekday(weekdaysJa[match.group("wd") ?? ""], modifier: match.group("wk"), today: today, calendar: calendar)
        },
        DayRule(pattern: #"(?:(?<wk>다다음\s*주|다음\s*주|이번\s*주)\s*)?(?<wd>[일월화수목금토])요일"# + after) { match, today, calendar in
            let mod = match.group("wk")?.replacingOccurrences(of: " ", with: "")
            return weekday(weekdaysKo[match.group("wd") ?? ""],
                           modifier: mod == "다다음주" ? "再来週" : mod == "다음주" ? "来週" : mod == "이번주" ? "今週" : nil,
                           today: today, calendar: calendar)
        },
        DayRule(pattern: #"(?:\bon\s+)?(?:(?<wk>next|this)\s+)?\b(?<wd>(?:mon|tues|wednes|thurs|fri|satur|sun)day)\b"#) { match, today, calendar in
            let mod = match.group("wk")?.lowercased()
            return weekday(weekdaysEn[(match.group("wd") ?? "").lowercased()],
                           modifier: mod == "next" ? "来週" : mod == "this" ? "今週" : nil, today: today, calendar: calendar)
        },
        // 2027/1/5・12/20・12月20日・12월 20일
        DayRule(pattern: #"(?:\bon\s+)?(?:(?<y>\d{4})\s*[年/\-.년]\s*)?(?<!\d)(?<mo>\d{1,2})\s*(?:月|/|월)\s*(?<d>\d{1,2})(?!\d)\s*(?:日|일)?"# + after) { match, today, calendar in
            date(year: match.int("y"), month: match.int("mo"), day: match.int("d"), today: today, calendar: calendar)
        },
        // Dec 20・December 20th
        DayRule(pattern: #"(?:\bon\s+)?\b(?<mn>jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(?<d>\d{1,2})(?:st|nd|rd|th)?\b"#) { match, today, calendar in
            date(year: nil, month: monthsEn[(match.group("mn") ?? "").lowercased()], day: match.int("d"), today: today, calendar: calendar)
        },
        // 20日・20일（今月、過ぎていれば来月）
        DayRule(pattern: #"(?<![\d/])(?<d>\d{1,2})\s*(?:日(?![後間])|일(?!\s*(?:후|뒤|간)))"# + after) { match, today, calendar in
            guard let d = match.int("d"), (1...31).contains(d) else { return nil }
            var parts = calendar.dateComponents([.year, .month], from: today)
            parts.day = d
            guard var found = calendar.date(from: parts), calendar.component(.day, from: found) == d else { return nil }
            if found < today { found = calendar.date(byAdding: .month, value: 1, to: found) ?? found }
            return found
        },
    ]

    /// 曜日の日付。何も付けなければ今日を含めて次に来る日、今週は月曜始まりの週のその曜日、来週はその1週あと
    private static func weekday(_ target: Int?, modifier: String?, today: Date, calendar: Calendar) -> Date? {
        guard let target else { return nil }
        let current = calendar.component(.weekday, from: today)
        guard let modifier else {
            return calendar.date(byAdding: .day, value: (target - current + 7) % 7, to: today)
        }
        // 月曜を0とした並び
        let index = { (weekday: Int) in (weekday + 5) % 7 }
        guard let monday = calendar.date(byAdding: .day, value: -index(current), to: today),
              let thisWeek = calendar.date(byAdding: .day, value: index(target), to: monday) else { return nil }
        let weeks = modifier == "再来週" ? 2 : modifier == "来週" ? 1 : 0
        return calendar.date(byAdding: .day, value: 7 * weeks, to: thisWeek)
    }

    /// 年を書いていない日付が過ぎていれば来年
    private static func date(year: Int?, month: Int?, day: Int?, today: Date, calendar: Calendar) -> Date? {
        guard let month, let day, (1...12).contains(month), (1...31).contains(day) else { return nil }
        var parts = DateComponents(year: year ?? calendar.component(.year, from: today), month: month, day: day)
        guard var found = calendar.date(from: parts), calendar.component(.day, from: found) == day else { return nil }
        if year == nil, found < today {
            parts.year = (parts.year ?? 0) + 1
            found = calendar.date(from: parts) ?? found
        }
        return found
    }

    // MARK: - 名前

    private static func cleanTitle(_ text: String) -> String {
        let edge = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "、,。・:〜~"))
        let words = text.components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: edge) }
            .filter { !$0.isEmpty }
        // 日付や時刻のあとの助詞（「明日の」「15時に」）は、それぞれの言葉と一緒に抜いてある
        return words.joined(separator: " ")
    }
}
