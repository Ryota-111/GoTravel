import SwiftUI

/// 1項目分の行。式が複雑になると型チェックが通らなくなるため切り出す
private struct WhatsNewRow: View {
    let item: WhatsNew.Item
    let accent: Color
    let titleColor: Color
    let bodyColor: Color

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: item.icon)
                .font(.system(size: 20))
                .foregroundColor(accent)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.bold())
                    .foregroundColor(titleColor)
                    .fixedSize(horizontal: false, vertical: true)

                Text(item.detail)
                    .font(.caption)
                    .foregroundColor(bodyColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
    }
}

/// アップデート後に一度だけ出る「新機能のお知らせ」。
/// 併せて、要望をいつでも送れることを伝える
struct WhatsNewView: View {
    let content: WhatsNew

    @ObservedObject var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var showFeedbackForm = false

    private var accent: Color { themeManager.currentTheme.actionFill }

    private var cardFill: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : themeManager.currentTheme.secondaryBackgroundLight
    }

    /// 背景は単色。テーマの濃い色のグラデーションだと文字が読みにくいテーマがあったため
    private var backgroundFill: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.backgroundDark
            : themeManager.currentTheme.backgroundLight
    }

    /// 背景の上に置く文字色。テーマによって背景の明暗が変わるので背景色そのものから決める
    private var onBackground: Color {
        ThemePreset.readableText(on: backgroundFill)
    }

    /// カードの上に置く文字色。
    /// 白黒・パステルピンクはダークモードでもカードが白いため同様に色から決める
    private var onCard: Color {
        ThemePreset.readableText(on: cardFill)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                backgroundFill.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        header
                        itemList
                        featureTourLink
                        messageCard
                        buttons
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("閉じる") { dismiss() }
                        .foregroundColor(onBackground)
                }
            }
        }
        .sheet(isPresented: $showFeedbackForm) {
            FeedbackFormView()
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 44))
                .foregroundColor(accent)
                .padding(.top, 10)

            Text("Version \(content.version) の新機能")
                .font(.title3.bold())
                .foregroundColor(onBackground)

            Text("いつもTravoryをご利用いただきありがとうございます")
                .font(.caption)
                .foregroundColor(onBackground.opacity(0.75))
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Items

    private var itemList: some View {
        VStack(spacing: 18) {
            ForEach(content.items) { item in
                WhatsNewRow(
                    item: item,
                    accent: accent,
                    titleColor: onCard,
                    bodyColor: onCard.opacity(0.75)
                )
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: AppRadius.large).fill(cardFill))
    }

    // MARK: - ほかにできること（4.4）

    /// 新しく入れた人にも、前からある機能を見てもらう
    private var featureTourLink: some View {
        NavigationLink(destination: FeatureTourView()) {
            HStack(spacing: 12) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("ほかにできることを見る")
                        .font(.subheadline.bold())
                        .foregroundColor(onCard)
                    Text("旅行の計画から思い出まで、映像で使い方を紹介しています")
                        .font(.caption)
                        .foregroundColor(onCard.opacity(0.75))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(onCard.opacity(0.5))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: AppRadius.large).fill(cardFill))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Message

    private var messageCard: some View {
        VStack(spacing: 10) {
            Text("みなさんと一緒に作っていきたいです")
                .font(.subheadline.bold())
                .foregroundColor(onCard)
                .multilineTextAlignment(.center)

            Text("Travoryは一人で開発しています。「こんな機能が欲しい」「ここが使いにくい」など、どんなことでもお気軽にお寄せください。いただいた声をもとに改善を続けています。")
                .font(.caption)
                .foregroundColor(onCard.opacity(0.75))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        // accent の薄塗りだけだと背景が透けて文字色を保証できないため
        // カードを敷いた上に色味を重ねる
        .background(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .fill(cardFill)
                .overlay(RoundedRectangle(cornerRadius: AppRadius.large).fill(accent.opacity(0.1)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(accent.opacity(0.3), lineWidth: 1)
        )
    }

    // MARK: - Buttons

    private var buttons: some View {
        VStack(spacing: 12) {
            Button(action: { showFeedbackForm = true }) {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                    Text("ご意見・ご要望を送る")
                        .font(.headline)
                }
                .foregroundColor(ThemePreset.readableText(on: accent))
                .frame(maxWidth: .infinity)
                .padding()
                .background(RoundedRectangle(cornerRadius: AppRadius.large).fill(accent))
            }

            Button(action: { dismiss() }) {
                Text("あとで")
                    .font(.subheadline)
                    .foregroundColor(onBackground.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }

            Text("「ヘルプ・サポート」からいつでも送れます")
                .font(.caption2)
                .foregroundColor(onBackground.opacity(0.75))
        }
    }
}
