import Foundation

/// この端末で確かめた買い切りの控え（4.5、ご報告から）。
///
/// App Store が答えるのは、設定の「メディアと購入」に入っているアカウントの購入だけ。そのアカウントを
/// 切り替えると、買い切りを買った人でも「持っていない」と返り、Pro が使えなくなっていた。
/// 一度確かめた買い切りを覚えておき、**同じ人がサインインしている間は** Pro のままにする。
///
/// - 買い切りを自分で買ったときだけ控える（月額・年額は期限があり、ファミリー共有は外れることがあるため）
/// - 返金されていたら控えを捨てる。返金は、買ったアカウントに戻したときに分かる
/// - 試しの購入（TestFlight・開発中）の控えは、配信版では使わない
nonisolated struct LifetimeProof: Codable, Equatable {
    static let storageKey = "LifetimeProof_v1"

    /// Travory にサインインしている人（Sign in with Apple の ID）
    var userId: String
    /// 買った記録の番号（返金された購入が、この控えのものかを見分ける）
    var originalTransactionId: UInt64
    /// 本番で買ったものか
    var isProduction: Bool

    /// App Store がいま答えた買い切りの様子
    enum StoreAnswer: Equatable {
        /// 自分で買った買い切りがある
        case owned(originalTransactionId: UInt64, isProduction: Bool)
        /// 買い切りは返金されている
        case refunded(originalTransactionId: UInt64)
        /// 買い切りの記録が無い（買っていないか、別のアカウントに切り替えている）
        case none
    }

    /// App Store の答えに合わせて、控えを新しくする
    static func updated(_ proof: LifetimeProof?, answer: StoreAnswer, userId: String?) -> LifetimeProof? {
        switch answer {
        case let .owned(id, isProduction):
            guard let userId, !userId.isEmpty else { return proof }
            return LifetimeProof(userId: userId, originalTransactionId: id, isProduction: isProduction)
        case let .refunded(id):
            return proof?.originalTransactionId == id ? nil : proof
        case .none:
            return proof
        }
    }

    /// この控えで Pro を使えるか
    func grantsPro(userId: String?, acceptsTestPurchases: Bool) -> Bool {
        userId == self.userId && (isProduction || acceptsTestPurchases)
    }

    // MARK: 保存

    static func load(from defaults: UserDefaults = .standard) -> LifetimeProof? {
        defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(LifetimeProof.self, from: $0) }
    }

    static func store(_ proof: LifetimeProof?, in defaults: UserDefaults = .standard) {
        guard let proof, let data = try? JSONEncoder().encode(proof) else {
            defaults.removeObject(forKey: storageKey)
            return
        }
        defaults.set(data, forKey: storageKey)
    }
}
