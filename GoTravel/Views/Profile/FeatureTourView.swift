import AVFoundation
import SwiftUI

/// Travory でできること（4.4。ご要望から）。機能を一覧にし、押すと映像で使い方を見せる。
/// プロフィールの上のほうと、新機能のお知らせの下から開く
struct FeatureTourView: View {
    /// シートで開いたときは右上に「閉じる」を出す
    var showsCloseButton = false

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var opened: FeatureTourItem?

    private var background: Color {
        colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight
    }
    private var cardFill: Color {
        colorScheme == .dark ? themeManager.currentTheme.secondaryBackgroundDark : themeManager.currentTheme.secondaryBackgroundLight
    }
    private var onBackground: Color { ThemePreset.readableText(on: background) }
    private var onCard: Color { ThemePreset.readableText(on: cardFill) }
    private var accent: Color { ThemePreset.readableTintEitherWay(themeManager.currentTheme.actionFill, on: cardFill) }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    ForEach(FeatureTour.groups) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(onBackground.opacity(0.7))
                                .padding(.leading, 4)
                            VStack(spacing: 0) {
                                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Divider().padding(.leading, 62) }
                                    Button { opened = item } label: { row(item) }
                                        .buttonStyle(.plain)
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: AppRadius.large).fill(cardFill))
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .readableFormWidth()
        }
        .navigationTitle("Travory でできること")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") { dismiss() }
                        .foregroundColor(onBackground)
                }
            }
        }
        .fullScreenCover(item: $opened) { item in
            FeatureTourPager(start: item)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("映像で、実際の使い方を見られます")
                .font(.title3.bold())
                .foregroundColor(onBackground)
            Text("気になる機能を押してください。左右にめくると、ほかの機能も続けて見られます。")
                .font(.footnote)
                .foregroundColor(onBackground.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
    }

    private func row(_ item: FeatureTourItem) -> some View {
        HStack(spacing: 14) {
            Image(systemName: item.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(ThemePreset.readableText(on: accent))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: AppRadius.small).fill(accent))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(onCard)
                    if item.isPro { ProTag(color: accent) }
                }
                Text(item.summary)
                    .font(.caption)
                    .foregroundColor(onCard.opacity(0.7))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            Image(systemName: "play.circle.fill")
                .font(.system(size: 22))
                .foregroundColor(accent)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityHint(Text("映像で使い方を見る"))
    }
}

/// 「Pro」の小さな印
private struct ProTag: View {
    let color: Color
    var body: some View {
        Text("Pro")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .overlay(Capsule().stroke(color, lineWidth: 1))
    }
}

/// 機能を1つずつ、映像と使い方で見せる。左右にめくると前後の機能へ移る
struct FeatureTourPager: View {
    let start: FeatureTourItem
    @Environment(\.dismiss) private var dismiss
    @State private var current: String

    init(start: FeatureTourItem) {
        self.start = start
        _current = State(initialValue: start.id)
    }

    private let items = FeatureTour.allItems

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $current) {
                ForEach(items) { item in
                    FeatureTourPage(item: item, isActive: current == item.id)
                        .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(edges: .bottom)

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.white.opacity(0.18)))
            }
            .padding(.trailing, 16)
            .padding(.top, 8)
            .accessibilityLabel("閉じる")
        }
        // 黒い面に白い文字。端末が明るい表示でも、この画面は暗い表示の見た目にする
        .environment(\.colorScheme, .dark)
        .statusBarHidden(false)
    }
}

/// 1つの機能の映像と説明
private struct FeatureTourPage: View {
    let item: FeatureTourItem
    let isActive: Bool
    @ObservedObject private var themeManager = ThemeManager.shared

    private var position: String {
        let all = FeatureTour.allItems
        let index = (all.firstIndex(of: item) ?? 0) + 1
        return "\(index) / \(all.count)"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                FeatureTourVideo(item: item, isActive: isActive)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 52)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(position)
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white.opacity(0.5))
                        if item.isPro { ProTag(color: .white.opacity(0.85)) }
                    }
                    Text(item.title)
                        .font(.title2.bold())
                        .foregroundColor(.white)
                    Text(item.summary)
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("使い方")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.white.opacity(0.6))
                    ForEach(Array(item.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(verbatim: "\(index + 1)")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundColor(.black)
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(.white.opacity(0.85)))
                            Text(step)
                                .font(.subheadline)
                                .foregroundColor(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: AppRadius.large).fill(.white.opacity(0.08)))

                Text("左右にめくると、ほかの機能を見られます")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.45))
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }
}

/// 機能の映像。iPhone の画面の形の枠に、音なしでくり返し流す。
/// 読めるまでは最初のコマの絵を出し、ネットにつながっていなければ説明の文だけにする
struct FeatureTourVideo: View {
    let item: FeatureTourItem
    let isActive: Bool
    @State private var failed = false

    /// 撮った画面の縦横（iPhone 17 Pro Max）
    static let aspectRatio: CGFloat = 1320.0 / 2868.0

    var body: some View {
        ZStack {
            Color(white: 0.12)
            AsyncImage(url: FeatureTour.posterURL(for: item)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                }
            }
            if failed {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 26))
                    Text("ネットにつながると、映像で見られます")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .foregroundColor(.white.opacity(0.7))
                .padding()
            } else {
                LoopingVideoPlayer(primary: FeatureTour.videoURL(for: item),
                                   fallback: FeatureTour.fallbackVideoURL(for: item),
                                   isPlaying: isActive, failed: $failed)
            }
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        // 高さだけを抑えると幅は画面いっぱいのまま残り、映像の左右に余白が出る。幅も縦横の比で抑える
        .frame(maxWidth: 460 * Self.aspectRatio, maxHeight: 460)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(.white.opacity(0.25), lineWidth: 1))
        .accessibilityLabel(Text("\(item.title)の映像"))
    }
}

/// 音なしでくり返し流す動画。その言語の映像が無ければ日本語の映像にする
private struct LoopingVideoPlayer: UIViewRepresentable {
    let primary: URL
    let fallback: URL
    let isPlaying: Bool
    @Binding var failed: Bool

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        context.coordinator.attach(to: view, urls: primary == fallback ? [primary] : [primary, fallback]) {
            failed = true
        }
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        context.coordinator.setPlaying(isPlaying)
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    @MainActor
    final class Coordinator {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private var loading: Task<Void, Never>?
        private var statusObservation: NSKeyValueObservation?
        private var wantsPlaying = false

        init() {
            player.isMuted = true
            // ほかのアプリの音楽を止めない
            player.preventsDisplaySleepDuringVideoPlayback = false
        }

        /// 順に試し、受け取れた映像をくり返す。
        ///
        /// **ウェブの URL をそのまま AVPlayer に渡さない。** 映像を置いている Cloudflare Pages は
        /// 範囲を指定した読み込み（Range）に応えず毎回まるごと返すので、AVPlayer は読めずに止まる
        /// （見本の絵のまま動かなかった）。まるごと受け取って端末にしまい、そのファイルを流す
        func attach(to view: PlayerView, urls: [URL], onFail: @escaping () -> Void) {
            view.playerLayer.player = player
            loading = Task { [weak self] in
                for url in urls {
                    guard let file = try? await FeatureTourVideoStore.shared.localFile(for: url) else { continue }
                    guard !Task.isCancelled else { return }
                    self?.play(file, onFail: onFail)
                    return
                }
                guard !Task.isCancelled else { return }
                onFail()
            }
        }

        private func play(_ file: URL, onFail: @escaping () -> Void) {
            let item = AVPlayerItem(url: file)
            looper = AVPlayerLooper(player: player, templateItem: item)
            statusObservation = player.observe(\.currentItem?.status, options: [.new]) { player, _ in
                guard player.currentItem?.status == .failed else { return }
                // しまったファイルが壊れていたら消し、次に開いたときに受け取り直す
                Task { @MainActor in
                    FeatureTourVideoStore.shared.discard(file)
                    onFail()
                }
            }
            if wantsPlaying { player.play() }
        }

        func setPlaying(_ playing: Bool) {
            wantsPlaying = playing
            if playing { player.play() } else { player.pause() }
        }

        func stop() {
            loading?.cancel()
            statusObservation = nil
            looper?.disableLooping()
            player.pause()
            player.removeAllItems()
        }
    }
}
