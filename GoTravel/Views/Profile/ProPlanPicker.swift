import Foundation
import StoreKit
import SwiftUI

/// Travory Pro の買い方を選んで買うところ（4.0）。
///
/// 年額（1週間無料で試せる）・月額・買い切りを並べ、選んだもので買う。
/// 月額・年額は自動で更新されるので、App Store の決まりどおり、値段と期間・自動更新と解約のしかた・
/// 利用規約とプライバシーポリシーへのリンクを、買うボタンのすぐ下に出す
struct ProPlanPicker: View {
    /// 買うボタンの色
    let accent: Color

    @ObservedObject private var store = ProStore.shared
    @ObservedObject private var themeManager = ThemeManager.shared
    @State private var selected: ProStore.Plan = .yearly

    private var theme: ThemePreset { themeManager.currentTheme }
    private var isBusy: Bool { store.purchaseState == .purchasing || store.purchaseState == .restoring }

    var body: some View {
        VStack(spacing: 10) {
            switch store.loadingState {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            case .failed:
                VStack(spacing: 8) {
                    Text("価格を読み込めませんでした")
                        .font(.subheadline.bold())
                        .foregroundColor(theme.text)
                    Button("もう一度読み込む") { Task { await store.loadProduct() } }
                        .font(.subheadline.bold())
                        .foregroundColor(accent)
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            case .loaded:
                ForEach(ProStore.Plan.allCases) { plan in
                    if let product = store.products[plan] {
                        planRow(plan, product: product)
                    }
                }
                buyButton
                    .padding(.top, 4)
                Button {
                    Task { await store.restore() }
                } label: {
                    Text(store.purchaseState == .restoring ? String(localized: "復元しています…") : String(localized: "購入を復元"))
                        .font(.footnote)
                        .foregroundColor(theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .disabled(isBusy)
                legalNote
            }
            if case .failed(let message) = store.purchaseState {
                Text(message)
                    .font(.caption)
                    .foregroundColor(theme.error)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            // 選んでいる買い方が読み込めていなければ、読み込めたものにする
            if store.products[selected] == nil, let first = ProStore.Plan.allCases.first(where: { store.products[$0] != nil }) {
                selected = first
            }
        }
    }

    // MARK: 買い方の行

    private func planRow(_ plan: ProStore.Plan, product: Product) -> some View {
        let isSelected = selected == plan
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { selected = plan }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundColor(isSelected ? accent : theme.secondaryText.opacity(0.5))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(plan.name)
                            .font(.headline)
                            .foregroundColor(theme.text)
                        if plan == .yearly {
                            tag(String(localized: "おすすめ"), filled: true)
                        }
                        if plan == .yearly && store.isEligibleForTrial {
                            tag(String(localized: "1週間無料"), filled: false)
                        }
                    }
                    Text(Self.planDetail(plan, product: product))
                        .font(.caption)
                        .foregroundColor(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(Self.priceText(plan, product: product))
                    .font(.headline.monospacedDigit())
                    .foregroundColor(theme.text)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.cardBackground2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? accent : theme.secondaryText.opacity(0.2), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel("\(plan.name)、\(Self.priceText(plan, product: product))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func tag(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.caption2.bold())
            .foregroundColor(filled ? ThemePreset.readableText(on: accent) : accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(filled ? accent : accent.opacity(0.12)))
    }

    // MARK: 買うボタン

    private var buyButton: some View {
        Button {
            Task { await store.purchase(selected) }
        } label: {
            Group {
                if store.purchaseState == .purchasing {
                    ProgressView().tint(ThemePreset.readableText(on: accent))
                } else {
                    Text(buyTitle).font(.headline)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(accent))
            .foregroundColor(ThemePreset.readableText(on: accent))
        }
        .buttonStyle(.plain)
        .disabled(isBusy || store.products[selected] == nil)
    }

    private var buyTitle: String {
        guard let product = store.products[selected] else { return String(localized: "購入") }
        switch selected {
        case .yearly:
            return store.isEligibleForTrial ? String(localized: "1週間無料で試す") : String(localized: "\(product.displayPrice)／年で始める")
        case .monthly:
            return String(localized: "\(product.displayPrice)／月で始める")
        case .lifetime:
            return String(localized: "\(product.displayPrice)で購入")
        }
    }

    // MARK: 自動更新の説明と、規約のリンク

    private var legalNote: some View {
        VStack(spacing: 6) {
            Text(Self.renewalNote(selected, trial: selected == .yearly && store.isEligibleForTrial,
                                  price: store.products[selected]?.displayPrice))
                .font(.caption2)
                .foregroundColor(theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Link("利用規約", destination: TravoryLinks.termsOfUse)
                if let privacy = TravoryLinks.privacyPolicy {
                    Link("プライバシーポリシー", destination: privacy)
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundColor(accent)
        }
        .padding(.horizontal, 4)
    }

    // MARK: 文言（テストで確かめる）

    /// 行の右に出す値段（「600円／年」）
    static func priceText(_ plan: ProStore.Plan, product: Product) -> String {
        switch plan {
        case .yearly: return String(localized: "\(product.displayPrice)／年")
        case .monthly: return String(localized: "\(product.displayPrice)／月")
        case .lifetime: return product.displayPrice
        }
    }

    /// 行の下の一言
    static func planDetail(_ plan: ProStore.Plan, product: Product) -> String {
        switch plan {
        case .yearly:
            // 通貨の決まりの桁で出す（円は整数、ドルはセントまで。整数に丸めるとドルで「約$0」になっていた）
            let perMonth = (product.price / 12).formatted(product.priceFormatStyle)
            return String(localized: "1か月あたり約\(perMonth)。いつでも解約できます")
        case .monthly:
            return String(localized: "旅行の多い時期だけでも。いつでも解約できます")
        case .lifetime:
            return String(localized: "一度だけのお支払いで、ずっと使えます")
        }
    }

    /// 買うボタンの下の、自動更新の説明
    static func renewalNote(_ plan: ProStore.Plan, trial: Bool, price: String?) -> String {
        let cancel = String(localized: "解約は、設定アプリの「Apple Account」→「サブスクリプション」からいつでもできます。")
        switch plan {
        case .lifetime:
            return String(localized: "買い切りは一度だけのお支払いです。自動で更新されることはありません。")
        case .yearly:
            let price = price.map { String(localized: "\($0)／年") } ?? String(localized: "年額")
            let head = trial ? String(localized: "1週間の無料期間のあと、\(price)が請求されます。無料期間中に解約すれば、お支払いはありません。") : ""
            return head + String(localized: "期間が終わる24時間前までに解約しない限り、1年ごとに自動で更新され、\(price)が Apple Account に請求されます。") + cancel
        case .monthly:
            let price = price.map { String(localized: "\($0)／月") } ?? String(localized: "月額")
            return String(localized: "期間が終わる24時間前までに解約しない限り、1か月ごとに自動で更新され、\(price)が Apple Account に請求されます。") + cancel
        }
    }
}
