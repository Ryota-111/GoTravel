import AppIntents
import CoreData
import Foundation

// MARK: - Siri・ショートカット・Apple Intelligence から旅行の予定を聞く（4.0）
//
// 「Hey Siri、Travory で次の旅行」「Travory の今日の予定」のように聞くと、予定を読み上げる。
// 端末の中の Core Data を読むだけで、どこにも送らない。いまは読むだけ（予定を足す・直すは、
// 共有した旅行の送り直しまで面倒を見る必要があるので、アプリの画面からにしている）

/// 旅行計画を選ぶときの候補（ショートカットで「どの旅行の予定か」を選ぶ）
struct TripEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "旅行計画")
    static let defaultQuery = TripQuery()

    let id: String
    let title: String
    let startDate: Date
    let endDate: Date

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(TripIntentText.range(startDate, endDate))")
    }
}

struct TripQuery: EntityQuery, EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [TripEntity] {
        TripIntentData.plans().filter { identifiers.contains($0.id ?? "") }.compactMap(TripIntentData.entity)
    }

    @MainActor
    func entities(matching string: String) async throws -> [TripEntity] {
        TripIntentData.plans()
            .filter { $0.title.localizedCaseInsensitiveContains(string) || $0.destination.localizedCaseInsensitiveContains(string) }
            .compactMap(TripIntentData.entity)
    }

    /// これからの旅行を近い順に、そのあと終わった旅行を新しい順に
    @MainActor
    func suggestedEntities() async throws -> [TripEntity] {
        TripIntentData.ordered(TripIntentData.plans()).compactMap(TripIntentData.entity)
    }
}

// MARK: - 次の旅行

struct NextTripIntent: AppIntent {
    static let title: LocalizedStringResource = "次の旅行"
    static let description = IntentDescription("いちばん近い旅行の日にちと、次の予定を教えます。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        guard let plan = TripIntentData.ordered(TripIntentData.plans(), now: now).first(where: { $0.endDate >= Calendar.current.startOfDay(for: now) }) else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "これからの旅行はまだありません。")))
        }
        return .result(dialog: IntentDialog(stringLiteral: TripIntentText.nextTrip(plan, now: now)))
    }
}

// MARK: - 今日の予定

/// 旅行中ならその日の旅行の予定、それに加えて普段の予定（日常・おでかけ・記念日。4.1）を時刻の順に。
/// 型の名前は 4.0 のまま（ショートカットに入れてくれた人の分が消えないように）
struct TodayTripPlansIntent: AppIntent {
    static let title: LocalizedStringResource = "今日の予定"
    static let description = IntentDescription("旅行中の日の予定と、普段の予定を時刻の順に教えます。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        let trips = TripIntentData.plans().filter { $0.dayNumber(forDate: now) != nil }
        let text = PlanIntentText.today(trips: trips, plans: TripIntentData.everydayPlans(), now: now)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - 次の予定（4.1）

/// 普段の予定と旅行の予定のうち、いちばん近いもの
struct NextPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "次の予定"
    static let description = IntentDescription("普段の予定と旅行の予定のうち、いちばん近い予定を教えます。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = PlanIntentText.next(trips: TripIntentData.plans(), plans: TripIntentData.everydayPlans(), now: Date())
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - 旅行の日程

struct TripItineraryIntent: AppIntent {
    static let title: LocalizedStringResource = "旅行の日程"
    static let description = IntentDescription("選んだ旅行の、何日目かの予定を教えます。旅行中なら今日の分です。")

    @Parameter(title: "旅行計画")
    var trip: TripEntity

    @Parameter(title: "何日目", description: "空なら、旅行中は今日、それ以外は1日目", inclusiveRange: (1, 60))
    var day: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$trip)の\(\.$day)日目の予定")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let plan = TripIntentData.plans().first(where: { $0.id == trip.id }) else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "旅行計画が見つかりませんでした。")))
        }
        let now = Date()
        let number = min(max(day ?? plan.dayNumber(forDate: now) ?? 1, 1), plan.dayCount)
        return .result(dialog: IntentDialog(stringLiteral: TripIntentText.day(plan, dayNumber: number, now: now)))
    }
}

// MARK: - 予定を入れる（4.4）

/// 「明日15時 歯医者」のように1行で入れると、日付と時刻を読み取って予定にする。
///
/// アクションボタン（設定 → アクションボタン → ショートカット → Travory）に割り当てると、
/// 押すだけで入れる欄が出て、アプリを開かずに予定を作れる。声でも入れられる。
/// 読み取りは端末の中だけ（`PlanTextParser`）。
///
/// 入れたあとは、何が入ったかをカードで見せ、その場で「取り消す」を押せる（`AddedPlanSnippetIntent`）。
/// 押せるカードは iOS 26 からなので、このショートカットも iOS 26 から。
/// それより前の iOS では、コントロールの「予定を入れる」（1行で入れる画面を開く）を使ってもらう
@available(iOS 26.0, *)
struct AddPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "予定を入れる"
    static let description = IntentDescription("「明日15時 歯医者」のように1行で入れると、日付と時刻を読み取って予定にします。アクションボタンにも割り当てられます。")
    static let openAppWhenRun = false

    // 例が途中で折り返して読みにくかったので、問いかけと例の間で改行する
    @Parameter(title: "入れる予定", requestValueDialog: IntentDialog("どんな予定ですか？\n例：明日15時 歯医者"))
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text)を予定に入れる")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetIntent {
        guard let userId = UserDefaults.standard.string(forKey: "appleSignInUserId"), !userId.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "Travory を開いてサインインしてから使ってください。")),
                           snippetIntent: EmptySnippetIntent())
        }
        let parsed = PlanTextParser.parse(text)
        guard !parsed.title.isEmpty else {
            throw $text.needsValueError(IntentDialog("予定の名前も入れてください。\n例：明日15時 歯医者"))
        }
        let plan = QuickPlanEntry.makePlan(from: parsed)
        QuickPlanEntry.save(plan, userId: userId)
        // 声だけのとき（Siri で画面を見ていない）は全部を読み上げ、画面があればカードに任せて短く
        let dialog = IntentDialog(full: LocalizedStringResource(stringLiteral: QuickPlanEntry.confirmation(plan, now: Date())),
                                  supporting: LocalizedStringResource(stringLiteral: String(localized: "予定を入れました。")))
        return .result(dialog: dialog, snippetIntent: AddedPlanSnippetIntent(planId: plan.id))
    }
}

/// 1行から作る予定（4.4）
@MainActor
enum QuickPlanEntry {
    /// 読み取った内容から、普段の予定（種類は「予定」）を作る。通知は「通知の初期設定」のとおり
    static func makePlan(from parsed: PlanTextParser.Result) -> Plan {
        Plan(title: parsed.title, startDate: parsed.day, endDate: parsed.day, places: [], planType: .daily,
             time: parsed.start, endTime: parsed.end, recurrence: parsed.recurrence,
             reminders: PlanReminderDefaults.shared.reminders(for: .daily))
    }

    /// 予定を作る画面から入れたときと同じく、保存して通知を入れる（`PlansViewModel.add`）。
    /// カレンダーの一覧は Core Data の変化を見ているので、アプリが開いていればそのまま出る
    static func save(_ plan: Plan, userId: String) {
        var toSave = plan
        toSave.userId = userId
        _ = PlanEntity.create(from: toSave, context: CoreDataManager.shared.viewContext)
        CoreDataManager.shared.saveContext()
        NotificationService.shared.schedulePlanNotifications(for: toSave)
    }

    /// 入れた予定（カードに出す）。取り消したあとは nil
    static func plan(id: String) -> Plan? {
        (try? PlanEntity.fetchById(id: id, context: CoreDataManager.shared.viewContext))?.toPlan()
    }

    /// 入れた予定を取り消す。予定の画面から消すときと同じく、通知も外す（`PlansViewModel.deletePlan`）
    static func delete(id: String) {
        NotificationService.shared.cancelPlanNotifications(for: id)
        let context = CoreDataManager.shared.viewContext
        guard let entity = try? PlanEntity.fetchById(id: id, context: context) else { return }
        context.delete(entity)
        CoreDataManager.shared.saveContext()
    }

    /// 「明日 15:00 に「歯医者」を入れました。」
    static func confirmation(_ plan: Plan, now: Date) -> String {
        let when = PlanIntentText.dayWord(plan.startDate, now: now)
        var text: String
        if let time = plan.time {
            var clock = PlanIntentText.timeText(time)
            if let end = plan.endTime { clock += "〜" + PlanIntentText.timeText(end) }
            text = String(localized: "\(when) \(clock)に「\(plan.title)」を入れました。")
        } else {
            text = String(localized: "\(when)に「\(plan.title)」を入れました。")
        }
        if plan.recurrence != .none {
            text += "\n" + String(localized: "繰り返し：\(plan.recurrence.displayName)")
        }
        return text
    }
}

// MARK: - Siri で呼ぶときの言い方

struct TravoryShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextTripIntent(),
                    phrases: ["\(.applicationName)で次の旅行", "\(.applicationName)の次の旅行", "次の旅行を\(.applicationName)で"],
                    shortTitle: "次の旅行", systemImageName: "airplane")
        AppShortcut(intent: TodayTripPlansIntent(),
                    phrases: ["\(.applicationName)で今日の予定", "\(.applicationName)の今日の予定", "今日の旅行の予定を\(.applicationName)で"],
                    shortTitle: "今日の予定", systemImageName: "calendar")
        AppShortcut(intent: NextPlanIntent(),
                    phrases: ["\(.applicationName)で次の予定", "\(.applicationName)の次の予定", "次の予定を\(.applicationName)で"],
                    shortTitle: "次の予定", systemImageName: "clock")
        if #available(iOS 26.0, *) {
            AppShortcut(intent: AddPlanIntent(),
                        phrases: ["\(.applicationName)で予定を入れる", "\(.applicationName)に予定を追加", "\(.applicationName)で予定を追加"],
                        shortTitle: "予定を入れる", systemImageName: "calendar.badge.plus")
        }
        AppShortcut(intent: TripItineraryIntent(),
                    phrases: ["\(.applicationName)で\(\.$trip)の日程", "\(.applicationName)の\(\.$trip)の予定"],
                    shortTitle: "旅行の日程", systemImageName: "list.bullet.rectangle")
    }
}

// MARK: - 読む

@MainActor
enum TripIntentData {
    /// サインインしている人の旅行計画（ゴミ箱のものは除く）。サインインしていなければ空
    static func plans() -> [TravelPlan] {
        guard let userId = UserDefaults.standard.string(forKey: "appleSignInUserId"), !userId.isEmpty else { return [] }
        let request = TravelPlanEntity.fetchRequest()
        request.predicate = NSPredicate(format: "(userId == %@ OR ownerId == %@) AND deletedAt == nil", userId, userId)
        request.sortDescriptors = [NSSortDescriptor(key: "startDate", ascending: true)]
        let entities = (try? CoreDataManager.shared.viewContext.fetch(request)) ?? []
        return entities.map { $0.toTravelPlan() }
    }

    /// サインインしている人の普段の予定（日常・おでかけ・記念日。4.1）。サインインしていなければ空。
    /// 繰り返しの予定は1回ずつ別の予定として入っている（`PlansViewModel.generateNextOccurrencesIfNeeded`）
    static func everydayPlans() -> [Plan] {
        guard let userId = UserDefaults.standard.string(forKey: "appleSignInUserId"), !userId.isEmpty else { return [] }
        let entities = (try? PlanEntity.fetchByUser(userId: userId, context: CoreDataManager.shared.viewContext)) ?? []
        return entities.map { $0.toPlan() }
    }

    /// 旅行中・これからを近い順に、そのあと終わった旅行を新しい順に
    static func ordered(_ plans: [TravelPlan], now: Date = Date()) -> [TravelPlan] {
        let today = Calendar.current.startOfDay(for: now)
        let upcoming = plans.filter { $0.endDate >= today }.sorted { $0.startDate < $1.startDate }
        let past = plans.filter { $0.endDate < today }.sorted { $0.startDate > $1.startDate }
        return upcoming + past
    }

    static func entity(_ plan: TravelPlan) -> TripEntity? {
        guard let id = plan.id else { return nil }
        return TripEntity(id: id, title: plan.title, startDate: plan.startDate, endDate: plan.endDate)
    }
}

// MARK: - 読み上げる文

enum TripIntentText {

    static func nextTrip(_ plan: TravelPlan, now: Date) -> String {
        let calendar = Calendar.current
        if let day = plan.dayNumber(forDate: now) {
            return String(localized: "\(plan.title)の旅行中です（\(day)日目）。") + "\n" + self.day(plan, dayNumber: day, now: now)
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: plan.startDate)).day ?? 0
        let dates = range(plan.startDate, plan.endDate)
        var text = days == 1
            ? String(localized: "次の旅行は\(plan.title)。\(dates)で、出発まで明日です。")
            : String(localized: "次の旅行は\(plan.title)。\(dates)で、出発まであと\(days)日です。")
        if let first = items(plan, dayNumber: 1).first {
            text += "\n" + String(localized: "1日目の最初の予定は \(first.time) \(first.title) です。")
        }
        return text
    }

    /// その日の予定を時刻の順に。旅行中の今日なら、終わった予定を飛ばして次の予定から
    static func day(_ plan: TravelPlan, dayNumber: Int, now: Date) -> String {
        var list = items(plan, dayNumber: dayNumber)
        let isToday = plan.dayNumber(forDate: now) == dayNumber
        if isToday { list = list.filter { $0.date >= now.addingTimeInterval(-30 * 60) } }
        let header = String(localized: "\(plan.title) \(dayNumber)日目（\(dayText(plan.date(forDay: dayNumber)))）")
        guard !list.isEmpty else {
            return header + "\n" + (isToday ? String(localized: "今日はこのあとの予定はありません。") : String(localized: "予定はまだありません。"))
        }
        return header + "\n" + list.prefix(8).map { "\($0.time) \($0.title)" }.joined(separator: "\n")
    }

    struct Line {
        let date: Date
        let time: String
        let title: String
    }

    static func items(_ plan: TravelPlan, dayNumber: Int) -> [Line] {
        let items = plan.daySchedules.first { $0.dayNumber == dayNumber }?.scheduleItems ?? []
        return items.sorted { $0.time < $1.time }.map { item in
            Line(date: item.time,
                 time: ScheduleClock.timeText(item.time, in: ScheduleClock.timeZone(identifier: item.timeZoneIdentifier)),
                 title: item.title)
        }
    }

    static func range(_ start: Date, _ end: Date) -> String {
        let a = dayText(start)
        return Calendar.current.isDate(start, inSameDayAs: end) ? a : String(localized: "\(a)〜\(dayText(end))")
    }

    static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        return formatter.string(from: date)
    }
}

// MARK: - 普段の予定を読み上げる文（4.1）

enum PlanIntentText {

    /// 読み上げる予定1つ。`date` は始まる瞬間（終日なら、その日の 0:00）
    struct Entry: Equatable {
        let date: Date
        /// 「20:00」。終日なら nil
        let time: String?
        let title: String
    }

    /// その日にかかる普段の予定。時刻のあるものは時刻の順、終日のものは先に
    static func entries(on day: Date, plans: [Plan]) -> [Entry] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        return plans
            .filter { calendar.startOfDay(for: $0.startDate) <= start && start <= calendar.startOfDay(for: $0.endDate) }
            .map { plan in
                // 何日かにわたる予定の2日目からは、時刻を言わない（始まりの日の時刻なので）
                let startsToday = calendar.isDate(plan.startDate, inSameDayAs: start)
                guard let time = plan.time, startsToday else { return Entry(date: start, time: nil, title: plan.title) }
                let hm = calendar.dateComponents([.hour, .minute], from: time)
                let at = calendar.date(bySettingHour: hm.hour ?? 0, minute: hm.minute ?? 0, second: 0, of: start) ?? start
                return Entry(date: at, time: timeText(at), title: plan.title)
            }
            .sorted { ($0.time == nil ? 0 : 1, $0.date, $0.title) < ($1.time == nil ? 0 : 1, $1.date, $1.title) }
    }

    /// 「今日の予定」の答え。旅行中ならその日の旅行の予定を先に、そのあと普段の予定
    static func today(trips: [TravelPlan], plans: [Plan], now: Date) -> String {
        var parts = trips.map { TripIntentText.day($0, dayNumber: $0.dayNumber(forDate: now) ?? 1, now: now) }
        // 済んだ時刻の予定は飛ばす（30分は残す。旅行の予定と同じ）
        let everyday = entries(on: now, plans: plans).filter { $0.time == nil || $0.date >= now.addingTimeInterval(-30 * 60) }
        if !everyday.isEmpty {
            let lines = everyday.prefix(8).map { entry in
                entry.time.map { "\($0) \(entry.title)" } ?? String(localized: "終日 \(entry.title)")
            }
            parts.append(String(localized: "今日の予定") + "\n" + lines.joined(separator: "\n"))
        }
        guard !parts.isEmpty else {
            return entries(on: now, plans: plans).isEmpty
                ? String(localized: "今日の予定はありません。")
                : String(localized: "今日はこのあとの予定はありません。")
        }
        return parts.joined(separator: "\n\n")
    }

    /// 「次の予定」の答え。普段の予定と旅行の予定のうち、まだ始まっていない（終日なら今日以降の）いちばん近いもの
    static func next(trips: [TravelPlan], plans: [Plan], now: Date) -> String {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        var candidates: [Entry] = []
        // 普段の予定は、始まりの日で数える。もう始まって続いている予定は、今日の終日として
        for plan in plans where calendar.startOfDay(for: plan.endDate) >= today {
            let startDay = calendar.startOfDay(for: plan.startDate)
            guard startDay >= today else {
                candidates.append(Entry(date: today, time: nil, title: plan.title))
                continue
            }
            if let entry = entries(on: startDay, plans: [plan]).first {
                if entry.time == nil || entry.date >= now { candidates.append(entry) }
            }
        }
        // 旅行の予定（時刻があるもの）
        for trip in trips where calendar.startOfDay(for: trip.endDate) >= today {
            for day in trip.daySchedulesInRange {
                for item in day.scheduleItems where !item.hasUndecidedTime && item.time >= now {
                    let time = ScheduleClock.timeText(item.time, in: ScheduleClock.timeZone(identifier: item.timeZoneIdentifier))
                    candidates.append(Entry(date: item.time, time: time, title: item.title))
                }
            }
        }
        // 日の順。同じ日なら、今日の終日の予定（もう始まっている）より、これから始まる時刻の予定を先に
        func key(_ entry: Entry) -> (Date, Int, Date) {
            let day = calendar.startOfDay(for: entry.date)
            return (day, entry.time == nil && day == today ? 1 : 0, entry.date)
        }
        guard let first = candidates.min(by: { key($0) < key($1) }) else {
            return String(localized: "これからの予定はまだありません。")
        }
        let when = dayWord(first.date, now: now)
        if let time = first.time {
            return String(localized: "次の予定は\(when) \(time) の\(first.title)です。")
        }
        return String(localized: "次の予定は\(when)（終日）の\(first.title)です。")
    }

    /// 「今日」「明日」「12月8日(火)」
    static func dayWord(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "今日") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "明日")
        }
        return TripIntentText.dayText(date)
    }

    static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("H:mm", template: "jmm")
        return formatter.string(from: date)
    }
}
