import XCTest

/// App Store の動画（アプリのプレビュー）を撮るための操作（3.8）。
///
/// 録画そのものはシミュレーターの `simctl io recordVideo` で外から撮る。テストは操作だけをし、
/// 見せたい操作の始まりと終わりの時刻を `TOUR_DIR/<名前>.start` `.end` に書く（録画を切り出すため）。
/// `TOUR_DIR` が無ければ何もしないので、ふだんのテストでは動かない。
/// 見本の写真は `TOUR_ARGS`（`-TravoryDemoPhotosDir <フォルダ>` など）で渡す
final class PreviewRecordingTests: XCTestCase {

    private var directory: URL?

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let path = ProcessInfo.processInfo.environment["TOUR_DIR"], !path.isEmpty else {
            throw XCTSkip("TOUR_DIR が無いので撮らない")
        }
        directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory!, withIntermediateDirectories: true)
    }

    /// 撮るアプリのバージョン（`TOUR_VERSION`）。「新機能のお知らせ」を見たことにして、録画の途中で出ないようにする
    private static var appVersion: String { ProcessInfo.processInfo.environment["TOUR_VERSION"] ?? "4.0" }

    private func launch(_ more: [String] = [], pro: Bool = true) -> XCUIApplication {
        let extra = (ProcessInfo.processInfo.environment["TOUR_ARGS"] ?? "").split(separator: " ").map(String.init) + more
        let app = XCUIApplication()
        app.launchArguments = ["-TravoryEmptyDataMode", "-TravoryDemoData", "-appleSignInUserId", "demo",
                               "-hasCompletedOnboarding", "YES", "-lastShownWhatsNewVersion", Self.appVersion,
                               "-TabSwipePromptState", "done", "-TravoryInitialTab", "0",
                               "-calendarShareTipDismissed", "YES", "-TravoryProPreview", pro ? "YES" : "NO",
                               // 撮っている途中に App Store の評価のお願いが出ないように（最後に頼んだのが先の日付）
                               "-ReviewLastRequestedAt", "<date>2099-01-01T00:00:00Z</date>"] + extra
        app.launch()
        // まれに起動がうまくいかず、ホーム画面に戻ることがある。下のタブが出なければ起動し直す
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

    /// 下（iPad では上・Duo では横）のタブを押す
    private func openTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 2) {
            tab.tap()
        } else {
            // iPad は上、Duo は横にタブがある（アイコンだけのこともある）。ボタン以外も含めて名前で探す
            let any = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@", name, name)).firstMatch
            if any.waitForExistence(timeout: 2) { any.tap() }
        }
        sleep(2)
    }

    /// 文字で探して押す（横に並んだものは、見えるまで送る）
    @discardableResult
    private func tap(_ app: XCUIApplication, _ text: String, wait: UInt32 = 1, swipeIn: XCUIElement? = nil) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        for attempt in 0..<5 {
            for query in [app.buttons, app.staticTexts] {
                let element = query.matching(predicate).firstMatch
                // 画面の中に見えているときだけ押す（横に送った先の見本は、押せるかの判定で止まることがあるため）
                if element.waitForExistence(timeout: attempt == 0 ? 2 : 0.5),
                   app.windows.firstMatch.frame.insetBy(dx: 4, dy: 4).contains(element.frame) {
                    element.tap()
                    sleep(wait)
                    return true
                }
            }
            guard let swipeIn else { break }
            swipeIn.swipeLeft()
        }
        return false
    }

    private func allowPhotos(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for root in [springboard, app] {
            for label in ["フルアクセスを許可", "Allow Full Access"] {
                let button = root.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
                if button.waitForExistence(timeout: 2) { button.tap(); sleep(2); return }
            }
        }
    }

    /// 思い出タブから、旅の思い出（写真コラージュ・旅行ポスター・旅行日記）を沖縄の旅行で開く
    private func openMemory(_ app: XCUIApplication, kind: String) {
        openTab(app, "思い出")
        sleep(2)
        // 入口のカード（4.0）。アルバムの「＋」の中に同じ名前の「〜を作る」があるので、それは外して探す。
        // 右にはみ出ていたら、カードの帯を左へ送ってから押す
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT (label ENDSWITH 'を作る')", kind)).firstMatch
        if card.waitForExistence(timeout: 5) {
            if !app.windows.firstMatch.frame.contains(card.frame) { card.swipeLeft(); sleep(1) }
            card.tap()
            sleep(2)
        } else {
            tap(app, kind, wait: 2)
        }
        tap(app, "沖縄 3泊4日", wait: 1)
        allowPhotos(app)
        _ = app.buttons["書き出す"].waitForExistence(timeout: 30)
        sleep(3)
    }

    /// 下のテンプレートの見本を順に押す。見えていなければ、見本の帯（画面の下）を左へ送ってから探す
    private func pickTemplates(_ app: XCUIApplication, _ names: [String]) {
        let window = app.windows.firstMatch
        for name in names {
            for _ in 0..<4 {
                let element = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
                if element.exists, window.frame.insetBy(dx: 4, dy: 4).contains(element.frame) {
                    element.tap()
                    sleep(2)
                    break
                }
                // 帯の高さを、選んでいる見本の位置から決める（無ければ画面の下のほう）
                let y = element.exists ? element.frame.midY / window.frame.height : 0.9
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: y))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: y)))
                sleep(1)
            }
        }
    }

    // MARK: - 旅のダイジェスト

    @MainActor
    func testDigest() {
        let app = launch()
        mark("digest", "start")
        openTab(app, "思い出")
        sleep(2)
        // 旅のダイジェストの「沖縄 3泊4日」のカード
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        // 見出しを押してしまってあるときは、見出しを押して出す（4.0）
        if !card.waitForExistence(timeout: 2) {
            let header = app.buttons.matching(NSPredicate(format: "label == '旅のダイジェスト'")).firstMatch
            if header.exists { header.tap(); sleep(2) }
        }
        if card.waitForExistence(timeout: 5) { card.tap() } else { tap(app, "沖縄 3泊4日") }
        allowPhotos(app)
        sleep(4)
        // 旅行全体と日ごとのカードをめくって見せる
        let window = app.windows.firstMatch
        window.swipeLeft(); sleep(1)
        window.swipeLeft(); sleep(1)
        window.swipeRight(); sleep(1)
        window.swipeRight(); sleep(2)
        // 真ん中のカードを押して、使う写真を確かめる
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)).tap()
        sleep(3)
        app.swipeUp(); sleep(1)
        app.swipeDown(); sleep(1)
        tap(app, "作る", wait: 1)
        // 作り終わるのを待って、できた動画を見せる
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline, app.activityIndicators.count > 0 || app.staticTexts.matching(NSPredicate(format: "label CONTAINS '作って'")).count > 0 {
            sleep(1)
        }
        sleep(12)
        mark("digest", "end")
    }

    // MARK: - アプリ全体の紹介（3.9）

    /// 計画 → 日程 → 地図 → 予約 → リスト → 費用 → 場所保存 → フォトマップ を続けて撮る。
    /// 場面ごとに `ov_<場面>.start` `.end` を書くので、編集でそこだけ切り出す
    @MainActor
    func testOverview() {
        let app = launch()
        let window = app.windows.firstMatch

        mark("ov_plans", "start")
        sleep(2)
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if trip.waitForExistence(timeout: 5) {
            trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            tap(app, "沖縄 3泊4日")
        }
        sleep(3)
        mark("ov_plans", "end")

        mark("ov_schedule", "start")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
        sleep(2)
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        sleep(2)
        mark("ov_schedule", "end")

        for (name, tab) in [("map", "地図"), ("reservation", "予約確認"), ("list", "リスト"), ("budget", "費用")] {
            tap(app, tab, wait: 0)
            mark("ov_\(name)", "start")
            sleep(name == "map" ? 4 : 3)
            if name == "budget" {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
                sleep(2)
            }
            mark("ov_\(name)", "end")
        }

        // 計画の一覧へ戻って、場所保存とフォトマップ
        let back = app.buttons.matching(NSPredicate(format: "label == '戻る' OR label == 'Back'")).firstMatch
        if back.waitForExistence(timeout: 2) { back.tap() } else { window.swipeRight() }
        sleep(2)
        openTab(app, "場所保存")
        mark("ov_places", "start")
        sleep(3)
        mark("ov_places", "end")

        openTab(app, "思い出")
        tap(app, "日本全国フォトマップ", wait: 0)
        // 開ききってから撮る（「全画面で見る」が出たら開いている）
        _ = app.buttons.matching(NSPredicate(format: "label CONTAINS '全画面'")).firstMatch.waitForExistence(timeout: 10)
        sleep(1)
        mark("ov_photomap", "start")
        sleep(5)
        mark("ov_photomap", "end")
        // テストが終わるとアプリが閉じるので、少し待ってから終える
        sleep(3)
    }

    // MARK: - 写真コラージュ

    @MainActor
    func testCollage() {
        let app = launch()
        mark("collage", "start")
        openMemory(app, kind: "写真コラージュ")
        pickTemplates(app, ["フィルム", "グリッド", "チケット", "フォトブース", "ジャーナル"])
        tap(app, "おまかせ", wait: 2)
        tap(app, "書き出す", wait: 1)
        tap(app, "写真に保存", wait: 5)
        mark("collage", "end")
    }

    // MARK: - 旅行ポスター

    @MainActor
    func testPoster() {
        let app = launch()
        mark("poster", "start")
        openMemory(app, kind: "旅行ポスター")
        pickTemplates(app, ["ポストカード", "スプリット", "デュオトーン", "文字の切り抜き", "ヴィンテージ", "マガジン表紙"])
        tap(app, "書き出す", wait: 1)
        tap(app, "写真に保存", wait: 5)
        mark("poster", "end")
    }

    // MARK: - 旅行日記

    @MainActor
    func testDiary() {
        let app = launch()
        mark("diary", "start")
        openMemory(app, kind: "旅行日記")
        // その日のひとことを、ページの上でそのまま書く
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            sleep(1)
            app.typeText("はじめての沖縄、最高のスタート！")
            sleep(1)
            tap(app, "完了", wait: 2)
        }
        tap(app, "スタイル", wait: 1)
        tap(app, "ジャーナル", wait: 3)
        tap(app, "書き出す", wait: 1)
        tap(app, "全ページを写真に保存", wait: 6)
        mark("diary", "end")
    }

    // MARK: - SNS の紹介画像（スクリーンショット）

    /// 画面をそのまま PNG で `TOUR_DIR/<名前>.png` に保存する
    private func shot(_ name: String) {
        guard let directory else { return }
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: directory.appendingPathComponent("\(name).png"))
    }

    /// 沖縄を2人で共有している見本（`-TravoryDemoShared`）で、紹介に使う画面を順に撮る
    @MainActor
    func testCarousel() {
        let app = launch(["-TravoryDemoShared"])
        let window = app.windows.firstMatch
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if trip.waitForExistence(timeout: 5) {
            trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            tap(app, "沖縄 3泊4日")
        }
        sleep(4)
        shot("01_schedule")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        sleep(2)
        shot("01_schedule_b")

        for (name, tab, wait) in [("02_map", "地図", UInt32(5)), ("03_reservations", "予約確認", 3), ("04_packing", "リスト", 3)] {
            tap(app, tab, wait: 0)
            sleep(wait)
            shot(name)
        }
        tap(app, "お土産", wait: 2)
        shot("05_souvenirs")

        tap(app, "費用", wait: 3)
        shot("06_budget_a")
        for k in ["b", "c", "d"] {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            sleep(2)
            shot("06_budget_\(k)")
        }

        // 旅のダイジェスト：色味の一覧
        let back = app.buttons.matching(NSPredicate(format: "label == '戻る' OR label == 'Back'")).firstMatch
        if back.waitForExistence(timeout: 2) { back.tap() } else { window.swipeRight() }
        sleep(2)
        openTab(app, "思い出")
        sleep(2)
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if !card.waitForExistence(timeout: 2) {
            let header = app.buttons.matching(NSPredicate(format: "label == '旅のダイジェスト'")).firstMatch
            if header.exists { header.tap(); sleep(2) }
        }
        if card.waitForExistence(timeout: 5) { card.tap() } else { tap(app, "沖縄 3泊4日") }
        allowPhotos(app)
        sleep(4)
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)).tap()
        sleep(4)
        shot("07_digest_editor")
        tap(app, "色味", wait: 4)
        shot("07_digest_looks")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        sleep(2)
        shot("07_digest_looks_b")
    }

    /// 予約メールを貼り付けて読み取る（Pro。見本の架空のホテル）。貼ったところと、読み取った直後の確認を撮る
    @MainActor
    func testReservationRead() {
        let app = launch(["-TravoryDemoShared"])
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if trip.waitForExistence(timeout: 5) {
            trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            tap(app, "沖縄 3泊4日")
        }
        sleep(3)
        tap(app, "予約確認", wait: 2)
        tap(app, "予約を追加", wait: 2)
        tap(app, "予約メール・画像から取り込む", wait: 2)
        let editor = app.textViews.firstMatch
        if editor.waitForExistence(timeout: 5) {
            editor.tap()
            sleep(1)
            editor.typeText("ご予約ありがとうございます。\nホテル名：ホテル ミナモ恩納\nチェックイン：2026年12月1日（火）15:00\nチェックアウト：2026年12月3日（木）11:00\n予約番号：MN-482913\nお支払い金額：42,000円")
            sleep(1)
        }
        // キーボードを閉じる（上の説明の文を押す）
        let title = app.navigationBars.staticTexts["予約を取り込む"]
        if title.exists { title.tap() }
        sleep(1)
        if app.keyboards.count > 0 { app.scrollViews.firstMatch.swipeDown(); sleep(1) }
        if app.keyboards.count > 0 { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap() }
        sleep(2)
        shot("08_import_pasted")
        // 「写真から読み取る」などと取り違えないよう、名前がちょうど「読み取る」のボタンを押す
        let read = app.buttons.matching(NSPredicate(format: "label == '読み取る'")).firstMatch
        if read.waitForExistence(timeout: 3) { read.tap() }
        sleep(10)
        shot("09_import_result")
        app.swipeUp()
        sleep(1)
        shot("09_import_result_b")
    }

    /// 旅行日記の時刻を押して直す（4.0）。押したところ・時刻を選ぶ画面・時刻を出さなくしたところを撮る
    @MainActor
    func testDiaryTime() {
        let app = launch()
        openMemory(app, kind: "旅行日記")
        shot("diary_0")
        let time = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES '^[0-9]{1,2}:[0-9]{2}$'")).firstMatch
        if time.waitForExistence(timeout: 5) { time.tap() }
        sleep(2)
        shot("diary_1_sheet")
        tap(app, "時刻を出さない", wait: 2)
        shot("diary_2_hidden")
        let placeholder = app.descendants(matching: .any).matching(NSPredicate(format: "label == '時刻'")).firstMatch
        if placeholder.waitForExistence(timeout: 3) { placeholder.tap() }
        sleep(2)
        shot("diary_2b_sheet_empty")
        if app.pickerWheels.count > 0 { app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "6") }
        sleep(1)
        tap(app, "決定", wait: 2)
        shot("diary_3_set")
    }

    /// Pro の買い方（4.0。年額・月額・買い切り）。買っていない人の Pro の画面を撮る
    @MainActor
    func testProPlans() {
        let app = launch(pro: false)
        openTab(app, "プロフィール")
        tap(app, "Travory Pro", wait: 4)
        shot("pro_0_top")
        app.swipeUp()
        sleep(1)
        shot("pro_1_scrolled")
        tap(app, "月額", wait: 1)
        shot("pro_2_monthly")
    }

    /// 場所保存の詳細（4.0：Google マップで見る・経路案内）
    @MainActor
    func testPlaceDetail() {
        let app = launch()
        openTab(app, "場所保存")
        sleep(2)
        shot("place_0")
        let list = app.buttons.matching(NSPredicate(format: "label CONTAINS 'リスト'")).firstMatch
        if list.exists { list.tap(); sleep(2) }
        tap(app, "首里城公園", wait: 3)
        shot("place_1_detail")
        app.swipeUp()
        sleep(1)
        shot("place_2_scrolled")
    }

    /// 旅程の文章から予定を取り込む（4.0）。追加画面の入口・貼ったところ・選ぶ画面・入ったあとの日程を撮る
    @MainActor
    func testItineraryImport() {
        let app = launch()
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '京都 紅葉めぐり'")).firstMatch
        if trip.waitForExistence(timeout: 5) {
            trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            tap(app, "京都 紅葉めぐり")
        }
        sleep(3)
        let add = app.buttons.matching(NSPredicate(format: "label == '追加'")).firstMatch
        if add.waitForExistence(timeout: 3) { add.tap() }
        sleep(2)
        shot("it_0_add")
        // 4.0：入口は「AI と一緒に作る」1つ。その中の「文章を入力する」で取り込みの画面へ
        tap(app, "AI と一緒に作る", wait: 2)
        tap(app, "文章を入力する", wait: 2)
        _ = app.navigationBars["旅程を取り込む"].waitForExistence(timeout: 5)
        sleep(1)
        let editor = app.textViews.allElementsBoundByIndex.last { $0.isHittable } ?? app.textViews.firstMatch
        if editor.exists {
            editor.tap()
            sleep(1)
            editor.typeText("### 1日目\n- **9:00** 清水寺：朝の空いている時間に\n- **11:30** 二年坂・三年坂を散策\n- **13:00** 湯豆腐ランチ\n\n### 2日目\n- 9:00〜10:30 伏見稲荷大社\n  千本鳥居は奥まで歩くと約2時間\n- 12:00 錦市場で食べ歩き")
        }
        tap(app, "完了", wait: 1)
        shot("it_1_pasted")
        let read = app.buttons.matching(NSPredicate(format: "label == '読み取る'")).firstMatch
        if read.waitForExistence(timeout: 3) { read.tap() }
        sleep(3)
        shot("it_2_preview")
        let go = app.buttons.matching(NSPredicate(format: "label ENDSWITH '件を日程に入れる'")).firstMatch
        if go.waitForExistence(timeout: 3) { go.tap() }
        sleep(3)
        shot("it_3_schedule")
    }

    /// 共有メニューから「旅程として送る」で届いた旅程（4.0）。
    /// 受け取り箱（App Group の SharedItineraryInbox）に文章を置いてから動かす。新しい旅行を作るまでを撮る
    @MainActor
    func testSharedItinerary() {
        let app = launch()
        _ = app.navigationBars["共有された旅程"].waitForExistence(timeout: 10)
        sleep(1)
        shot("sh_0_inbox")
        tap(app, "新しい旅行計画を作る", wait: 2)
        sleep(1)
        shot("sh_1_form")
        let destination = app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS '行き先'")).firstMatch
        if destination.waitForExistence(timeout: 3) {
            destination.tap()
            destination.typeText("福岡")
        }
        let next = app.buttons.matching(NSPredicate(format: "label == '次へ'")).firstMatch
        if next.waitForExistence(timeout: 3) { next.tap() }
        sleep(4)
        shot("sh_2_preview")
        let go = app.buttons.matching(NSPredicate(format: "label ENDSWITH '件を日程に入れる'")).firstMatch
        if go.waitForExistence(timeout: 3) { go.tap() }
        sleep(3)
        shot("sh_3_after")
        // 新しい旅行は横に並んだカードの先にある。「今後の旅行」で絞ってから、見えるまで送って開く
        tap(app, "今後の旅行", wait: 2)
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '福岡'")).firstMatch
        for _ in 0..<4 where !(trip.exists && trip.isHittable) {
            app.scrollViews.firstMatch.swipeLeft()
            sleep(1)
        }
        shot("sh_3b_list")
        if trip.exists { trip.tap() }
        sleep(3)
        shot("sh_4_trip")
    }
}
