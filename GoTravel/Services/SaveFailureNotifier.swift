import UIKit

/// 端末への保存に失敗したときに、画面で知らせる（4.4.1）。
///
/// 4.4 までは保存に失敗しても黙っていたため、入れたつもりの予定が、アプリを閉じると消えていた。
/// いちばん多い理由は iPhone の空き容量が無いこと。
/// 保存するところは60か所以上あるので、1つずつではなく `CoreDataManager.saveContext()` からここに集める。
/// 入れた内容はアプリが動いているあいだは残っているので、空きを作ってから保存し直せば失われない
@MainActor
final class SaveFailureNotifier {
    static let shared = SaveFailureNotifier()

    /// 続けて失敗したときに、何度も出さない間隔
    nonisolated static let quietInterval: TimeInterval = 60

    private var lastShownAt: Date?
    private var isShowing = false
    /// 開発者に送った理由。同じ理由を何度も送らないため
    private var reportedCodes = Set<String>()

    private init() {}

    func report(_ failure: StoreLoadFailure, now: Date = Date()) {
        if reportedCodes.insert(failure.shortCode).inserted {
            DiagnosticsReporter.shared.report(failure.saveDiagnosticText)
        }
        guard !isShowing, Self.shouldShow(lastShownAt: lastShownAt, now: now) else { return }
        isShowing = true
        lastShownAt = now
        // 保存と同時にシートを閉じる画面が多い。閉じ終わるのを待ってから出す
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            show(failure)
        }
    }

    nonisolated static func shouldShow(lastShownAt: Date?, now: Date) -> Bool {
        guard let lastShownAt else { return true }
        return now.timeIntervalSince(lastShownAt) >= quietInterval
    }

    private func show(_ failure: StoreLoadFailure) {
        let alert = UIAlertController(title: String(localized: "保存できませんでした"),
                                      message: failure.saveMessage, preferredStyle: .alert)
        let retry = UIAlertAction(title: String(localized: "もう一度保存する"), style: .default) { [weak self] _ in
            self?.isShowing = false
            // 押したのにまた失敗したら、間を空けずにもう一度知らせる
            self?.lastShownAt = nil
            CoreDataManager.shared.saveContext()
        }
        alert.addAction(UIAlertAction(title: String(localized: "閉じる"), style: .cancel) { [weak self] _ in
            self?.isShowing = false
        })
        alert.addAction(retry)
        alert.preferredAction = retry
        guard TopViewController.present(alert) else {
            // 出せる画面が無かった（裏にいるときなど）。次に失敗したときに出す
            isShowing = false
            lastShownAt = nil
            return
        }
    }
}

extension StoreLoadFailure {
    /// 保存できなかったときの案内
    var saveMessage: String {
        looksLikeLowStorage
            ? String(localized: "\(DeviceWord.name) の空き容量が足りません。いま入れた内容は、アプリを閉じると消えることがあります。設定の「一般」→「\(DeviceWord.name)ストレージ」で空きを作ってから、もう一度保存してください。")
            : String(localized: "いま入れた内容は、アプリを閉じると消えることがあります。少し待ってから、もう一度保存してください。")
    }

    /// 開発者に送る文（個人の情報は入れない）
    var saveDiagnosticText: String {
        var lines = ["■ 保存できなかった", "エラー: \(domain) \(code)"]
        lines += underlying.map { "元のエラー: \($0)" }
        if let availableCapacity { lines.append("空き容量: \(Self.capacityLabel(availableCapacity))") }
        return lines.joined(separator: "\n")
    }
}

/// いま一番上に出ている画面。どの画面からでも出す知らせ（保存の失敗・通知の許可）に使う
@MainActor
enum TopViewController {
    static var current: UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// 出せたら true。ほかのアラートが出ているときは重ねない
    @discardableResult
    static func present(_ alert: UIAlertController) -> Bool {
        guard let top = current, !(top is UIAlertController), top.view.window != nil else { return false }
        top.present(alert, animated: true)
        return true
    }
}
