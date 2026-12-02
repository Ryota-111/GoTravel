import Testing
import Foundation
@testable import GoTravel

/// Travory Pro の買い方（4.0。年額・月額・買い切り）
@MainActor
struct ProPlanTests {

    @Test("商品IDから買い方が分かる。買い切りは前からの商品IDのまま")
    func productIds() {
        #expect(ProStore.Plan(productId: "com.gmail.taismryotasis.Travory.pro.themes") == .lifetime)
        #expect(ProStore.Plan(productId: "com.gmail.taismryotasis.Travory.pro.yearly") == .yearly)
        #expect(ProStore.Plan(productId: "com.gmail.taismryotasis.Travory.pro.monthly") == .monthly)
        #expect(ProStore.Plan(productId: "com.gmail.taismryotasis.Travory.tip.small") == nil)
        #expect(ProStore.productId == ProStore.Plan.lifetime.productId)
        #expect(!ProStore.Plan.lifetime.isSubscription && ProStore.Plan.yearly.isSubscription)
    }

    @Test("年額と月額は、自動で更新されることと値段・解約のしかたを書く")
    func renewalNotes() {
        let yearly = ProPlanPicker.renewalNote(.yearly, trial: false, price: "¥600")
        #expect(yearly.contains("自動で更新") && yearly.contains("¥600／年") && yearly.contains("解約"))
        let trial = ProPlanPicker.renewalNote(.yearly, trial: true, price: "¥600")
        #expect(trial.hasPrefix("1週間の無料期間のあと") && trial.contains("お支払いはありません"))
        let monthly = ProPlanPicker.renewalNote(.monthly, trial: false, price: "¥300")
        #expect(monthly.contains("¥300／月") && monthly.contains("1か月ごと"))
        let lifetime = ProPlanPicker.renewalNote(.lifetime, trial: false, price: "¥980")
        #expect(lifetime.contains("自動で更新されることはありません"))
    }
}
