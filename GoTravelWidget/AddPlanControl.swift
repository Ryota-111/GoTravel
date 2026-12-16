import AppIntents
import SwiftUI
import WidgetKit

/// 「予定を入れる」のコントロール（4.4）。
///
/// コントロールセンター・ロック画面・アクションボタン（設定 → アクションボタン → コントロール）に置ける。
/// 押すと Travory が開き、カレンダーのすぐ作る画面が出る（travory://add）
struct AddPlanControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gmail.taismryotasis.Travory.addPlan") {
            ControlWidgetButton(action: OpenQuickAddIntent()) {
                Label("予定を入れる", systemImage: "calendar.badge.plus")
            }
        }
        .displayName("予定を入れる")
        .description("Travory を開いて、予定をすぐ作る画面を出します。")
    }
}

/// コントロールから Travory のすぐ作る画面を開く
struct OpenQuickAddIntent: AppIntent {
    static let title: LocalizedStringResource = "予定を入れる"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "travory://add")!))
    }
}
