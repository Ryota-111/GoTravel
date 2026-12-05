import XCTest

/// 「AI と一緒に作る」画面を撮る（4.0）。`TOUR_DIR` があるときだけ動く
final class AIAssistShotTests: XCTestCase {

    @MainActor
    func testAIAssist() throws {
        guard let path = ProcessInfo.processInfo.environment["TOUR_DIR"], !path.isEmpty else {
            throw XCTSkip("TOUR_DIR が無いので撮らない")
        }
        let dir = URL(fileURLWithPath: path)
        func shot(_ name: String) {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        }
        let app = XCUIApplication()
        app.launchArguments = ["-TravoryEmptyDataMode", "-TravoryDemoData", "-TravoryDemoShared", "-appleSignInUserId", "demo",
                               "-hasCompletedOnboarding", "YES", "-lastShownWhatsNewVersion", "4.1",
                               "-TabSwipePromptState", "done", "-TravoryInitialTab", "0",
                               "-calendarShareTipDismissed", "YES", "-TravoryProPreview", "YES",
                               "-ReviewLastRequestedAt", "<date>2099-01-01T00:00:00Z</date>"]
            + (ProcessInfo.processInfo.environment["TOUR_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        sleep(2)
        let trip = app.buttons.matching(NSPredicate(format: "label CONTAINS '沖縄 3泊4日'")).firstMatch
        if trip.waitForExistence(timeout: 5) { trip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        sleep(4)
        let add = app.buttons.matching(NSPredicate(format: "label == '追加' OR label == 'Add'")).firstMatch
        if add.waitForExistence(timeout: 3) { add.tap() }
        sleep(3)
        shot("a0_add")
        let ai = app.staticTexts.matching(NSPredicate(format: "label == 'AI と一緒に作る' OR label == 'Plan with AI'")).firstMatch
        if ai.waitForExistence(timeout: 3) { ai.tap() }
        sleep(3)
        for label in ["ふたり", "食べ歩き", "自然・景色", "Two of us", "Food", "Nature & views"] {
            let chip = app.buttons[label]
            if chip.waitForExistence(timeout: 2) { chip.tap() }
        }
        let toggle = app.switches.matching(NSPredicate(format: "label CONTAINS 'もう入っている予定' OR label CONTAINS 'Include plans'")).firstMatch
        if toggle.waitForExistence(timeout: 2) { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        sleep(1)
        shot("a1_assist")
        app.windows.firstMatch.swipeUp()
        sleep(2)
        shot("a2_assist_scrolled")
        app.windows.firstMatch.swipeUp()
        sleep(2)
        shot("a3_assist_bottom")
    }
}
