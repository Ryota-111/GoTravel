import UIKit
import UserNotifications

/// 通知の許可を、はじめて通知が要るとき（旅行・予定・やることを作ったとき）に、理由を添えて聞く（4.4.1）。
///
/// 4.4 まではアプリを初めて開いた瞬間に、何の通知かも分からないまま聞いていた。断ると設定アプリからしか直せない。
/// 前から使っている人にはもう聞いてあるので、何も出ない
@MainActor
final class NotificationPermissionPrompt {
    static let shared = NotificationPermissionPrompt()

    /// 許可されたとき。それまでに作った旅行や予定の通知を入れる合図（`MainTabView`）
    nonisolated static let granted = Notification.Name("NotificationPermissionPrompt.granted")

    /// 「あとで」を押したら、しばらく聞かない
    nonisolated static let quietInterval: TimeInterval = 60 * 60 * 24 * 7
    private let postponedKey = "NotificationPermissionPostponedAt"
    private var isAsking = false

    private init() {}

    /// 通知を入れるたびに呼ぶ。まだ聞いていなければ聞く
    func askIfNeeded() {
        guard !isAsking,
              Self.shouldAsk(postponedAt: UserDefaults.standard.object(forKey: postponedKey) as? Date, now: Date()) else { return }
        isAsking = true
        Task {
            defer { isAsking = false }
            guard await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined else { return }
            // 起動の画面が終わり、作る画面が閉じてから
            await LaunchIntroGate.shared.waitUntilFinished()
            try? await Task.sleep(for: .seconds(1))
            await ask()
        }
    }

    nonisolated static func shouldAsk(postponedAt: Date?, now: Date) -> Bool {
        guard let postponedAt else { return true }
        return now.timeIntervalSince(postponedAt) >= quietInterval
    }

    /// 答えるまで待つ。出せる画面が無ければ何もせず、次に通知を入れるときに聞く
    private func ask() async {
        let wants: Bool? = await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: String(localized: "旅行や予定の前に、お知らせしますか？"),
                message: String(localized: "旅行の1週間前と前日、予定の前などに通知します。予定ごとに、いつ知らせるかも選べます。"),
                preferredStyle: .alert)
            let yes = UIAlertAction(title: String(localized: "知らせてもらう"), style: .default) { _ in continuation.resume(returning: true) }
            alert.addAction(UIAlertAction(title: String(localized: "あとで"), style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(yes)
            alert.preferredAction = yes
            if !TopViewController.present(alert) { continuation.resume(returning: nil) }
        }
        switch wants {
        case true?:
            let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            if allowed { NotificationCenter.default.post(name: Self.granted, object: nil) }
        case false?:
            UserDefaults.standard.set(Date(), forKey: postponedKey)
        case nil:
            break
        }
    }
}
