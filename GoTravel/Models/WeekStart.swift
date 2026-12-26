import Foundation

/// カレンダーの週の始まり（4.4.1）。はじめは今までどおり月曜
enum WeekStart: String, CaseIterable, Identifiable {
    case monday
    case sunday

    static let storageKey = "calendarWeekStart"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monday: return String(localized: "月曜はじまり")
        case .sunday: return String(localized: "日曜はじまり")
        }
    }

    /// `Calendar` の曜日の番号（1 が日曜）
    var weekday: Int { self == .monday ? 2 : 1 }

    /// この始まりにしたカレンダー
    var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = weekday
        return calendar
    }

    /// 曜日の見出しの並び（番号と名前）。日本語は「月 火 水…」、英語は「Mon Tue Wed…」
    func weekdaySymbols(locale: Locale = AppLanguage.locale) -> [(weekday: Int, name: String)] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return (0..<7).map { offset in
            let number = (weekday - 1 + offset) % 7
            return (number + 1, symbols[number])
        }
    }
}
