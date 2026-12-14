import Foundation
import SwiftUI

// MARK: - 祝日（4.4）
//
// iPhone のカレンダーをつながなくても、祝日の名前を出して日付を赤くする。
// 祝日は法律で決まった規則から**端末の中で計算する**（どこにも問い合わせない）。
// 日本・韓国・アメリカの3つ。どれを出すかは端末の地域から決め、カレンダーの一覧で選び直せる

/// どの国の祝日を出すか
enum HolidayRegion: String, CaseIterable, Identifiable {
    case japan = "jp"
    case korea = "kr"
    case unitedStates = "us"
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .japan: return String(localized: "日本の祝日")
        case .korea: return String(localized: "韓国の祝日")
        case .unitedStates: return String(localized: "アメリカの祝日")
        case .off: return String(localized: "表示しない")
        }
    }

    /// 覚えている値。空は「まだ選んでいない」で、端末の地域から決める
    static let storageKey = "calendarHolidayRegion"

    /// 選んでいないときの国。地域が日本・韓国・アメリカならその国、ほかはアプリの言葉で決める
    static var automatic: HolidayRegion {
        switch Locale.current.region?.identifier {
        case "JP": return .japan
        case "KR": return .korea
        case "US": return .unitedStates
        default: break
        }
        switch AppLanguage.locale.language.languageCode?.identifier {
        case "ko": return .korea
        case "en": return .unitedStates
        default: return .japan
        }
    }

    static func resolved(_ stored: String) -> HolidayRegion {
        HolidayRegion(rawValue: stored) ?? automatic
    }
}

/// 祝日1日分
struct Holiday: Equatable {
    /// その日（端末の暦の 0:00）
    let date: Date
    let name: String
}

/// 祝日の計算。年ごとに覚えておく
final class HolidayCalendar {
    static let shared = HolidayCalendar()

    private var cache: [String: [Date: String]] = [:]
    private let lock = NSLock()

    /// 年・月・日だけを扱う暦。端末の時間帯の 0:00 で日付を作る
    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// その日の祝日の名前。祝日でなければ nil
    func holiday(on date: Date, region: HolidayRegion) -> String? {
        guard region != .off else { return nil }
        let calendar = Self.gregorian
        let year = calendar.component(.year, from: date)
        return holidays(in: year, region: region)[calendar.startOfDay(for: date)]
    }

    /// その年の祝日（日付 → 名前）
    func holidays(in year: Int, region: HolidayRegion) -> [Date: String] {
        let key = "\(region.rawValue)-\(year)"
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        let computed: [Date: String]
        switch region {
        case .japan: computed = Self.japan(year)
        case .korea: computed = Self.korea(year)
        case .unitedStates: computed = Self.unitedStates(year)
        case .off: computed = [:]
        }
        cache[key] = computed
        return computed
    }

    /// 並べた一覧（テストと確かめ用）
    func list(in year: Int, region: HolidayRegion) -> [Holiday] {
        holidays(in: year, region: region)
            .map { Holiday(date: $0.key, name: $0.value) }
            .sorted { $0.date < $1.date }
    }

    // MARK: - 日付の道具

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        gregorian.date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// その月の n 番目の曜日（weekday: 1 日曜 … 7 土曜）。n が -1 なら最後
    private static func nth(_ n: Int, weekday: Int, month: Int, year: Int) -> Date {
        let calendar = gregorian
        if n < 0 {
            let lastDay = calendar.range(of: .day, in: .month, for: day(year, month, 1))!.count
            var date = day(year, month, lastDay)
            while calendar.component(.weekday, from: date) != weekday {
                date = calendar.date(byAdding: .day, value: -1, to: date)!
            }
            return date
        }
        var date = day(year, month, 1)
        while calendar.component(.weekday, from: date) != weekday {
            date = calendar.date(byAdding: .day, value: 1, to: date)!
        }
        return calendar.date(byAdding: .day, value: 7 * (n - 1), to: date)!
    }

    private static func adding(_ days: Int, to date: Date) -> Date {
        gregorian.date(byAdding: .day, value: days, to: date)!
    }

    private static func weekday(_ date: Date) -> Int {
        gregorian.component(.weekday, from: date)
    }

    // MARK: - 日本
    //
    // 国民の祝日に関する法律による。春分・秋分は国立天文台の暦の計算に合う近似式（1980〜2099年）。
    // 2019年の即位の礼、2020・2021年のオリンピックによる移動も入れる

    static func japan(_ year: Int) -> [Date: String] {
        var days: [Date: String] = [:]
        func add(_ month: Int, _ d: Int, _ name: String) { days[day(year, month, d)] = name }
        func add(_ date: Date, _ name: String) { days[date] = name }

        add(1, 1, String(localized: "元日"))
        add(nth(2, weekday: 2, month: 1, year: year), String(localized: "成人の日"))
        add(2, 11, String(localized: "建国記念の日"))
        if year >= 2020 { add(2, 23, String(localized: "天皇誕生日")) }
        if year <= 2018 { add(12, 23, String(localized: "天皇誕生日")) }

        let shift = Double(year - 1980)
        let leap = Double((year - 1980) / 4)
        add(3, Int(20.8431 + 0.242194 * shift - leap), String(localized: "春分の日"))
        add(9, Int(23.2488 + 0.242194 * shift - leap), String(localized: "秋分の日"))

        add(4, 29, year >= 2007 ? String(localized: "昭和の日") : String(localized: "みどりの日"))
        add(5, 3, String(localized: "憲法記念日"))
        if year >= 2007 { add(5, 4, String(localized: "みどりの日")) }
        add(5, 5, String(localized: "こどもの日"))

        switch year {
        case 2020: add(7, 23, String(localized: "海の日")); add(7, 24, String(localized: "スポーツの日")); add(8, 10, String(localized: "山の日"))
        case 2021: add(7, 22, String(localized: "海の日")); add(7, 23, String(localized: "スポーツの日")); add(8, 8, String(localized: "山の日"))
        default:
            add(nth(3, weekday: 2, month: 7, year: year), String(localized: "海の日"))
            if year >= 2016 { add(8, 11, String(localized: "山の日")) }
            add(nth(2, weekday: 2, month: 10, year: year), year >= 2020 ? String(localized: "スポーツの日") : String(localized: "体育の日"))
        }
        add(nth(3, weekday: 2, month: 9, year: year), String(localized: "敬老の日"))
        add(11, 3, String(localized: "文化の日"))
        add(11, 23, String(localized: "勤労感謝の日"))

        if year == 2019 {
            add(5, 1, String(localized: "即位の日"))
            add(10, 22, String(localized: "即位礼正殿の儀の行われる日"))
        }

        // 国民の休日：前の日と次の日がどちらも祝日の日（日曜は除く）
        let base = days
        for date in base.keys {
            let between = adding(1, to: date)
            if base[between] == nil, base[adding(2, to: date)] != nil, weekday(between) != 1 {
                days[between] = String(localized: "国民の休日")
            }
        }

        // 振替休日：祝日が日曜なら、その後の最初の祝日でない日
        for (date, _) in base where weekday(date) == 1 {
            var substitute = adding(1, to: date)
            while days[substitute] != nil { substitute = adding(1, to: substitute) }
            days[substitute] = String(localized: "振替休日")
        }
        return days
    }

    // MARK: - 韓国
    //
    // 설날・부처님 오신 날・추석は陰暦で決まるので、暦を陰暦（中国暦）に直して探す。
    // 대체공휴일（振替）は、설날・추석が日曜やほかの祝日と重なったとき、
    // 어린이날は土日と重なったとき（2014年から）、삼일절・광복절・개천절・한글날は2021年から、
    // 부처님 오신 날・성탄절は2023年から土日と重なったとき

    static func korea(_ year: Int) -> [Date: String] {
        var days: [Date: String] = [:]
        func add(_ date: Date, _ name: String) {
            // 同じ日に2つ重なったら両方の名前を出す
            if let existing = days[date], existing != name {
                days[date] = existing + "・" + name
            } else {
                days[date] = name
            }
        }

        let newYear = String(localized: "元日")
        let seollal = String(localized: "旧正月")
        let independence = String(localized: "三・一節")
        let children = String(localized: "こどもの日")
        let buddha = String(localized: "釈迦誕生日")
        let memorial = String(localized: "顕忠日")
        let liberation = String(localized: "光復節")
        let chuseok = String(localized: "秋夕")
        let foundation = String(localized: "開天節")
        let hangul = String(localized: "ハングルの日")
        let christmas = String(localized: "クリスマス")

        add(day(year, 1, 1), newYear)
        let seollalDay = lunar(month: 1, day: 1, gregorianYear: year)
        let seollalDays = seollalDay.map { [adding(-1, to: $0), $0, adding(1, to: $0)] } ?? []
        seollalDays.forEach { add($0, seollal) }
        add(day(year, 3, 1), independence)
        add(day(year, 5, 5), children)
        let buddhaDay = lunar(month: 4, day: 8, gregorianYear: year)
        if let buddhaDay { add(buddhaDay, buddha) }
        add(day(year, 6, 6), memorial)
        add(day(year, 8, 15), liberation)
        let chuseokDay = lunar(month: 8, day: 15, gregorianYear: year)
        let chuseokDays = chuseokDay.map { [adding(-1, to: $0), $0, adding(1, to: $0)] } ?? []
        chuseokDays.forEach { add($0, chuseok) }
        add(day(year, 10, 3), foundation)
        add(day(year, 10, 9), hangul)
        add(day(year, 12, 25), christmas)

        guard year >= 2014 else { return days }
        let base = days
        let substituteName = String(localized: "振替休日")
        func nextFree(after date: Date) -> Date {
            var next = adding(1, to: date)
            while days[next] != nil || weekday(next) == 1 || weekday(next) == 7 { next = adding(1, to: next) }
            return next
        }

        // 설날・추석：3日のどれかが日曜か、ほかの祝日と重なったら、続く最初の平日を1日休みに
        for group in [seollalDays, chuseokDays] where !group.isEmpty {
            let overlaps = group.contains { weekday($0) == 1 || (base[$0] ?? "").contains("・") }
            if overlaps {
                var next = adding(1, to: group.last!)
                while days[next] != nil || weekday(next) == 1 { next = adding(1, to: next) }
                days[next] = substituteName
            }
        }

        // 土日に当たったら次の平日に
        var weekendRule: [Date] = [day(year, 5, 5)]
        if year >= 2021 {
            weekendRule += [day(year, 3, 1), day(year, 8, 15), day(year, 10, 3), day(year, 10, 9)]
        }
        if year >= 2023 {
            if let buddhaDay { weekendRule.append(buddhaDay) }
            weekendRule.append(day(year, 12, 25))
        }
        // 설날・추석と重なった日は上で済んでいる。同じ日が2回入っても振替は1日だけ
        let lunarDays = Set(seollalDays + chuseokDays)
        for date in Set(weekendRule).subtracting(lunarDays).sorted() {
            let isWeekend = weekday(date) == 1 || weekday(date) == 7
            let isShared = (base[date] ?? "").contains("・")
            if isWeekend || isShared {
                days[nextFree(after: date)] = substituteName
            }
        }
        return days
    }

    /// 陰暦の月日にあたる、その年（陽暦）の日付
    private static func lunar(month: Int, day lunarDay: Int, gregorianYear year: Int) -> Date? {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        let calendar = gregorian
        var date = day(year, 1, 1)
        let end = day(year + 1, 1, 1)
        while date < end {
            // 端末の時間帯の 0:00 を、ソウルの正午として読む（日付をずらさないため）
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            var noon = DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)
            noon.timeZone = chinese.timeZone
            if let instant = Calendar(identifier: .gregorian).date(from: noon) {
                let lunarParts = chinese.dateComponents([.month, .day, .isLeapMonth], from: instant)
                if lunarParts.month == month, lunarParts.day == lunarDay, lunarParts.isLeapMonth != true {
                    return date
                }
            }
            date = adding(1, to: date)
        }
        return nil
    }

    // MARK: - アメリカ（連邦の祝日）
    //
    // 土曜に当たれば前の金曜、日曜に当たれば次の月曜が休み（observed）

    static func unitedStates(_ year: Int) -> [Date: String] {
        var days: [Date: String] = [:]
        func fixed(_ month: Int, _ d: Int, _ name: String) {
            let date = day(year, month, d)
            days[date] = name
            switch weekday(date) {
            case 7: days[adding(-1, to: date)] = String(localized: "\(name)（振替）")
            case 1: days[adding(1, to: date)] = String(localized: "\(name)（振替）")
            default: break
            }
        }
        fixed(1, 1, String(localized: "元日"))
        days[nth(3, weekday: 2, month: 1, year: year)] = String(localized: "キング牧師記念日")
        days[nth(3, weekday: 2, month: 2, year: year)] = String(localized: "大統領の日")
        days[nth(-1, weekday: 2, month: 5, year: year)] = String(localized: "戦没将兵追悼記念日")
        if year >= 2021 { fixed(6, 19, String(localized: "ジューンティーンス")) }
        fixed(7, 4, String(localized: "独立記念日"))
        days[nth(1, weekday: 2, month: 9, year: year)] = String(localized: "労働者の日")
        days[nth(2, weekday: 2, month: 10, year: year)] = String(localized: "コロンブス・デー")
        fixed(11, 11, String(localized: "退役軍人の日"))
        days[nth(4, weekday: 5, month: 11, year: year)] = String(localized: "感謝祭")
        fixed(12, 25, String(localized: "クリスマス"))
        return days
    }
}
