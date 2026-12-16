import SwiftUI

/// 1行で予定を入れる画面（4.4）。
///
/// アクションボタンやコントロールセンターの「予定を入れる」から開く。
/// 「明日15時 歯医者」のように打つと、読み取った日付・時刻・繰り返しをその場で下に出し、保存でそのまま予定になる。
/// 読み取りはショートカットの「予定を入れる」と同じ（`PlanTextParser`、端末の中だけ）
struct OneLinePlanSheet: View {
    /// 入れるカテゴリ。nil は「自分用」
    var categoryId: String? = nil
    var onSave: (Plan) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var themeManager = ThemeManager.shared
    @FocusState private var isFocused: Bool
    @State private var text = ""

    private var theme: ThemePreset { themeManager.currentTheme }
    private var textColor: Color { theme.adaptiveText(for: colorScheme) }
    private var typeColor: Color { PlanType.daily.color(theme) }
    private var filledColor: Color { ThemePreset.readableTint(typeColor, on: .white) }

    private var parsed: PlanTextParser.Result { PlanTextParser.parse(text) }
    private var canSave: Bool { !parsed.title.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            field
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                examples
            } else {
                preview
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .background(
            ZStack {
                colorScheme == .dark ? theme.backgroundDark : theme.backgroundLight
                RadialGradient(colors: [typeColor.opacity(colorScheme == .dark ? 0.26 : 0.14), .clear],
                               center: UnitPoint(x: 0.05, y: 0), startRadius: 0, endRadius: 380)
            }
            .ignoresSafeArea()
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { isFocused = true }
        }
    }

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(textColor.opacity(0.7))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(textColor.opacity(0.08)))
            }
            .accessibilityLabel("閉じる")
            Spacer()
            Text("1行で予定を入れる")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(textColor)
            Spacer()
            Button(action: save) {
                Text("保存")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(canSave ? .white : textColor.opacity(0.35))
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(canSave ? AnyShapeStyle(filledColor) : AnyShapeStyle(textColor.opacity(0.08))))
            }
            .disabled(!canSave)
        }
        .padding(.top, 16)
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("", text: $text, prompt: Text("明日15時 歯医者").foregroundColor(textColor.opacity(0.25)))
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(textColor)
                .tint(filledColor)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit { if canSave { save() } }
                .accessibilityLabel("予定")
            Rectangle()
                .fill(isFocused ? filledColor : textColor.opacity(0.12))
                .frame(height: 2)
        }
    }

    /// 何も打っていないうちは、書き方の例を出す
    private var examples: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("日付・時刻・繰り返しを、そのまま文の中に書けます。")
                .font(.system(size: 13))
                .foregroundColor(textColor.opacity(0.55))
            ForEach([String(localized: "明日15時 歯医者"), String(localized: "金曜 19時〜21時 飲み会"),
                     String(localized: "毎週月曜 朝7時 ジョギング")], id: \.self) { example in
                Button {
                    text = example
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "text.cursor")
                            .font(.system(size: 11, weight: .bold))
                        Text(example)
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(textColor.opacity(0.7))
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Capsule().fill(textColor.opacity(0.06)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 読み取った内容。保存すると、このとおりに入る
    private var preview: some View {
        let result = parsed
        return VStack(spacing: 0) {
            row(icon: "textformat", title: String(localized: "名前"),
                value: result.title.isEmpty ? String(localized: "名前を入れてください") : result.title,
                isEmpty: result.title.isEmpty)
            divider
            row(icon: "calendar", title: String(localized: "日付"), value: Self.dayText(result.day), isEmpty: false)
            divider
            row(icon: "clock", title: String(localized: "時刻"), value: timeText(result), isEmpty: result.start == nil)
            if result.recurrence != .none {
                divider
                row(icon: "repeat", title: String(localized: "繰り返し"), value: result.recurrence.displayName, isEmpty: false)
            }
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(textColor.opacity(0.05)))
        .animation(.easeOut(duration: 0.15), value: result)
    }

    private var divider: some View {
        Rectangle().fill(textColor.opacity(0.08)).frame(height: 1).padding(.leading, 32)
    }

    private func row(icon: String, title: String, value: String, isEmpty: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(textColor.opacity(0.45))
                .frame(width: 22)
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(textColor)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(isEmpty ? textColor.opacity(0.4) : filledColor)
                .lineLimit(1)
        }
        .frame(minHeight: 46)
    }

    private func timeText(_ result: PlanTextParser.Result) -> String {
        guard let start = result.start else { return String(localized: "時間未定") }
        let text = PlanIntentText.timeText(start)
        guard let end = result.end else { return text }
        return text + "〜" + PlanIntentText.timeText(end)
    }

    private static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        return formatter.string(from: date)
    }

    private func save() {
        guard canSave else { return }
        var plan = QuickPlanEntry.makePlan(from: parsed)
        plan.categoryId = categoryId
        onSave(plan)
        dismiss()
    }
}
