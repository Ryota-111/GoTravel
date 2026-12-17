import XCTest

/// 「Travory でできること」（4.4）の映像を撮るための操作。
///
/// `PreviewRecordingTests` と同じく、録画はシミュレーターの `simctl io recordVideo` で外から撮り、
/// テストは操作だけをする。見せたい操作の始まりと終わりの時刻を `TOUR_DIR/<機能>.start` `.end` に書き、
/// 録画をそこで切り出す。`TOUR_DIR` が無ければ何もしないので、ふだんのテストでは動かない。
/// 機能の名前（`FeatureTourItem.id`）と、ここの `mark` の名前をそろえる
final class FeatureTourRecordingTests: XCTestCase {

    private var directory: URL?

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let path = ProcessInfo.processInfo.environment["TOUR_DIR"], !path.isEmpty else {
            throw XCTSkip("TOUR_DIR が無いので撮らない")
        }
        directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory!, withIntermediateDirectories: true)
    }

    private func launch(_ more: [String] = []) -> XCUIApplication {
        let extra = (ProcessInfo.processInfo.environment["TOUR_ARGS"] ?? "").split(separator: " ").map(String.init) + more
        let app = XCUIApplication()
        app.launchArguments = ["-TravoryEmptyDataMode", "-TravoryDemoData", "-appleSignInUserId", "demo",
                               "-hasCompletedOnboarding", "YES", "-lastShownWhatsNewVersion", ProcessInfo.processInfo.environment["TOUR_VERSION"] ?? "4.4",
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

    private func mark(_ name: String, _ suffix: String) {
        guard let directory else { return }
        let text = String(format: "%.3f", Date().timeIntervalSince1970)
        try? text.write(to: directory.appendingPathComponent("\(name).\(suffix)"), atomically: true, encoding: .utf8)
    }

    /// 確かめるための画面写真（`TOUR_SNAP` があるときだけ）
    private func snap(_ name: String) {
        guard let directory, ProcessInfo.processInfo.environment["TOUR_SNAP"] != nil else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: directory.appendingPathComponent("snap_\(name).png"))
    }

    private func openTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 3) { tab.tap() }
        sleep(2)
    }

    /// 文字で探して押す（画面の中に見えているものだけ）
    @discardableResult
    private func tap(_ app: XCUIApplication, _ text: String, exact: Bool = false, wait: UInt32 = 1) -> Bool {
        let predicate = exact ? NSPredicate(format: "label == %@", text) : NSPredicate(format: "label CONTAINS %@", text)
        for query in [app.buttons, app.staticTexts, app.cells] {
            let element = query.matching(predicate).firstMatch
            if element.waitForExistence(timeout: 2),
               app.windows.firstMatch.frame.insetBy(dx: 2, dy: 2).contains(element.frame) {
                element.tap()
                sleep(wait)
                return true
            }
        }
        return false
    }

    private func openTrip(_ app: XCUIApplication, _ name: String) {
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        for _ in 0..<3 where !(trip.exists && app.windows.firstMatch.frame.contains(trip.frame)) {
            app.scrollViews.firstMatch.swipeLeft()
            sleep(1)
        }
        if trip.waitForExistence(timeout: 5) {
            trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        sleep(3)
    }

    /// 画面の上下になぞる（y は 0〜1）
    private func drag(_ app: XCUIApplication, from: CGFloat, to: CGFloat, x: CGFloat = 0.5, hold: TimeInterval = 0.05) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
            .press(forDuration: hold, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)))
        sleep(1)
    }

    private func allowPhotos(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for root in [springboard, app] {
            for label in ["フルアクセスを許可", "Allow Full Access"] {
                let button = root.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
                if button.waitForExistence(timeout: 4) { button.tap(); sleep(2); return }
            }
        }
    }

    private func type(_ app: XCUIApplication, _ text: String) {
        for character in text {
            app.typeText(String(character))
            usleep(70_000)
        }
    }

    // MARK: - 計画を立てる

    @MainActor
    func testTrip() {
        let app = launch()
        mark("trip", "start")
        sleep(1)
        let add = app.buttons.matching(NSPredicate(format: "label == '旅行計画を追加' AND identifier == 'plus'")).firstMatch
        if add.waitForExistence(timeout: 3) { add.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        sleep(2)
        type(app, "金沢 冬の旅")
        sleep(1)
        tap(app, "次へ", exact: true, wait: 2)
        type(app, "金沢")
        sleep(2)
        snap("trip_dest")
        tap(app, "次へ", exact: true, wait: 2)
        snap("trip_date")
        tap(app, "次へ", exact: true, wait: 2)
        snap("trip_cover")
        tap(app, "保存", exact: true, wait: 3)
        snap("trip_saved")
        openTrip(app, "金沢 冬の旅")
        sleep(2)
        mark("trip", "end")
    }

    @MainActor
    func testSchedule() {
        let app = launch()
        openTrip(app, "沖縄 3泊4日")
        mark("schedule", "start")
        sleep(2)
        drag(app, from: 0.8, to: 0.45)
        sleep(1)
        let gap = app.buttons.matching(NSPredicate(format: "label == '次の予定までの移動手段を選ぶ'")).firstMatch
        if gap.waitForExistence(timeout: 3) { gap.tap(); sleep(2) }
        snap("schedule_menu")
        tap(app, "電車", exact: true, wait: 2)
        drag(app, from: 0.35, to: 0.8)
        tap(app, "地図", exact: true, wait: 5)
        snap("schedule_map")
        mark("schedule", "end")
    }

    @MainActor
    func testReservation() {
        let app = launch()
        openTrip(app, "沖縄 3泊4日")
        mark("reservation", "start")
        tap(app, "予約確認", exact: true, wait: 2)
        tap(app, "予約を追加", wait: 2)
        tap(app, "予約メール・画像から取り込む", wait: 2)
        let editor = app.textViews.firstMatch
        if editor.waitForExistence(timeout: 5) {
            editor.tap()
            sleep(1)
            editor.typeText("ご予約ありがとうございます。\nホテル名：ホテル ミナモ恩納\nチェックイン：2026年12月10日（木）15:00\nチェックアウト：2026年12月12日（土）11:00\n予約番号：MN-482913\nお支払い金額：42,000円")
            sleep(2)
        }
        let title = app.navigationBars.staticTexts["予約を取り込む"]
        if title.exists { title.tap() }
        if app.keyboards.count > 0 { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap() }
        sleep(1)
        let read = app.buttons.matching(NSPredicate(format: "label == '読み取る'")).firstMatch
        if read.waitForExistence(timeout: 3) { read.tap() }
        sleep(6)
        snap("reservation_result")
        drag(app, from: 0.8, to: 0.4)
        sleep(2)
        mark("reservation", "end")
    }

    @MainActor
    func testAi() {
        let app = launch()
        openTrip(app, "京都 紅葉めぐり")
        mark("ai", "start")
        let add = app.buttons.matching(NSPredicate(format: "label == '追加'")).firstMatch
        if add.waitForExistence(timeout: 3) { add.tap() }
        sleep(2)
        tap(app, "AI と一緒に作る", wait: 3)
        snap("ai_options")
        drag(app, from: 0.75, to: 0.4)
        sleep(1)
        drag(app, from: 0.4, to: 0.75)
        tap(app, "文章を入力する", wait: 2)
        _ = app.navigationBars["旅程を取り込む"].waitForExistence(timeout: 5)
        let editor = app.textViews.allElementsBoundByIndex.last { $0.isHittable } ?? app.textViews.firstMatch
        if editor.exists {
            editor.tap()
            sleep(1)
            editor.typeText("### 1日目\n- **9:00** 清水寺：朝の空いている時間に\n- **11:30** 二年坂・三年坂を散策\n- **13:00** 湯豆腐ランチ\n\n### 2日目\n- 9:00〜10:30 伏見稲荷大社\n- 12:00 錦市場で食べ歩き")
            sleep(1)
        }
        tap(app, "完了", wait: 1)
        let read = app.buttons.matching(NSPredicate(format: "label == '読み取る'")).firstMatch
        if read.waitForExistence(timeout: 3) { read.tap() }
        sleep(3)
        snap("ai_preview")
        let go = app.buttons.matching(NSPredicate(format: "label ENDSWITH '件を日程に入れる'")).firstMatch
        if go.waitForExistence(timeout: 3) { go.tap() }
        sleep(4)
        mark("ai", "end")
    }

    @MainActor
    func testLists() {
        let app = launch()
        openTrip(app, "沖縄 3泊4日")
        mark("lists", "start")
        tap(app, "リスト", exact: true, wait: 3)
        snap("lists")
        // 項目のチェックを2つ押す
        let checks = app.buttons.matching(NSPredicate(format: "label CONTAINS 'チェック' OR label CONTAINS '用意'"))
        for index in 0..<min(2, checks.count) {
            let element = checks.element(boundBy: index)
            if element.isHittable { element.tap(); sleep(1) }
        }
        sleep(1)
        tap(app, "お土産", wait: 3)
        tap(app, "やりたいこと", wait: 3)
        mark("lists", "end")
    }

    @MainActor
    func testShare() {
        let app = launch(["-TravoryDemoShared"])
        openTrip(app, "沖縄 3泊4日")
        mark("share", "start")
        // 共有中の旅行では、ボタンの名前が共有の様子になるので、位置で押す（右上の右から2つめ）
        let edit = app.buttons.matching(NSPredicate(format: "label == '編集' AND identifier == 'pencil'")).firstMatch
        if edit.waitForExistence(timeout: 3) {
            edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5 - 50 / edit.frame.width, dy: 0.5)).tap()
        }
        sleep(4)
        snap("share")
        drag(app, from: 0.75, to: 0.4)
        sleep(2)
        mark("share", "end")
    }

    // MARK: - お金

    @MainActor
    func testMoney() {
        let app = launch()
        openTrip(app, "沖縄 3泊4日")
        mark("money", "start")
        tap(app, "費用", exact: true, wait: 3)
        snap("money")
        drag(app, from: 0.8, to: 0.4)
        sleep(1)
        drag(app, from: 0.8, to: 0.4)
        sleep(1)
        drag(app, from: 0.8, to: 0.4)
        sleep(2)
        snap("money_end")
        mark("money", "end")
    }

    // MARK: - カレンダー

    @MainActor
    func testCalendar() {
        let app = launch()
        openTab(app, "カレンダー")
        mark("calendar", "start")
        sleep(1)
        let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '2026/12/11'")).firstMatch
        if day.waitForExistence(timeout: 3) { day.tap(); sleep(2) }
        let day2 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '2026/12/15'")).firstMatch
        if day2.exists { day2.tap(); sleep(2) }
        app.buttons["カレンダーの表示"].firstMatch.tap()
        sleep(1)
        snap("calendar_menu")
        tap(app, "週の時間割で見る", exact: true, wait: 3)
        snap("calendar_week")
        app.buttons["カレンダーの表示"].firstMatch.tap()
        sleep(1)
        tap(app, "1日の時間割で見る", exact: true, wait: 3)
        snap("calendar_day")
        app.buttons["カレンダーの表示"].firstMatch.tap()
        sleep(1)
        tap(app, "予定の名前で見る", exact: true, wait: 2)
        mark("calendar", "end")
    }

    @MainActor
    func testQuickadd() {
        let app = launch()
        openTab(app, "カレンダー")
        mark("quickadd", "start")
        sleep(1)
        // アクションボタン・コントロールから開くのと同じ、1行で入れる画面
        XCUIDevice.shared.system.open(URL(string: "travory://add")!)
        sleep(3)
        snap("quickadd_open")
        type(app, "明日15時 歯医者")
        sleep(3)
        snap("quickadd_typed")
        let save = app.buttons.matching(NSPredicate(format: "label == '保存' OR label == '入れる' OR label == '追加'")).firstMatch
        if save.waitForExistence(timeout: 2) { save.tap() } else { app.typeText("\n") }
        sleep(3)
        snap("quickadd_saved")
        mark("quickadd", "end")
    }

    // MARK: - 場所と思い出

    @MainActor
    func testPlaces() {
        let app = launch()
        openTab(app, "場所保存")
        mark("places", "start")
        sleep(1)
        tap(app, "首里城公園", wait: 3)
        snap("places_detail")
        drag(app, from: 0.8, to: 0.45)
        sleep(1)
        let back = app.buttons.matching(NSPredicate(format: "label == '戻る' OR label == '閉じる'")).firstMatch
        if back.exists { back.tap() } else { app.windows.firstMatch.swipeRight() }
        sleep(2)
        app.buttons["マップ表示に切り替え"].firstMatch.tap()
        sleep(4)
        snap("places_map")
        mark("places", "end")
    }

    @MainActor
    func testPhotomap() {
        let app = launch()
        openTab(app, "思い出")
        mark("photomap", "start")
        let map = app.otherElements.matching(NSPredicate(format: "label BEGINSWITH '日本地図'")).firstMatch
        for _ in 0..<4 where !(map.exists && app.windows.firstMatch.frame.insetBy(dx: 0, dy: 120).contains(map.frame)) {
            drag(app, from: 0.75, to: 0.5)
        }
        sleep(1)
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(3)
        snap("photomap")
        drag(app, from: 0.75, to: 0.45)
        sleep(2)
        mark("photomap", "end")
    }

    @MainActor
    func testDigest() {
        let app = launch()
        openTab(app, "思い出")
        mark("digest", "start")
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if !card.waitForExistence(timeout: 2) {
            let header = app.buttons.matching(NSPredicate(format: "label == '旅のダイジェスト'")).firstMatch
            if header.exists { header.tap(); sleep(2) }
        }
        if card.waitForExistence(timeout: 5) { card.tap() } else { tap(app, "沖縄 3泊4日") }
        allowPhotos(app)
        sleep(3)
        let window = app.windows.firstMatch
        window.swipeLeft(); sleep(2)
        window.swipeRight(); sleep(2)
        if !tap(app, "この範囲で作る", wait: 0) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: 0.70)).tap()
        }
        sleep(4)
        snap("digest_editor")
        drag(app, from: 0.75, to: 0.5)
        sleep(1)
        drag(app, from: 0.5, to: 0.75)
        // シミュレーターでは作り終えるまで数分かかるので、できあがりは前に作った動画で見せる
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists { back.tap() }
        sleep(2)
        tap(app, "前に作った動画を見る", wait: 12)
        mark("digest", "end")
    }

    @MainActor
    func testKeepsakes() {
        let app = launch()
        openTab(app, "思い出")
        mark("keepsakes", "start")
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS '写真コラージュ' AND NOT (label ENDSWITH 'を作る')")).firstMatch
        if card.waitForExistence(timeout: 5) { card.tap() } else { tap(app, "写真コラージュ") }
        sleep(2)
        tap(app, "沖縄 3泊4日", wait: 1)
        allowPhotos(app)
        _ = app.buttons["書き出す"].waitForExistence(timeout: 30)
        sleep(2)
        snap("keepsakes")
        let window = app.windows.firstMatch
        for name in ["フィルム", "チケット", "ジャーナル"] {
            for _ in 0..<4 {
                let element = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
                if element.exists, window.frame.insetBy(dx: 4, dy: 4).contains(element.frame) {
                    element.tap()
                    sleep(2)
                    break
                }
                let y = element.exists ? element.frame.midY / window.frame.height : 0.9
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: y))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: y)))
                sleep(1)
            }
        }
        sleep(1)
        mark("keepsakes", "end")
    }

    @MainActor
    func testRecord() {
        let app = launch(["-TravoryDemoYearReplay"])
        openTab(app, "思い出")
        mark("record", "start")
        tap(app, "旅の記録", exact: true, wait: 3)
        snap("record")
        drag(app, from: 0.8, to: 0.4)
        sleep(1)
        drag(app, from: 0.8, to: 0.4)
        sleep(2)
        let back = app.buttons.matching(NSPredicate(format: "label == '戻る' OR label == '閉じる' OR label == '完了'")).firstMatch
        if back.exists { back.tap() } else { app.windows.firstMatch.swipeRight() }
        sleep(2)
        let replay = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'TRAVORY REPLAY'")).firstMatch
        if replay.waitForExistence(timeout: 3) { replay.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.75)).tap() }
        sleep(8)
        snap("record_replay")
        mark("record", "end")
    }
}
