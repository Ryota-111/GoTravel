import SwiftUI

struct SplashScreenView: View {
    @State private var isActive = false
    /// オンボーディングを出すか。起動のときに決める（エントリー画面のあいだに変わることはない）
    @State private var showOnboarding = !OnboardingManager.shared.hasCompletedOnboarding
    /// ホームを、エントリー画面の裏で組み立て始めたか（4.4）
    @State private var contentMounted = false
    /// ホームを組み立て終えたか。終えるまでエントリー画面は動き出さない（4.4）
    @State private var contentReady = false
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
        ZStack {
            if showOnboarding {
                if isActive {
                    OnboardingView {
                        OnboardingManager.shared.completeOnboarding()
                        withAnimation {
                            showOnboarding = false
                        }
                    }
                    .transition(.opacity.combined(with: .scale))
                }
            } else if contentMounted {
                // ホームは、エントリー画面の裏で先に組み立てておく（4.4）。
                // 初めて組み立てるときは重く、前はアニメーションが終わってから組み立てていたので、
                // 飛行機が抜けたあと文字だけの画面で止まって見えていた。
                // 裏にいるあいだは見せず、押せない。お知らせや iCloud の確認は LaunchIntroGate で終わるまで待つ
                ContentView()
                    .onAppear { contentReady = true }
                    .opacity(isActive ? 1 : 0)
                    .scaleEffect(isActive ? 1 : 1.04)
                    .allowsHitTesting(isActive)
                    .accessibilityHidden(!isActive)
            }

            if !isActive {
                // エントリー画面（4.0）：「Travory」を筆記体で書き、「y」の払いの先から飛行機が弧を描いて左へ飛んでいく。
                // 背景は起動画面（Launch Screen。ライトは白、ダークは黒）と同じにして、切り替わりでちらつかないようにする。
                // 押すと飛ばせる。
                // 全部の長さ（4.4 から約2.2秒。前は約2.8秒）で見せるのは、入れて・アップデートして最初に開いたときだけ。
                // 2回目からは同じ動きを倍の速さ（約1.1秒）にする（「起動のアニメーションが少し長い」というご意見から。4.1）
                // 4.4 で、ペン先で書くように出し、飛行機を大きくして飛行機雲を引き、抜けたらすぐ次へ進むようにした。
                // 消えるときは文字が上へ小さくなりながら薄くなる
                TravoryIntroView(onFinish: finishIntro, background: Color(uiColor: .systemBackground),
                                 speed: introSpeed, isReady: showOnboarding || contentReady)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: finishIntro)
                    .transition(.asymmetric(insertion: .identity,
                                            removal: .opacity.combined(with: .scale(scale: 0.82))
                                                .combined(with: .offset(y: -36))))
                    .zIndex(1)
            }
        }
        .onAppear { contentMounted = true }
    }

    /// アニメーションが終わった（または押して飛ばした）ら、オンボーディングかホームへ。2回は進めない
    private func finishIntro() {
        guard !isActive else { return }
        withAnimation(.easeOut(duration: 0.45)) {
            isActive = true
        }
        LaunchIntroGate.shared.finish()
    }
}

/// エントリー画面が終わったか（4.4）。
/// ホームはエントリー画面の裏で先に組み立てるので、起動してすぐ出すもの（新機能のお知らせ・iCloud の確認・
/// 共有メニューから届いたもの・評価のお願い）は、エントリー画面が終わるまで待ってから出す
@MainActor
final class LaunchIntroGate {
    static let shared = LaunchIntroGate()
    private(set) var isFinished = false

    func finish() { isFinished = true }

    func waitUntilFinished() async {
        while !isFinished {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
