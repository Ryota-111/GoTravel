import Testing
import Foundation
@testable import GoTravel

/// 購入用のアカウントを切り替えても、買い切りの Pro が残る（4.5）
struct LifetimeProofTests {

    private let bought = LifetimeProof(userId: "me", originalTransactionId: 1, isProduction: true)

    @Test("買い切りを確かめたら控え、別のアカウントに切り替えて記録が見えなくなっても Pro のまま")
    func keepsProAfterSwitchingAccount() {
        let proof = LifetimeProof.updated(nil, answer: .owned(originalTransactionId: 1, isProduction: true), userId: "me")
        #expect(proof == bought)
        let afterSwitch = LifetimeProof.updated(proof, answer: .none, userId: "me")
        #expect(afterSwitch?.grantsPro(userId: "me", acceptsTestPurchases: false) == true)
    }

    @Test("別の人がサインインしているとき・サインインしていないときは使えない")
    func onlyForTheSamePerson() {
        #expect(!bought.grantsPro(userId: "other", acceptsTestPurchases: false))
        #expect(!bought.grantsPro(userId: nil, acceptsTestPurchases: false))
        // 誰か分からないうちは控えを作らない
        #expect(LifetimeProof.updated(nil, answer: .owned(originalTransactionId: 1, isProduction: true), userId: nil) == nil)
    }

    @Test("返金されたら控えを捨てる。別のアカウントの返金では捨てない")
    func refund() {
        #expect(LifetimeProof.updated(bought, answer: .refunded(originalTransactionId: 1), userId: "me") == nil)
        #expect(LifetimeProof.updated(bought, answer: .refunded(originalTransactionId: 9), userId: "me") == bought)
    }

    @Test("試しの購入の控えは、配信版では使わない")
    func testPurchase() {
        let test = LifetimeProof(userId: "me", originalTransactionId: 1, isProduction: false)
        #expect(!test.grantsPro(userId: "me", acceptsTestPurchases: false))
        #expect(test.grantsPro(userId: "me", acceptsTestPurchases: true))
    }

    @Test("一度も買っていなければ、何も控えない")
    func neverBought() {
        #expect(LifetimeProof.updated(nil, answer: .none, userId: "me") == nil)
    }

    @Test("保存して読み直せ、消せる")
    func storage() throws {
        let name = "LifetimeProofTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        LifetimeProof.store(bought, in: defaults)
        #expect(LifetimeProof.load(from: defaults) == bought)
        LifetimeProof.store(nil, in: defaults)
        #expect(LifetimeProof.load(from: defaults) == nil)
    }
}
