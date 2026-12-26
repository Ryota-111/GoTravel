import Testing
import Foundation
@testable import GoTravel

/// 週の始まり（4.4.1）と、通知の許可を聞く間隔
struct WeekStartTests {

    @Test("曜日の見出しは、選んだ始まりから並ぶ。日曜は番号で見分けられる")
    func symbols() {
        let ja = Locale(identifier: "ja_JP")
        #expect(WeekStart.monday.weekdaySymbols(locale: ja).map(\.name) == ["月", "火", "水", "木", "金", "土", "日"])
        #expect(WeekStart.sunday.weekdaySymbols(locale: ja).map(\.name) == ["日", "月", "火", "水", "木", "金", "土"])
        #expect(WeekStart.sunday.weekdaySymbols(locale: ja).first?.weekday == 1)
        #expect(WeekStart.monday.weekdaySymbols(locale: ja).last?.weekday == 1)
    }

    @Test("週の時間割も、選んだ始まりの日から始まる")
    func weekInterval() throws {
        // 2026年12月23日は水曜
        let day = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12)))
        func start(_ weekStart: WeekStart) -> Int? {
            weekStart.calendar.dateInterval(of: .weekOfYear, for: day).map { Calendar.current.component(.day, from: $0.start) }
        }
        #expect(start(.monday) == 21)
        #expect(start(.sunday) == 20)
    }

    @Test("「あとで」を押したら、1週間は聞かない")
    func permissionQuietInterval() {
        let now = Date()
        #expect(NotificationPermissionPrompt.shouldAsk(postponedAt: nil, now: now))
        #expect(!NotificationPermissionPrompt.shouldAsk(postponedAt: now.addingTimeInterval(-86_400), now: now))
        #expect(NotificationPermissionPrompt.shouldAsk(postponedAt: now.addingTimeInterval(-86_400 * 8), now: now))
    }
}
