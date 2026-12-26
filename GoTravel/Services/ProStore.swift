import Foundation
import StoreKit
import SwiftUI
import Combine

/// Travory Pro の購入を管理する。
/// TipStore（投げ銭・消耗型）とは別物で、こちらは Pro を使えるかの判定を持つ。
///
/// 4.0 から、買い切りに加えて月額・年額（自動更新のサブスクリプション）も選べる。
/// どれか1つでも持っていれば Pro。前に買い切りを買った人は、これまでどおりずっと Pro
@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()

    /// 買い方
    enum Plan: String, CaseIterable, Identifiable {
        case yearly, monthly, lifetime

        var id: String { rawValue }

        /// App Store Connect に登録する商品ID。買い切りは 3.0 からの商品（名前は昔のテーマ用のまま）
        var productId: String {
            switch self {
            case .yearly: return "com.gmail.taismryotasis.Travory.pro.yearly"
            case .monthly: return "com.gmail.taismryotasis.Travory.pro.monthly"
            case .lifetime: return "com.gmail.taismryotasis.Travory.pro.themes"
            }
        }

        var name: String {
            switch self {
            case .yearly: return String(localized: "年額")
            case .monthly: return String(localized: "月額")
            case .lifetime: return String(localized: "買い切り")
            }
        }

        /// 自動で更新されるか
        var isSubscription: Bool { self != .lifetime }

        init?(productId: String) {
            guard let plan = Plan.allCases.first(where: { $0.productId == productId }) else { return nil }
            self = plan
        }
    }

    /// 買い切りの商品ID（前からの呼び名）
    static let productId = Plan.lifetime.productId
    /// 月額・年額の入っているグループ（App Store Connect の「サブスクリプショングループ」）
    static let subscriptionGroupName = "Travory Pro"

    /// 読み込めた商品（買い方ごと）
    @Published private(set) var products: [Plan: Product] = [:]
    /// いま使っている買い方。買い切りと月額・年額の両方を持っていれば買い切り
    @Published private(set) var activePlan: Plan?
    /// 月額・年額の次の更新日（解約していれば、使える最後の日）
    @Published private(set) var renewalDate: Date?
    /// 月額・年額を解約していて、次の更新日で終わるか
    @Published private(set) var willExpire = false
    /// 無料で試せるか（年額の1週間。前にこのグループで試した・買ったことがあると使えない）
    @Published private(set) var isEligibleForTrial = false

    /// 買い切りの商品（前からの呼び名）
    var product: Product? { products[.lifetime] }

    /// 購入済みか。
    ///
    /// 起動直後は StoreKit への問い合わせがまだ終わっていない。
    /// false から始めると、**購入済みの人にも一瞬「未購入向けの表示」が見える**
    /// （写真の注意書きなど）。前回の結果を覚えておいて、そこから始める。
    /// 数百ミリ秒後に `refreshEntitlements()` が本当の値で上書きする。
    ///
    /// **この値は表示にだけ使う。** 写真を預けるかどうかの判定は
    /// `refreshEntitlements()` が確かめた結果だけで決める（`PhotoSyncService`）
    @Published private(set) var isPurchased = UserDefaults.standard.bool(forKey: ProStore.purchasedCacheKey)

    private static let purchasedCacheKey = "ProPurchasedCache_v1"
    @Published private(set) var loadingState: LoadingState = .loading
    @Published private(set) var purchaseState: PurchaseState = .idle

    private var updatesTask: Task<Void, Never>?

    enum LoadingState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    enum PurchaseState: Equatable {
        case idle
        case purchasing
        case restoring
        case success
        case failed(String)
    }

    /// 買い切りの表示用の価格。読み込めていないときは nil
    var displayPrice: String? { product?.displayPrice }

    private var activeObserver: NSObjectProtocol?

    private init() {
        Task {
            await refreshEntitlements()
            await loadProduct()
        }
        updatesTask = Task { await listenForTransactionUpdates() }
        // 月額・年額は期限が来ると終わる（知らせは来ない）。アプリに戻るたびに確かめ直す
        activeObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { _ in
            Task { @MainActor in await ProStore.shared.refreshEntitlements() }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    // MARK: - Transaction Updates Listener
    private func listenForTransactionUpdates() async {
        for await result in Transaction.updates {
            if case .verified(let transaction) = result {
                await transaction.finish()
                await refreshEntitlements()
            }
        }
    }

    // MARK: - Load Product
    func loadProduct() async {
        loadingState = .loading
        do {
            let fetched = try await Product.products(for: Plan.allCases.map(\.productId))
            var loaded: [Plan: Product] = [:]
            for product in fetched {
                if let plan = Plan(productId: product.id) { loaded[plan] = product }
            }
            products = loaded
            if let yearly = loaded[.yearly], let subscription = yearly.subscription,
               subscription.introductoryOffer != nil {
                isEligibleForTrial = await subscription.isEligibleForIntroOffer
            } else {
                isEligibleForTrial = false
            }
            loadingState = loaded.isEmpty
                ? .failed(String(localized: "商品が見つかりません。App Store Connect の商品IDを確認してください。"))
                : .loaded
        } catch {
            loadingState = .failed(error.localizedDescription)
        }
    }

    // MARK: - Entitlements
    /// 所有しているかを調べ直し、テーマ側にも反映する
    func refreshEntitlements() async {
        var owned = false
        var plans: Set<Plan> = []
        var subscriptionEnd: Date?
        var lifetime: LifetimeProof.StoreAnswer = .none
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  let plan = Plan(productId: transaction.productID),
                  transaction.revocationDate == nil else { continue }
            // 月額・年額は、期限の切れたものも返ることがあるので確かめる
            if let expiration = transaction.expirationDate, expiration < Date() { continue }
            owned = true
            plans.insert(plan)
            if plan.isSubscription { subscriptionEnd = transaction.expirationDate }
            if plan == .lifetime, transaction.ownershipType == .purchased {
                lifetime = .owned(originalTransactionId: transaction.originalID, isProduction: transaction.environment == .production)
            }
        }
        // 「メディアと購入」を別のアカウントに切り替えていると、買い切りの記録が見えない。
        // この端末で前に確かめてあれば、同じ人が使っている間は Pro のままにする（4.5、`LifetimeProof`）
        if await holdsLifetimeProof(answer: lifetime) {
            owned = true
            plans.insert(.lifetime)
        }
        activePlan = plans.contains(.lifetime) ? .lifetime : (plans.contains(.yearly) ? .yearly : plans.first)
        renewalDate = activePlan?.isSubscription == true ? subscriptionEnd : nil
        willExpire = await subscriptionWillExpire()
        #if DEBUG
        // 開発用のビルドだけ、起動引数 `-TravoryProPreview YES` で Pro として動かす（App Store の動画・画面を撮るため）
        if UserDefaults.standard.bool(forKey: "TravoryProPreview") { owned = true }
        #endif
        isPurchased = owned
        UserDefaults.standard.set(owned, forKey: ProStore.purchasedCacheKey)
        ThemeManager.shared.setPremiumUnlocked(owned)
        // 写真の iCloud 同期も買い切りに含まれる。
        // 買った直後は、それまでの写真を預けるところから始まる
        PhotoSyncService.shared.setEnabled(owned)
    }

    /// 控えを App Store の答えに合わせて新しくし、控えで Pro を使えるかを返す
    private func holdsLifetimeProof(answer: LifetimeProof.StoreAnswer) async -> Bool {
        var answer = answer
        // 持っていないと返ったのが、返金のためかを確かめる（`currentEntitlements` は返金された購入を返さない）
        if answer == .none, case .verified(let latest)? = await Transaction.latest(for: Self.productId),
           latest.revocationDate != nil {
            answer = .refunded(originalTransactionId: latest.originalID)
        }
        let userId = UserDefaults.standard.string(forKey: "appleSignInUserId")
        let saved = LifetimeProof.load()
        let proof = LifetimeProof.updated(saved, answer: answer, userId: userId)
        if proof != saved { LifetimeProof.store(proof) }
        #if DEBUG
        let acceptsTestPurchases = true
        #else
        let acceptsTestPurchases = false
        #endif
        return proof?.grantsPro(userId: userId, acceptsTestPurchases: acceptsTestPurchases) ?? false
    }

    /// 月額・年額の自動更新を止めているか
    private func subscriptionWillExpire() async -> Bool {
        guard let subscription = products[.yearly]?.subscription ?? products[.monthly]?.subscription,
              let statuses = try? await subscription.status else { return false }
        for status in statuses where status.state == .subscribed || status.state == .inGracePeriod {
            if case .verified(let info) = status.renewalInfo { return !info.willAutoRenew }
        }
        return false
    }

    // MARK: - Purchase

    /// 買い切りを買う（前からの呼び名）
    func purchase() async {
        await purchase(.lifetime)
    }

    func purchase(_ plan: Plan) async {
        guard let product = products[plan] else {
            purchaseState = .failed(String(localized: "商品を読み込めていません"))
            return
        }

        purchaseState = .purchasing
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    await refreshEntitlements()
                    if plan == .yearly { isEligibleForTrial = false }
                    purchaseState = .success
                case .unverified:
                    purchaseState = .failed(String(localized: "購入の検証に失敗しました"))
                }
            case .userCancelled:
                purchaseState = .idle
            case .pending:
                // 承認待ち。完了すると Transaction.updates 側で拾う
                purchaseState = .idle
            @unknown default:
                purchaseState = .idle
            }
        } catch {
            purchaseState = .failed(String(localized: "購入に失敗しました"))
        }
    }

    // MARK: - Restore
    func restore() async {
        purchaseState = .restoring
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            purchaseState = isPurchased ? .success : .failed(String(localized: "復元できる購入がありませんでした"))
        } catch {
            purchaseState = .failed(String(localized: "復元に失敗しました"))
        }
    }

    func resetState() {
        purchaseState = .idle
    }
}
