import Foundation
import UIKit
import WidgetKit

/// アプリ側のデータからウィジェット用スナップショットを作り、共有領域へ書き出す。
/// 表示の優先順位は「旅行中の今日の予定」→「次の旅行までのカウントダウン」→「次の予定」。
enum WidgetSnapshotBuilder {

    /// ウィジェットが同時に見せる件数より多めに保存しておく。
    /// 時刻を過ぎた予定はウィジェット側で順に消えていくため、
    /// 表示件数ぴったりだと途中で「予定なし」になってしまう
    private static let maxUpcomingPlans = 12
    /// 旅行スケジュールは期間全体を保存する。1日あたりと全体の上限
    private static let maxItemsPerDay = 8
    private static let maxTravelScheduleItems = 80

    @MainActor
    static func update(travelPlans: [TravelPlan], plans: [Plan]) {
        var snapshot = build(travelPlans: travelPlans, plans: plans)
        snapshot.travelCoverVersion = writeCover(of: travelPlans.first { $0.title == snapshot.travelTitle
            && $0.startDate == snapshot.travelStartDate })

        // 旅行中のライブアクティビティも同じ中身から出し入れする。
        // 中身が同じでも時間は進んでいる（次の予定が変わる）ので、下の「変わっていなければ戻る」より前で呼ぶ
        TravelLiveActivity.sync(with: snapshot)

        // 中身が変わっていないなら書き込みもリロードもしない
        guard snapshot != WidgetDataStore.load() else { return }

        WidgetDataStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func build(travelPlans: [TravelPlan], plans: [Plan], now: Date = Date()) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot()
        snapshot.updatedAt = now
        // 既定のフォトマップの、写真のある県の数（フォトマップは複数作れるようになった）
        snapshot.prefectureCount = AlbumManager.shared.defaultPhotoMapPrefectureCount()

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)

        // 進行中を優先し、無ければ今後の旅行のうち最も近いもの。
        // 旅行の日付は日付として比べる（海外で最終日が前の日に終わらないように）
        let todayKey = DayKey.string(for: now)
        let ongoing = travelPlans.first { plan in
            startDayKey(of: plan) <= todayKey && todayKey <= endDayKey(of: plan)
        }
        let upcomingTravel = travelPlans
            .filter { startDayKey(of: $0) > todayKey }
            .min { $0.startDate < $1.startDate }

        if let travel = ongoing ?? upcomingTravel {
            snapshot.travelTitle = travel.title
            snapshot.travelDestination = travel.destination
            snapshot.travelStartDate = travel.startDate
            snapshot.travelEndDate = travel.endDate
            snapshot.travelStartDayKey = startDayKey(of: travel)
            snapshot.travelEndDayKey = endDayKey(of: travel)

            // 旅行中かどうかはウィジェット側で日付から判定するため保存しない。
            // スケジュールは期間全体を持たせ、アプリ未起動でも翌日以降に追従させる
            snapshot.travelScheduleItems = travelSchedule(of: travel)
        }

        snapshot.upcomingPlans = upcomingPlanItems(from: plans, now: now)
        return snapshot
    }

    // MARK: - 表紙の写真（4.2）

    /// ウィジェットに出す旅行の表紙を、ウィジェットの大きさ（長い辺 800px）に縮めて共有領域に書く。
    /// 版（ファイル名）が前と同じなら書き直さない。表紙が無ければ消して nil
    @MainActor
    private static func writeCover(of travel: TravelPlan?) -> String? {
        guard let url = WidgetDataStore.coverURL else { return nil }
        guard let fileName = travel?.localImageFileName else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        let previous = WidgetDataStore.load().travelCoverVersion
        if previous == fileName, FileManager.default.fileExists(atPath: url.path) { return fileName }
        guard let image = FileManager.documentsImage(named: fileName),
              let data = resized(image, longSide: 800)?.jpegData(compressionQuality: 0.8) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    private static func resized(_ image: UIImage, longSide: CGFloat) -> UIImage? {
        let size = image.size
        let scale = min(1, longSide / max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    // MARK: - Helpers

    /// 旅行期間の全日分のスケジュールを、それぞれの日付付きで返す。
    /// 各項目に実際の日付を持たせることで、ウィジェット側が
    /// アプリを起動しなくても当日分を選び出せる
    private static func travelSchedule(of travel: TravelPlan) -> [WidgetSnapshot.Item] {
        let tripCalendar = ScheduleClock.calendar(in: ScheduleClock.homeTimeZone)
        var result: [WidgetSnapshot.Item] = []

        for daySchedule in travel.daySchedulesInRange {
            // daySchedule.date が未設定の場合に備えて開始日から算出する
            let dayDate = tripCalendar.date(
                byAdding: .day,
                value: daySchedule.dayNumber - 1,
                to: travel.startDate
            ) ?? daySchedule.date
            let day = tripCalendar.dateComponents([.year, .month, .day], from: dayDate)
            let dayKey = DayKey.string(for: dayDate, in: ScheduleClock.homeTimeZone)

            // 時間未定の予定（3.4）は出さない。ウィジェットとライブアクティビティは時刻で「今・次」を決めるため
            let items = daySchedule.scheduleItems
                .filter { !$0.hasUndecidedTime }
                .sorted(by: ScheduleItem.chronologically)
                .prefix(maxItemsPerDay)
                .map { item in
                    WidgetSnapshot.Item(
                        id: item.id,
                        date: dayDate,
                        time: occursAt(item, on: day),
                        title: item.title,
                        // 移動（3.4）は、乗る便・のりばのほうが当日に要る（「阪急バス 12系統 · 3番のりば」）
                        subtitle: item.move?.detailText ?? item.location,
                        timeZoneIdentifier: item.timeZone.identifier,
                        dayKey: dayKey
                    )
                }

            result.append(contentsOf: items)
            if result.count >= maxTravelScheduleItems { break }
        }

        return Array(result.prefix(maxTravelScheduleItems))
    }

    /// 旅行の日付は、住んでいる地域（選んでいなければ日本）で入れたものとして読む
    private static func startDayKey(of plan: TravelPlan) -> String {
        DayKey.string(for: plan.startDate, in: ScheduleClock.homeTimeZone)
    }

    private static func endDayKey(of plan: TravelPlan) -> String {
        DayKey.string(for: plan.endDate, in: ScheduleClock.homeTimeZone)
    }

    /// その日の、予定の時計での時:分を、実際に起きる瞬間にする。
    ///
    /// ウィジェットは端末の時計しか知らないので、ここで組み立てて渡す。
    /// パリの 19:00 の予定は、日本にいてもパリにいても同じ瞬間になる
    private static func occursAt(_ item: ScheduleItem, on day: DateComponents) -> Date {
        // 「前日 17:00」のような予定も、実際の瞬間にする（`ScheduleItem.occurrence`）
        item.occurrence(onDay: day)
    }

    /// 今日以降の予定を日付順に返す
    private static func upcomingPlanItems(from plans: [Plan], now: Date) -> [WidgetSnapshot.Item] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)

        return plans
            .filter { plan in
                guard calendar.startOfDay(for: plan.endDate) >= today else { return false }

                // 今日の予定で、すでに切り替え時刻を過ぎているものは出さない
                if let time = plan.time,
                   calendar.startOfDay(for: plan.startDate) == today {
                    let components = calendar.dateComponents([.hour, .minute], from: time)
                    let todayAtTime = calendar.date(
                        bySettingHour: components.hour ?? 0,
                        minute: components.minute ?? 0,
                        second: 0,
                        of: now
                    ) ?? now
                    return todayAtTime.addingTimeInterval(WidgetSnapshot.Item.timedGrace) > now
                }

                return true
            }
            .sorted { lhs, rhs in
                let lDay = calendar.startOfDay(for: lhs.startDate)
                let rDay = calendar.startOfDay(for: rhs.startDate)
                if lDay != rDay { return lDay < rDay }
                return minutes(of: lhs.time) < minutes(of: rhs.time)
            }
            .prefix(maxUpcomingPlans)
            .map { plan in
                // 進行中の期間プランは今日として扱い、未来のものは開始日を見せる
                let displayDate = calendar.startOfDay(for: plan.startDate) < today ? now : plan.startDate

                return WidgetSnapshot.Item(
                    id: plan.id,
                    date: displayDate,
                    time: plan.planType == .daily ? plan.time : nil,
                    title: plan.title,
                    subtitle: plan.planType == .daily ? String(localized: "日常") : String(localized: "おでかけ")
                )
            }
    }

    /// 日付部分を無視して時刻だけで比較するための分換算
    private static func minutes(of date: Date?) -> Int {
        guard let date else { return 0 }
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}
