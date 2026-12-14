import Testing
import Foundation
@testable import GoTravel

/// 祝日の計算（4.4）。各国の発表と同じ日になること
struct HolidayCalendarTests {

    private func monthDays(_ year: Int, _ region: HolidayRegion) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return HolidayCalendar.shared.list(in: year, region: region).map {
            let parts = calendar.dateComponents([.month, .day], from: $0.date)
            return "\(parts.month!)/\(parts.day!)"
        }
    }

    @Test("日本の2026年：振替休日（5/6）とシルバーウィークの国民の休日（9/22）")
    func japan2026() {
        #expect(monthDays(2026, .japan) == [
            "1/1", "1/12", "2/11", "2/23", "3/20", "4/29", "5/3", "5/4", "5/5", "5/6",
            "7/20", "8/11", "9/21", "9/22", "9/23", "10/12", "11/3", "11/23"
        ])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let may6 = calendar.date(from: DateComponents(year: 2026, month: 5, day: 6))!
        #expect(HolidayCalendar.shared.holiday(on: may6, region: .japan) == String(localized: "振替休日"))
        let sep22 = calendar.date(from: DateComponents(year: 2026, month: 9, day: 22))!
        #expect(HolidayCalendar.shared.holiday(on: sep22, region: .japan) == String(localized: "国民の休日"))
    }

    @Test("日本の2027年と、オリンピックで動いた2021年")
    func japanOtherYears() {
        #expect(monthDays(2027, .japan) == [
            "1/1", "1/11", "2/11", "2/23", "3/21", "3/22", "4/29", "5/3", "5/4", "5/5",
            "7/19", "8/11", "9/20", "9/23", "10/11", "11/3", "11/23"
        ])
        let y2021 = monthDays(2021, .japan)
        #expect(y2021.contains("7/22") && y2021.contains("7/23") && y2021.contains("8/8") && y2021.contains("8/9"))
        #expect(!y2021.contains("10/11"))
    }

    @Test("韓国の2026年：설날・추석は陰暦から。삼일절・부처님 오신 날・광복절・개천절の振替")
    func korea2026() {
        #expect(monthDays(2026, .korea) == [
            "1/1", "2/16", "2/17", "2/18", "3/1", "3/2", "5/5", "5/24", "5/25", "6/6",
            "8/15", "8/17", "9/24", "9/25", "9/26", "10/3", "10/5", "10/9", "12/25"
        ])
    }

    @Test("韓国の2025年：어린이날と부처님 오신 날が重なっても振替は1日だけ。추석が日曜にかかった振替")
    func korea2025() {
        let days = monthDays(2025, .korea)
        #expect(days.contains("1/28") && days.contains("1/29") && days.contains("1/30"))
        #expect(days.contains("5/5") && days.contains("5/6") && !days.contains("5/7"))
        // 추석 10/5〜7（10/5 は日曜）なので、振替は 10/8
        #expect(days.contains("10/5") && days.contains("10/6") && days.contains("10/7") && days.contains("10/8"))
    }

    @Test("アメリカの2026年：7/4 が土曜なので 7/3 が休み")
    func unitedStates2026() {
        #expect(monthDays(2026, .unitedStates) == [
            "1/1", "1/19", "2/16", "5/25", "6/19", "7/3", "7/4", "9/7", "10/12", "11/11", "11/26", "12/25"
        ])
    }

    @Test("表示しないときは何も出さない")
    func off() {
        #expect(HolidayCalendar.shared.holiday(on: Date(), region: .off) == nil)
    }
}
