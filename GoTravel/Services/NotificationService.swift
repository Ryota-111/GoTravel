import Foundation
import UserNotifications

class NotificationService {
    static let shared = NotificationService()

    private init() {}

    // 明示的にgregorianカレンダーを使用し、現在のタイムゾーンを設定
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        return cal
    }

    // MARK: - Travel Plan Notifications
    func scheduleTravelPlanNotifications(for plan: TravelPlan) {
        // 空データモードで作ったデモ予定の通知を実機に残さない。
        // 撮影が終わってデータが消えたあとに鳴ってしまう
        guard !CoreDataManager.isEmptyDataMode else { return }
        guard let planId = plan.id else { return }

        cancelTravelPlanNotifications(for: planId)

        let now = Date()

        // 1週間前の通知
        if let oneWeekBefore = calendar.date(byAdding: .day, value: -7, to: plan.startDate) {
            // 1週間前の日付に10:00の時刻を設定
            var components = calendar.dateComponents(in: TimeZone.current, from: oneWeekBefore)
            components.hour = 10
            components.minute = 0
            components.second = 0

            if let scheduledDate = calendar.date(from: components), scheduledDate > now {
                scheduleNotification(
                    id: "\(planId)_week",
                    title: String(localized: "旅行が1週間後に迫っています"),
                    body: String(localized: "\(plan.title)への旅行が1週間後です。準備を始めましょう！"),
                    dateComponents: components
                )
            }
        }

        // 1日前の通知
        if let oneDayBefore = calendar.date(byAdding: .day, value: -1, to: plan.startDate) {
            // 1日前の日付に18:00の時刻を設定
            var components = calendar.dateComponents(in: TimeZone.current, from: oneDayBefore)
            components.hour = 18
            components.minute = 0
            components.second = 0

            if let scheduledDate = calendar.date(from: components), scheduledDate > now {
                scheduleNotification(
                    id: "\(planId)_day",
                    title: String(localized: "旅行が明日です"),
                    body: String(localized: "\(plan.title)への旅行が明日です。忘れ物がないか確認しましょう！"),
                    dateComponents: components
                )
            }
        }

        // 旅行が終わった次の日の夜に、旅のダイジェスト動画を勧める（3.8）。
        // 旅の記憶が新しいうちが、いちばん作られ、いちばん人に見せられる
        if let dayAfter = calendar.date(byAdding: .day, value: 1, to: plan.endDate) {
            var components = calendar.dateComponents(in: TimeZone.current, from: dayAfter)
            components.hour = 19
            components.minute = 0
            components.second = 0

            if let scheduledDate = calendar.date(from: components), scheduledDate > now {
                scheduleNotification(
                    id: "\(planId)_digest",
                    title: String(localized: "旅のダイジェストを作りませんか"),
                    body: String(localized: "\(plan.title)で撮った写真と動画を、2秒ずつつないだ動画にできます。思い出タブから作れます。"),
                    dateComponents: components
                )
            }
        }
    }

    /// 旅行のお知らせの中身を増やしたとき（3.8 で旅のダイジェストを足した）や、入れ直しの漏れを直したとき
    /// （4.4.1。参加した旅行に入っておらず、同行者が変えた日付にも合っていなかった）に、まだ終わっていない旅行のお知らせを1回だけ入れ直す。
    /// お知らせは保存したときにしか入らないので、入れ直さないと、前からある旅行には新しいお知らせが届かない
    func rescheduleTravelPlansIfNeeded(_ plans: [TravelPlan]) {
        let key = "TravelPlanNotificationsVersion"
        let version = 3
        guard !plans.isEmpty, UserDefaults.standard.integer(forKey: key) < version else { return }
        UserDefaults.standard.set(version, forKey: key)
        let yesterday = Date().addingTimeInterval(-60 * 60 * 24)
        for plan in plans where plan.endDate >= yesterday {
            scheduleTravelPlanNotifications(for: plan)
        }
    }

    /// 許可されたときに、それまでに作った旅行・予定・やることの通知を入れる（4.4.1）
    func scheduleAll(travelPlans: [TravelPlan], plans: [Plan], tasks: [TaskItem]) {
        travelPlans.forEach(scheduleTravelPlanNotifications)
        plans.forEach(schedulePlanNotifications)
        tasks.filter { !$0.isCompleted }.forEach(scheduleTaskNotifications)
    }

    func cancelTravelPlanNotifications(for planId: String) {
        let identifiers = [
            "\(planId)_week",
            "\(planId)_day",
            "\(planId)_digest"
        ]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    // MARK: - Plan Notifications
    /// 予定に設定された通知を入れ直す。
    ///
    /// 何を鳴らすかは `Plan.reminders`（未設定なら種別ごとの既定）が決める。
    /// 種別ごとの決め打ちをここに書いていた頃は、設定と実際の予約がずれる余地があった
    func schedulePlanNotifications(for plan: Plan) {
        // 空データモードで作ったデモ予定の通知を実機に残さない。
        // 撮影が終わってデータが消えたあとに鳴ってしまう
        guard !CoreDataManager.isEmptyDataMode else { return }
        cancelPlanNotifications(for: plan.id)

        let now = Date()

        for reminder in plan.effectiveReminders {
            // 過ぎた時刻には予約できない。今日の予定を夜に作った場合など、
            // 設定は入っていても1本も入らないことがある
            guard let fireDate = reminder.fireDate(for: plan, calendar: calendar),
                  fireDate > now else { continue }

            var components = calendar.dateComponents(in: TimeZone.current, from: fireDate)
            components.second = 0

            scheduleNotification(
                id: "\(plan.id)_\(reminder.rawValue)",
                title: reminder.notificationTitle(for: plan),
                body: reminder.notificationBody(for: plan),
                dateComponents: components
            )
        }
    }

    func cancelPlanNotifications(for planId: String) {
        // 旧IDぶんも消す。設定を持つ前のビルドで予約された通知が残っていることがある
        let legacyIdentifiers = [
            "\(planId)_day",
            "\(planId)_morning",
            "\(planId)_hour",
            "\(planId)_10min"
        ]
        let identifiers = PlanReminder.allCases.map { "\(planId)_\($0.rawValue)" } + legacyIdentifiers
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    // MARK: - Task Notifications
    func scheduleTaskNotifications(for task: TaskItem) {
        // 空データモードで作ったデモ予定の通知を実機に残さない。
        // 撮影が終わってデータが消えたあとに鳴ってしまう
        guard !CoreDataManager.isEmptyDataMode else { return }
        guard let dueDate = task.dueDate else { return }
        cancelTaskNotifications(for: task.id)

        let now = Date()

        // 期限当日の23:59を基準に通知を設定
        var endComponents = calendar.dateComponents([.year, .month, .day], from: dueDate)
        endComponents.hour = 23
        endComponents.minute = 59
        endComponents.second = 0
        guard let endOfDueDay = calendar.date(from: endComponents) else { return }

        let intervals: [(label: String, offset: DateComponents, title: String)] = [
            ("1day",  DateComponents(day: -1),  String(localized: "【1日前】タスクの期限が明日です")),
            ("3hour", DateComponents(hour: -3),  String(localized: "【3時間前】タスクの期限が近づいています")),
            ("1hour", DateComponents(hour: -1),  String(localized: "【1時間前】タスクの期限が間もなくです")),
        ]

        for item in intervals {
            guard let fireDate = calendar.date(byAdding: item.offset, to: endOfDueDay),
                  fireDate > now else { continue }

            var components = calendar.dateComponents(in: TimeZone.current, from: fireDate)
            components.second = 0
            scheduleNotification(
                id: "\(task.id)_\(item.label)",
                title: item.title,
                body: String(localized: "「\(task.title)」の期限が近づいています。確認してください。"),
                dateComponents: components
            )
        }
    }

    func cancelTaskNotifications(for taskId: String) {
        let ids = ["\(taskId)_1day", "\(taskId)_3hour", "\(taskId)_1hour"]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    // MARK: - 行きたいイベント（4.5）

    /// いま入れておくべきお知らせの id。前のお知らせを片付けるときに、最新のものを消さないために見る
    private var eventNoticeIds: Set<String> = []

    /// 行きたいイベントのお知らせを、いまの一覧に合わせて入れ直す。消した・予定にしたイベントの分は取り消す
    func syncEventNotifications(_ events: [EventWish]) {
        guard !CoreDataManager.isEmptyDataMode else { return }
        let notices = events.flatMap { $0.notices(calendar: calendar) }
        eventNoticeIds = Set(notices.map(\.id))
        for notice in notices {
            var components = calendar.dateComponents(in: TimeZone.current, from: notice.date)
            components.second = 0
            scheduleNotification(id: notice.id, title: notice.title, body: notice.body, dateComponents: components)
        }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests().map(\.identifier)
            let stale = pending.filter { $0.hasPrefix(EventWish.noticePrefix) && !eventNoticeIds.contains($0) }
            if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        }
    }

    // MARK: - Helper Methods
    private func scheduleNotification(id: String, title: String, body: String, dateComponents: DateComponents) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        // DateComponentsに必要な情報が揃っているか確認
        guard dateComponents.year != nil,
              dateComponents.month != nil,
              dateComponents.day != nil,
              dateComponents.hour != nil,
              dateComponents.minute != nil else {
            return
        }

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)

        UNUserNotificationCenter.current().add(request) { error in
            // Silent fail
        }
        // まだ許可を聞いていなければ、ここで聞く（4.4.1）。許可されたら MainTabView が全部入れ直す
        Task { @MainActor in NotificationPermissionPrompt.shared.askIfNeeded() }
    }
}
