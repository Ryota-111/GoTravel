import Foundation

/// 今日の予定の並びで、「いま」の印を付ける予定を決める（4.4。ご報告から）。
///
/// 以前は「これから始まる最初の予定」に印を付けていた。14:30 に 14:00〜15:00 のランチの最中でも、
/// 次の 16:00 の予定が「いま」になり、ランチは過ぎた予定として薄く出ていた
/// （「現在時刻と予定のピックアップがずれる。1つ先の予定がピックアップされる」）。
///
/// - 始まっていて、まだ終わっていない予定があれば、それに印を付ける
/// - 終わりの時刻が無い予定は、次の予定が始まるまで（次が無ければ始まってから2時間）続いているとみなす
/// - 続いている予定が無ければ、これから始まる最初の予定（今までどおり）
/// - どれも済んでいれば nil
enum ScheduleNowPointer {
    /// 予定1つの時刻（その日の 0:00 から何分か）。`start` が nil の予定（時間未定・終日）は印を付けない
    struct Slot: Equatable {
        var start: Int?
        var end: Int?
        /// この予定の時計での、いまの時刻（予定ごとに時計が違うことがある）
        var now: Int
    }

    /// 終わりの時刻が無い予定を、続いているとみなす長さ（分）
    static let openEndedMinutes = 120

    static func currentIndex(_ slots: [Slot]) -> Int? {
        if let started = slots.indices.last(where: { index in
            slots[index].start.map { $0 <= slots[index].now } ?? false
        }), let start = slots[started].start {
            let slot = slots[started]
            let end: Int
            if let explicit = slot.end {
                end = explicit > start ? explicit : explicit + 24 * 60
            } else {
                let nextStart = slots[(started + 1)...].lazy.compactMap(\.start).first
                end = nextStart ?? start + openEndedMinutes
            }
            if slot.now < end { return started }
        }
        return slots.firstIndex { slot in slot.start.map { $0 > slot.now } ?? false }
    }

    /// その日の 0:00 から何分か（端末の時計）
    static func minutes(of date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
