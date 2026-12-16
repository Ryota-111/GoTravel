import AppIntents
import Combine
import Foundation

// アプリとウィジェットの両方に入れるファイル（`GoTravelWidgetExtension` の membershipExceptions）。
// コントロールのボタンが使う intent は、アプリの中でも動かせるよう両方に要る

/// 外から「予定を入れる」を開くとき（4.4）。コントロールやアクションボタン、travory://add から
@MainActor
final class QuickAddInbox: ObservableObject {
    static let shared = QuickAddInbox()
    @Published var isPending = false

    static func handles(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "travory" && url.host?.lowercased() == "add"
    }
}

/// 「予定を入れる」のコントロールが押されたとき。Travory を開いて、カレンダーの1行で入れる画面を出す。
///
/// 最初はウィジェットの中だけに置いて travory://add を開かせていたが、実機のアクションボタンで押しても何も起きなかった。
/// `openAppWhenRun` でアプリを前に出し、アプリの中で受け取り箱に入れる
struct OpenQuickAddIntent: AppIntent {
    static let title: LocalizedStringResource = "予定を入れる"
    static let description = IntentDescription("Travory を開いて、1行で予定を入れる画面を出します。")
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickAddInbox.shared.isPending = true
        return .result()
    }
}
