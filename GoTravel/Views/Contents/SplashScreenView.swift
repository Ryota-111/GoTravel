import SwiftUI

struct SplashScreenView: View {
    @State private var isActive = false
    @State private var showOnboarding = false
    /// この起動で見せる速さ。最初の表示のときに1回だけ決める
    @State private var introSpeed: Double = SplashScreenView.decideIntroSpeed()

    private static let fullIntroVersionKey = "TravoryIntroFullShownVersion"

    /// この版で全部の長さをもう見せていれば速く。まだなら、ふつうの速さで見せて覚えておく
    static func decideIntroSpeed(defaults: UserDefaults = .standard,
                                 version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") -> Double {
        if defaults.string(forKey: fullIntroVersionKey) == version { return 2 }
        defaults.set(version, forKey: fullIntroVersionKey)
        return 1
    }

    var body: some View {
        if isActive {
            if showOnboarding {
                OnboardingView {
                    OnboardingManager.shared.completeOnboarding()
                    withAnimation {
                        showOnboarding = false
                    }
                }
                .transition(.opacity.combined(with: .scale))
            } else {
                ContentView()
                    .transition(.opacity.combined(with: .scale))
            }
        } else {
            // エントリー画面（4.0）：「Travory」を筆記体で書き、「y」の払いの先から飛行機が弧を描いて左へ飛んでいく。
            // 背景は起動画面（Launch Screen。ライトは白、ダークは黒）と同じにして、切り替わりでちらつかないようにする。
            // 押すと飛ばせる。
            // 全部の長さ（約2.8秒）で見せるのは、入れて・アップデートして最初に開いたときだけ。
            // 2回目からは同じ動きを倍の速さ（約1.4秒）にする（「起動のアニメーションが少し長い」というご意見から。4.1）
            TravoryIntroView(onFinish: finishIntro, background: Color(uiColor: .systemBackground),
                             speed: introSpeed)
                .contentShape(Rectangle())
                .onTapGesture(perform: finishIntro)
                .transition(.opacity)
        }
    }

    /// アニメーションが終わった（または押して飛ばした）ら、オンボーディングかホームへ。2回は進めない
    private func finishIntro() {
        guard !isActive else { return }
        showOnboarding = !OnboardingManager.shared.hasCompletedOnboarding
        withAnimation(.easeOut(duration: 0.45)) {
            isActive = true
        }
    }
}
