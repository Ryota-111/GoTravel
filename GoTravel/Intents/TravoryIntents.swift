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

struct TodayTripPlansIntent: AppIntent {
    static let title: LocalizedStringResource = "今日の旅行の予定"
    static let description = IntentDescription("旅行中の日に、その日の予定を時刻の順に教えます。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        let today = TripIntentData.plans().filter { $0.dayNumber(forDate: now) != nil }
        guard !today.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: String(localized: "今日は旅行の予定がありません。")))
        }
        let text = today.map { plan in
            TripIntentText.day(plan, dayNumber: plan.dayNumber(forDate: now) ?? 1, now: now)
        }.joined(separator: "\n\n")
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

// MARK: - Siri で呼ぶときの言い方

struct TravoryShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextTripIntent(),
                    phrases: ["\(.applicationName)で次の旅行", "\(.applicationName)の次の旅行", "次の旅行を\(.applicationName)で"],
                    shortTitle: "次の旅行", systemImageName: "airplane")
        AppShortcut(intent: TodayTripPlansIntent(),
                    phrases: ["\(.applicationName)で今日の予定", "\(.applicationName)の今日の予定", "今日の旅行の予定を\(.applicationName)で"],
                    shortTitle: "今日の予定", systemImageName: "calendar")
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
