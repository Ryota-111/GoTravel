import WidgetKit
import SwiftUI

@main
struct GoTravelWidgetBundle: WidgetBundle {
    var body: some Widget {
        GoTravelWidget()
        // 旅行中のライブアクティビティ（ロック画面・Dynamic Island・Apple Watch）
        TravelLiveActivityWidget()
        // 「予定を入れる」（4.4。コントロールセンター・アクションボタン）
        AddPlanControl()
    }
}
