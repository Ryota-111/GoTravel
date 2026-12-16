import SwiftUI

/// 繰り返しを選ぶ（4.4）。予定を作る画面と、予定を直す画面で使う。
///
/// 前は「なし・毎週・毎月」の3つだけだった。毎日・平日・毎年を足し、
/// 毎日・毎週・毎月・毎年は「2週ごと」のように間隔も選べるようにした
struct RecurrencePicker: View {
    @Binding var selection: PlanRecurrence
    /// 選んでいないボタンの文字の色
    var textColor: Color
    /// 選んだボタンの塗り（白い文字が読める濃さ）
    var fillColor: Color
    /// 選んでいないボタンの面
    var fieldColor: Color
    var height: CGFloat = 42
    var cornerRadius: CGFloat = AppRadius.medium

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(PlanRecurrence.choices, id: \.self) { choice in
                    let isSelected = selection.unit == choice.unit
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            // 種類を変えても、間隔は選べる種類どうしなら引き継ぐ
                            selection = choice.hasInterval && selection.hasInterval
                                ? choice.with(interval: selection.interval) : choice
                        }
                    } label: {
                        Text(choice.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundColor(isSelected ? .white : textColor.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .frame(height: height)
                            .background(
                                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                    .fill(isSelected ? AnyShapeStyle(fillColor) : AnyShapeStyle(fieldColor))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            if selection.hasInterval {
                intervalRow
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if selection != .none {
                Text(footnote)
                    .font(.system(size: 12))
                    .foregroundColor(textColor.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 間隔。「− 2週ごと ＋」
    private var intervalRow: some View {
        HStack(spacing: 10) {
            Text("間隔")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textColor.opacity(0.6))
            Spacer()
            stepButton("minus", enabled: selection.interval > 1) {
                selection = selection.with(interval: selection.interval - 1)
            }
            .accessibilityLabel("間隔を短くする")
            Text(selection.displayName)
                .font(.system(size: 15, weight: .bold))
                .monospacedDigit()
                .foregroundColor(textColor)
                .frame(minWidth: 76)
                .contentTransition(.numericText())
            stepButton("plus", enabled: selection.interval < 99) {
                selection = selection.with(interval: selection.interval + 1)
            }
            .accessibilityLabel("間隔を長くする")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fieldColor))
        .accessibilityElement(children: .contain)
    }

    private func stepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(enabled ? fillColor : textColor.opacity(0.25))
                .frame(width: 34, height: 30)
                .background(Capsule().fill(enabled ? fillColor.opacity(0.12) : Color.clear))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var footnote: String {
        selection.unit == .weekday
            ? String(localized: "月曜から金曜まで繰り返します。完了にすると、次の平日の分が自動で作られます。")
            : String(localized: "完了にすると、次回分が自動で作られます。")
    }
}
