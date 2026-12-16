import Combine
import Foundation

/// 外から「予定を入れる」を開くとき（4.4。コントロールセンターやアクションボタンの「予定を入れる」→ travory://add）
@MainActor
final class QuickAddInbox: ObservableObject {
    static let shared = QuickAddInbox()
    @Published var isPending = false

    static func handles(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "travory" && url.host?.lowercased() == "add"
    }
}
