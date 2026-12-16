import SwiftUI
import UserNotifications

// MARK: - 選び方の共通部分

extension PlanReminder {
    /// 1行にまとめた設定内容。件数だけだと何が鳴るのか分からないので、1つなら名前をそのまま出す
    static func summary(_ reminders: [PlanReminder]) -> String {
        switch reminders.count {
        case 0:  return String(localized: "なし")
        case 1:  return reminders[0].displayName
        default: return String(localized: "\(reminders.count)件")
        }
    }

    /// 1つ入れたり外したりした結果。並びは選んだ順ではなく鳴る順にする
    static func toggling(_ reminder: PlanReminder, in reminders: [PlanReminder]) -> [PlanReminder] {
        var set = Set(reminders)
        if set.contains(reminder) { set.remove(reminder) } else { set.insert(reminder) }
        return allCases.filter { set.contains($0) }
    }
}

/// 予定を作るときに選ぶ通知（4.4）。
///
/// 今までは作るときは「通知の初期設定」がそのまま入り、変えるには作ったあとで予定を開き直すしかなかった。
/// ほかのカレンダーのように、作る画面で鳴らすものを選べるようにする。
/// 選んだ内容は予定に残り、あとから予定の画面でも変えられる
struct ReminderPicker: View {
    /// 選んでいる通知（時刻が無いと選べないものが入っていてもよい。鳴らすときに外れる）
    let selection: [PlanReminder]
    let options: [PlanReminder]
    /// 時刻が無いせいで、時刻から数える通知を出せていないか
    let isMissingTime: Bool
    let onToggle: (PlanReminder) -> Void
    let textColor: Color
    let fillColor: Color
    let fieldColor: Color
    var height: CGFloat = 42
    var cornerRadius: CGFloat = AppRadius.medium

    @State private var isDenied = false

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(options) { reminder in
                    let isSelected = selection.contains(reminder)
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { onToggle(reminder) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isSelected ? "bell.fill" : "bell")
                                .font(.system(size: 11, weight: .bold))
                            Text(reminder.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundColor(isSelected ? .white : textColor.opacity(0.7))
                        .padding(.horizontal, 8)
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

            Text(isMissingTime
                 ? String(localized: "開始時刻を設定すると、「1時間前」などの通知も選べます。ひとつも選ばなければ通知しません。")
                 : String(localized: "ひとつも選ばなければ通知しません。"))
                .font(.system(size: 12))
                .foregroundColor(textColor.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)

            if isDenied && selection.contains(where: options.contains) {
                NotificationsOffNote(textColor: textColor, tint: fillColor)
            }
        }
        .task { isDenied = await NotificationsOffNote.isDenied() }
    }
}

/// 端末の設定で通知が切られているときの注意。選んでも鳴らないことを、選んだその場で伝える
struct NotificationsOffNote: View {
    let textColor: Color
    let tint: Color

    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "bell.slash")
                .font(.system(size: 11, weight: .bold))
            Text("iPhone の設定で Travory の通知がオフになっています。")
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("設定を開く") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(tint)
        }
        .foregroundColor(textColor.opacity(0.6))
    }
}
