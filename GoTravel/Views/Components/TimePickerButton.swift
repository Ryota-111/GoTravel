import SwiftUI

/// 時刻を押すと、キーボードを閉じてから、下から「完了」の付いた時刻の選び（くるくる回す形）を出す（4.2）。
///
/// それまでの `.datePickerStyle(.compact)` は、押すと数字のキーボードが出て、確定のボタンが無く、
/// 予定名を打っていたキーボードも出たままで入れにくかった（ご意見から）
struct TimePickerButton: View {
    @Binding var time: Date
    /// どこの時計で時:分を出し入れするか。海外の予定では予定の時間帯
    var timeZone: TimeZone = .current
    let tint: Color
    /// 選ぶ画面の見出し（「時刻」「終わり」など）
    var title = String(localized: "時刻")

    @State private var showsPicker = false

    var body: some View {
        Button {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            showsPicker = true
        } label: {
            Text(Self.text(time, in: timeZone))
                .font(.body.monospacedDigit())
                .foregroundColor(tint)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(title) \(Self.text(time, in: timeZone))"))
        .accessibilityHint(Text("押すと時刻を選べます"))
        .sheet(isPresented: $showsPicker) {
            TimePickerSheet(time: $time, timeZone: timeZone, tint: tint, title: title)
                .presentationDetents([.height(320)])
                .presentationDragIndicator(.visible)
        }
    }

    static func text(_ time: Date, in zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.timeZone = zone
        formatter.dateFormat = AppLanguage.dateFormat("H:mm", template: "jmm")
        return formatter.string(from: time)
    }
}

/// 下から出す時刻の選び。「完了」で閉じる（下に引いて閉じても、回した時刻はそのまま入る）
private struct TimePickerSheet: View {
    @Binding var time: Date
    let timeZone: TimeZone
    let tint: Color
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("完了")
                        .font(.headline)
                        .foregroundColor(tint)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                .environment(\.timeZone, timeZone)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
    }
}
