import SwiftUI

struct SplashScreenView: View {
    @State private var isActive = false
    @State private var showOnboarding = false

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
            // 押すと飛ばせる
            TravoryIntroView(onFinish: finishIntro, background: Color(uiColor: .systemBackground))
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
