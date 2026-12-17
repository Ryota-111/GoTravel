import AppIntents
import SwiftUI

// MARK: - ショートカットで入れた予定のカード（4.4）
//
// 「予定を入れる」のあとに出す。読み取った名前・日付・時刻・繰り返しを見せ、
// 読み違えていたらその場で「取り消す」を押せる。押せるカードは iOS 26 から（SnippetIntent）

/// カードを出す。取り消しのあとは、取り消した旨に描きかわる
@available(iOS 26.0, *)
struct AddedPlanSnippetIntent: SnippetIntent {
    static let title: LocalizedStringResource = "入れた予定"
    static let isDiscoverable = false

    @Parameter(title: "予定")
    var planId: String

    init() {}

    init(planId: String) {
        self.planId = planId
    }

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        .result(view: AddedPlanCard(plan: QuickPlanEntry.plan(id: planId), planId: planId))
    }
}

/// カードの「取り消す」
@available(iOS 26.0, *)
struct UndoAddPlanIntent: AppIntent {
    static let title: LocalizedStringResource = "入れた予定を取り消す"
    static let isDiscoverable = false

    @Parameter(title: "予定")
    var planId: String

    init() {}

    init(planId: String) {
        self.planId = planId
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickPlanEntry.delete(id: planId)
        AddedPlanSnippetIntent.reload()
        return .result()
    }
}

@available(iOS 26.0, *)
struct AddedPlanCard: View {
    /// 入れた予定。取り消したあとは nil
    let plan: Plan?
    let planId: String

    @Environment(\.colorScheme) private var colorScheme

    private var theme: ThemePreset { ThemeManager.shared.currentTheme }
    private var tint: Color { ThemePreset.readableTint(PlanType.daily.color(theme), on: colorScheme == .dark ? .black : .white) }

    var body: some View {
        if let plan {
            added(plan)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text("取り消しました")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
            }
            .padding(16)
        }
    }

    private func added(_ plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
                Text(plan.title)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 6) {
                line(icon: "calendar", text: Self.dayText(plan.startDate))
                line(icon: "clock", text: timeText(plan))
                if plan.recurrence != .none {
                    line(icon: "repeat", text: plan.recurrence.displayName)
                }
            }

            Button(intent: UndoAddPlanIntent(planId: planId)) {
                Label("取り消す", systemImage: "arrow.uturn.backward")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.secondary)
        }
        .padding(16)
    }

    private func line(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 15, weight: .medium))
        }
    }

    private func timeText(_ plan: Plan) -> String {
        guard let time = plan.time else { return String(localized: "時間未定") }
        let start = PlanIntentText.timeText(time)
        guard let end = plan.endTime else { return start }
        return start + "〜" + PlanIntentText.timeText(end)
    }

    private static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        return formatter.string(from: date)
    }
}
