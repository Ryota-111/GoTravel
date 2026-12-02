import Foundation

/// 予定の場所の座標（取り込むときに、場所の名前を地図で探したもの）
struct PlaceCoordinate: Equatable {
    var latitude: Double
    var longitude: Double
}

/// 旅程の文章から読んだ予定を、旅行の日程に入れる（4.0）
enum ItineraryImport {

    /// 読んだ日を、旅行の何日目に入れるか。入れられない日（旅行の日数を超える）は nil。
    ///
    /// - 「1日目」「Day 2」と書いてあればその日
    /// - 「12/1」「12月1日」だけなら、旅行の中で同じ月日の日
    /// - 見出しが1つも無い（1日分だけ）なら、いま開いている日
    /// - それ以外は、前の日の次の日
    static func dayNumbers(for days: [ItineraryDraftDay], plan: TravelPlan, defaultDay: Int,
                           calendar: Calendar = .current) -> [Int?] {
        let hasHeaders = days.contains { $0.dayNumber != nil || $0.month != nil }
        if !hasHeaders {
            return days.enumerated().map { index, _ in
                let n = defaultDay + index
                return (1...plan.dayCount).contains(n) ? n : nil
            }
        }
        var result: [Int?] = []
        var previous = 0
        for day in days {
            var number: Int?
            if let n = day.dayNumber {
                number = n
            } else if let month = day.month, let d = day.day {
                number = (1...plan.dayCount).first { n in
                    let date = plan.date(forDay: n)
                    return calendar.component(.month, from: date) == month && calendar.component(.day, from: date) == d
                }
            }
            let resolved = number ?? (previous + 1)
            previous = resolved
            result.append((1...plan.dayCount).contains(resolved) ? resolved : nil)
        }
        return result
    }

    /// 選んだ予定を日程に足した旅行を返す。
    /// 時刻はその日の時計（`timeZone(dayNumber)`）で、終わりの時刻が始まりより前なら入れない
    static func apply(_ days: [ItineraryDraftDay], dayNumbers: [Int?], selected: Set<String>,
                      to plan: TravelPlan, coordinates: [String: PlaceCoordinate] = [:],
                      timeZone: (Int) -> TimeZone) -> (plan: TravelPlan, added: Int) {
        var updated = plan
        var added = 0
        for (day, number) in zip(days, dayNumbers) {
            guard let number else { continue }
            let zone = timeZone(number)
            let base = plan.date(forDay: number)
            let ymd = Calendar.current.dateComponents([.year, .month, .day], from: base)
            let zoned = ScheduleClock.calendar(in: zone)
            func at(_ hour: Int, _ minute: Int) -> Date? {
                zoned.date(from: DateComponents(year: ymd.year, month: ymd.month, day: ymd.day, hour: hour, minute: minute))
            }
            var newItems: [ScheduleItem] = []
            for item in day.items where selected.contains(item.id) {
                guard let start = at(item.hour, item.minute) else { continue }
                var end: Date?
                if let h = item.endHour, let m = item.endMinute, let e = at(h, m), e > start { end = e }
                // 「場所：」があれば場所に。地図で見つかった座標も入れる（見つからなければ名前だけ）
                let point = coordinates[item.id]
                newItems.append(ScheduleItem(time: start, title: item.title, location: item.location, notes: item.notes,
                                             latitude: point?.latitude, longitude: point?.longitude,
                                             timeZoneIdentifier: zone.identifier, endTime: end))
            }
            guard !newItems.isEmpty else { continue }
            if updated.daySchedules.firstIndex(where: { $0.dayNumber == number }) == nil {
                updated.daySchedules.append(DaySchedule(dayNumber: number, date: base, scheduleItems: []))
                updated.daySchedules.sort { $0.dayNumber < $1.dayNumber }
            }
            if let index = updated.daySchedules.firstIndex(where: { $0.dayNumber == number }) {
                updated.daySchedules[index].scheduleItems.append(contentsOf: newItems)
                added += newItems.count
            }
        }
        return (updated, added)
    }

    // MARK: - 共有メニューから、新しい旅行を作るとき（4.0）

    /// 旅行の名前の候補。文章の最初の見出し（日の見出しや予定でない行）。無ければ nil
    static func suggestedTitle(from text: String) -> String? {
        for raw in ItineraryTextParser.normalized(text).components(separatedBy: .newlines) {
            let line = ItineraryTextParser.stripDecorations(raw)
            guard !line.isEmpty else { continue }
            if ItineraryTextParser.dayHeader(line) != nil || ItineraryTextParser.item(line) != nil { return nil }
            // 「もちろんです！」などの前置きは名前にしない
            if line.hasSuffix("！") || line.hasSuffix("!") || line.hasSuffix("。") || line.count > 30 { continue }
            return line
        }
        return nil
    }

    /// 旅行の日数の候補（「3日目」まであれば3、見出しの数、どちらか大きい方。少なくとも1）
    static func suggestedDayCount(for days: [ItineraryDraftDay]) -> Int {
        max(days.compactMap(\.dayNumber).max() ?? 0, days.count, 1)
    }

    /// 出発日の候補。最初の日に「12/1」などの日付があれば、今日から見て次に来るその日（30日より前に過ぎていれば来年）
    static func suggestedStartDate(for days: [ItineraryDraftDay], today: Date = Date(),
                                   calendar: Calendar = .current) -> Date? {
        guard let first = days.first(where: { $0.month != nil }), let month = first.month, let day = first.day else { return nil }
        let offset = (first.dayNumber ?? (days.firstIndex(of: first).map { $0 + 1 } ?? 1)) - 1
        let year = calendar.component(.year, from: today)
        for y in [year, year + 1] {
            if let date = calendar.date(from: DateComponents(year: y, month: month, day: day)),
               date >= calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: today))! {
                return calendar.date(byAdding: .day, value: -offset, to: date)
            }
        }
        return nil
    }
}
