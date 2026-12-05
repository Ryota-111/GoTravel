import Testing
import Foundation
@testable import GoTravel

/// エントリー画面の長さ（4.1）。入れて・アップデートして最初の起動だけふつうの速さ、2回目からは倍の速さ
@MainActor
struct IntroSpeedTests {

    @Test func fullOncePerVersion() {
        let defaults = UserDefaults(suiteName: "IntroSpeedTests")!
        defaults.removePersistentDomain(forName: "IntroSpeedTests")
        #expect(SplashScreenView.decideIntroSpeed(defaults: defaults, version: "4.1") == 1)
        #expect(SplashScreenView.decideIntroSpeed(defaults: defaults, version: "4.1") == 2)
        #expect(SplashScreenView.decideIntroSpeed(defaults: defaults, version: "4.1") == 2)
        // アップデートしたら、また1回だけ全部見せる
        #expect(SplashScreenView.decideIntroSpeed(defaults: defaults, version: "4.2") == 1)
        #expect(SplashScreenView.decideIntroSpeed(defaults: defaults, version: "4.2") == 2)
        defaults.removePersistentDomain(forName: "IntroSpeedTests")
    }
}
