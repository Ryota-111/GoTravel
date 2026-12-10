import Testing
import SwiftUI
import UIKit
@testable import GoTravel

/// 表紙の写真を敷いたウィジェット（4.2）を画像に描いて、見た目を確かめる。
/// 書き出し先のフォルダーを環境変数 TRAVORY_WIDGET_SHOTS で渡したときだけ動く
@MainActor
struct WidgetPhotoShotTests {
    nonisolated static var folder: String? { ProcessInfo.processInfo.environment["TRAVORY_WIDGET_SHOTS"] }

    private func snapshot(ongoing: Bool, longTitle: Bool) -> WidgetSnapshot {
        let now = Date()
        let cal = Calendar.current
        var s = WidgetSnapshot()
        s.travelTitle = longTitle ? "オランダとベルギーをめぐる春の花と運河の旅" : "オランダ 春の旅"
        s.travelDestination = "アムステルダム"
        let start = ongoing ? cal.date(byAdding: .day, value: -1, to: now)! : cal.date(byAdding: .day, value: 12, to: now)!
        let end = cal.date(byAdding: .day, value: 4, to: start)!
        s.travelStartDate = start; s.travelEndDate = end
        s.travelStartDayKey = DayKey.string(for: start); s.travelEndDayKey = DayKey.string(for: end)
        s.travelCoverVersion = "x"
        let t = { (h: Int) in cal.date(bySettingHour: h, minute: 30, second: 0, of: now)! }
        let items = [("アンネ・フランクの家", "Prinsengracht 263", 10), ("運河クルーズ", "中央駅前の乗り場", 13),
                     ("ライクスミュージアム", "Museumstraat 1", 15), ("夕食 レストラン", nil, 19)]
        if ongoing {
            s.travelScheduleItems = items.map { WidgetSnapshot.Item(id: $0.0, date: now, time: t($0.2), title: $0.0, subtitle: $0.1) }
        } else {
            s.upcomingPlans = [WidgetSnapshot.Item(id: "a", date: now, time: t(19), title: "ジム", subtitle: nil),
                               WidgetSnapshot.Item(id: "b", date: cal.date(byAdding: .day, value: 1, to: now), time: nil, title: "歯医者の予約を取る", subtitle: nil),
                               WidgetSnapshot.Item(id: "c", date: cal.date(byAdding: .day, value: 5, to: now), time: t(10), title: "友だちとランチ", subtitle: "表参道"),
                               WidgetSnapshot.Item(id: "d", date: cal.date(byAdding: .day, value: 8, to: now), time: t(18), title: "美容院", subtitle: nil)]
        }
        return s
    }

    private func render<V: View>(_ view: V, background: some View, size: CGSize, name: String) throws {
        let framed = ZStack {
            background
            view.padding(16)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: framed)
        renderer.scale = 3
        let data = try #require(renderer.uiImage?.pngData())
        try data.write(to: URL(fileURLWithPath: Self.folder!).appendingPathComponent(name + ".png"))
    }

    @Test(.enabled(if: folder != nil)) func shots() throws {
        let cover = UIImage(contentsOfFile: "/private/tmp/claude-501/-Users-ryotafujitsuka-Library-Mobile-Documents-com-apple-CloudDocs-SwiftUI-GoTravel/6dc18b45-6c95-4751-8c6c-244c09707c48/scratchpad/cover.jpg")
        let large = CGSize(width: 364, height: 382), medium = CGSize(width: 364, height: 170)
        for (ongoing, long, name) in [(false, false, "upcoming"), (true, true, "ongoing_long")] {
            let s = snapshot(ongoing: ongoing, longTitle: long)
            try render(WidgetPhotoLarge(snapshot: s, referenceDate: Date()), background: WidgetCoverBackground(image: cover), size: large, name: "large_" + name)
            try render(WidgetPhotoMedium(snapshot: s, referenceDate: Date()), background: WidgetCoverBackground(image: cover, darkensLeading: true), size: medium, name: "medium_" + name)
        }
        for (ongoing, long, name) in [(false, false, "upcoming"), (false, true, "upcoming_long"), (true, true, "ongoing_long")] {
            try render(WidgetPhotoSmall(snapshot: snapshot(ongoing: ongoing, longTitle: long), referenceDate: Date()),
                       background: WidgetCoverBackground(image: cover), size: CGSize(width: 170, height: 170), name: "small_" + name)
        }
        let s = snapshot(ongoing: false, longTitle: false)
        try render(WidgetPhotoSmall(snapshot: s, referenceDate: Date()), background: WidgetCoverBackground(image: nil),
                   size: CGSize(width: 170, height: 170), name: "small_nocover")
        try render(WidgetPhotoMedium(snapshot: s, referenceDate: Date()), background: WidgetCoverBackground(image: nil, darkensLeading: true),
                   size: medium, name: "medium_nocover")
        let on = snapshot(ongoing: true, longTitle: false)
        try render(WidgetPhotoSmall(snapshot: on, referenceDate: Date()), background: WidgetCoverBackground(image: nil),
                   size: CGSize(width: 170, height: 170), name: "small_nocover_ongoing")
        try render(WidgetPhotoMedium(snapshot: on, referenceDate: Date()), background: WidgetCoverBackground(image: nil, darkensLeading: true),
                   size: medium, name: "medium_nocover_ongoing")
        try render(WidgetPhotoLarge(snapshot: on, referenceDate: Date()), background: WidgetCoverBackground(image: nil),
                   size: large, name: "large_nocover_ongoing")
        try render(WidgetPhotoLarge(snapshot: s, referenceDate: Date()), background: WidgetCoverBackground(image: nil), size: large, name: "large_nocover")
    }
}
