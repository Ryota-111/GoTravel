import AppIntents
import SwiftUI
import WidgetKit

/// 「予定を入れる」のコントロール（4.4）。
///
/// コントロールセンター・ロック画面・アクションボタン（設定 → アクションボタン → コントロール）に置ける。
/// 押すと Travory が開き、「明日15時 歯医者」のように1行で入れる画面が出る（`OpenQuickAddIntent`。アプリとの共有ファイル）
struct AddPlanControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.gmail.taismryotasis.Travory.addPlan") {
            ControlWidgetButton(action: OpenQuickAddIntent()) {
                Label("予定を入れる", systemImage: "calendar.badge.plus")
            }
        }
        .displayName("予定を入れる")
        .description("Travory を開いて、1行で予定を入れる画面を出します。")
    }
}
