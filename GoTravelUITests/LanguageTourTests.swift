import XCTest

/// 英語にしたときの見え方を確かめるため、主な画面を順に開いてスクリーンショットを撮る（4.1）。
///
/// `TOUR_DIR` があるときだけ動く（ふだんのテストでは飛ばす）。言語は `TOUR_ARGS` で渡す
/// （例：`-AppleLanguages (en) -AppleLocale en_US`）。ボタンは英語と日本語のどちらの名前でも探すので、
/// 日本語のまま撮って見比べることもできる
final class LanguageTourTests: XCTestCase {

    private var directory: URL?

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let path = ProcessInfo.processInfo.environment["TOUR_DIR"], !path.isEmpty else {
            throw XCTSkip("TOUR_DIR が無いので撮らない")
        }
        directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory!, withIntermediateDirectories: true)
    }

    private func launch(_ more: [String] = [], seenWhatsNew: String = "4.1") -> XCUIApplication {
        let extra = (ProcessInfo.processInfo.environment["TOUR_ARGS"] ?? "").split(separator: " ").map(String.init) + more
        let app = XCUIApplication()
        app.launchArguments = ["-TravoryEmptyDataMode", "-TravoryDemoData", "-TravoryDemoShared", "-appleSignInUserId", "demo",
                               "-hasCompletedOnboarding", "YES", "-lastShownWhatsNewVersion", seenWhatsNew,
                               "-TabSwipePromptState", "done", "-TravoryInitialTab", "0",
                               "-calendarShareTipDismissed", "YES", "-TravoryProPreview", "YES",
                               "-ReviewLastRequestedAt", "<date>2099-01-01T00:00:00Z</date>"] + extra
        app.launch()
        if !app.tabBars.firstMatch.waitForExistence(timeout: 8) {
            app.launch()
            _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        }
        sleep(2)
        return app
    }

    private func shot(_ name: String) {
        guard let directory else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }

    /// 名前（英語・日本語のどちらか）が一致する、画面に見えている要素を押す
    @discardableResult
    private func tap(_ app: XCUIApplication, _ names: [String], contains: Bool = false, wait: UInt32 = 2) -> Bool {
        for attempt in 0..<4 {
            for name in names {
                let predicate = contains ? NSPredicate(format: "label CONTAINS %@", name) : NSPredicate(format: "label == %@", name)
                for query in [app.buttons, app.staticTexts, app.cells, app.otherElements] {
                    let element = query.matching(predicate).firstMatch
                    if element.waitForExistence(timeout: attempt == 0 ? 1.5 : 0.3),
                       element.isHittable,
                       app.windows.firstMatch.frame.insetBy(dx: 4, dy: 4).contains(element.frame) {
                        element.tap()
                        sleep(wait)
                        return true
                    }
                }
            }
            app.windows.firstMatch.swipeUp()
        }
        return false
    }

    private func openTab(_ app: XCUIApplication, _ names: [String]) {
        for name in names {
            let tab = app.tabBars.buttons[name]
            if tab.waitForExistence(timeout: 2) { tab.tap(); sleep(3); return }
        }
    }

    private func scrollShot(_ app: XCUIApplication, _ name: String, pages: Int) {
        shot(name)
        let window = app.windows.firstMatch
        for i in 1...max(pages, 1) where pages > 0 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
            sleep(2)
            shot("\(name)_\(i)")
        }
    }

    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.firstMatch
        if button.exists, button.isHittable { button.tap() } else {
            tap(app, ["Back", "戻る", "Close", "閉じる", "Cancel", "キャンセル", "Done", "完了"], wait: 1)
        }
        sleep(2)
    }

    private func dismissSheet(_ app: XCUIApplication) {
        if !tap(app, ["Close", "閉じる", "Cancel", "キャンセル", "Done", "完了"], wait: 2) {
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            sleep(2)
        }
    }

    /// 4.1 の新機能のお知らせ（前に見たのを 4.0 にして出す）
    @MainActor
    func testWhatsNew() {
        let app = launch(seenWhatsNew: "4.0")
        sleep(2)
        shot("w01_whats_new")
    }

    /// 計画タブ・旅行計画の各タブ・新しく作る画面
    @MainActor
    func testPlansTour() {
        let app = launch()
        scrollShot(app, "p01_home", pages: 2)
        app.windows.firstMatch.swipeDown(); app.windows.firstMatch.swipeDown(); sleep(1)

        // 新しい旅行計画
        if tap(app, ["Add Trip", "旅行計画を追加", "New Trip", "新しい旅行計画"], wait: 3) {
            shot("p02_add_trip")
            dismissSheet(app)
        }

        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if trip.waitForExistence(timeout: 5) { trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        sleep(4)
        for (name, labels) in [("p03_map", ["Map", "地図"]), ("p04_lists", ["Lists", "リスト"]),
                               ("p05_bookings", ["Bookings", "予約確認"]), ("p06_costs", ["Costs", "費用"])] {
            tap(app, labels, wait: 4)
            scrollShot(app, name, pages: 1)
        }
        tap(app, ["Itinerary", "日程"], wait: 3)
        // 予定を足す画面
        if tap(app, ["Add", "追加"], wait: 3) {
            shot("p07_add_schedule")
            dismissSheet(app)
        }
        // 予定の詳細
        if tap(app, ["レンタカーを借りる"], contains: true, wait: 3) {
            scrollShot(app, "p08_schedule_detail", pages: 1)
            dismissSheet(app)
        }
        // 共有の画面
        let share = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Share' OR label CONTAINS '共有'")).firstMatch
        if share.waitForExistence(timeout: 2) {
            share.tap(); sleep(3)
            shot("p09_share")
            dismissSheet(app)
        }
    }

    /// 費用の画面で予算を決める（4.1）。決める前・入れているところ・決めたあと
    @MainActor
    func testBudgetTour() {
        let app = launch()
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if trip.waitForExistence(timeout: 5) { trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        sleep(4)
        tap(app, ["Costs", "費用"], wait: 4)
        shot("b01_before")
        if tap(app, ["予算を決める", "Set a budget"], contains: true, wait: 2) {
            app.typeText("150000")
            shot("b02_prompt")
            let set = app.alerts.buttons.matching(NSPredicate(format: "label == '決める' OR label == 'Set'")).firstMatch
            if set.waitForExistence(timeout: 2) { set.tap() }
            sleep(2)
        }
        shot("b03_after")
        if tap(app, ["予算を直す", "Edit budget"], contains: true, wait: 2) {
            shot("b04_edit")
            let cancel = app.alerts.buttons.matching(NSPredicate(format: "label == 'キャンセル' OR label == 'Cancel'")).firstMatch
            if cancel.exists { cancel.tap() }
        }
    }

    /// カレンダー・場所保存・思い出
    @MainActor
    func testOtherTabsTour() {
        let app = launch()
        openTab(app, ["Calendar", "カレンダー"])
        scrollShot(app, "c01_calendar", pages: 1)
        if tap(app, ["Add Plan", "予定を追加"], wait: 3) {
            shot("c02_add_plan")
            dismissSheet(app)
        }

        openTab(app, ["Saved Places", "場所保存"])
        scrollShot(app, "s01_places", pages: 1)

        openTab(app, ["Memories", "思い出"])
        scrollShot(app, "m01_memories", pages: 2)
    }

    /// プロフィールと、その中の設定・診断・アカウントの画面
    @MainActor
    func testProfileTour() {
        let app = launch()
        let profile = app.buttons.matching(NSPredicate(format: "label == 'Profile' OR label == 'プロフィール'")).firstMatch
        if profile.waitForExistence(timeout: 3) { profile.tap() }
        sleep(3)
        scrollShot(app, "r01_profile", pages: 3)

        let screens: [(String, [String])] = [
            ("r02_theme", ["Theme & Controls", "テーマ・操作"]),
            ("r03_notifications", ["Default Notifications", "通知の初期設定"]),
            ("r04_iphone_calendar", ["iPhone Calendar", "iPhone のカレンダー"]),
            ("r05_directions", ["Directions App", "経路案内のアプリ"]),
            ("r06_time_zone", ["Time zone where you live", "住んでいる地域の時間帯"]),
            ("r07_export", ["Export & Import", "書き出し・読み込み"]),
            ("r08_help", ["Help & Feedback", "ヘルプ・ご意見"]),
            ("r09_support", ["Support the Developer", "開発者を応援する"]),
            ("r10_account", ["Account", "アカウント管理"]),
        ]
        for (name, labels) in screens {
            app.windows.firstMatch.swipeDown(); app.windows.firstMatch.swipeDown()
            if tap(app, labels, contains: true, wait: 3) {
                scrollShot(app, name, pages: 1)
                back(app)
            }
        }
    }
}
