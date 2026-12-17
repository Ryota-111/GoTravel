import Foundation
import MetricKit

/// MetricKit から届く「落ちた・固まった・止められた」の情報を受け取り、開発者に送る（3.4）。
///
/// - iOS が1日に1回ほど、前の日の計測（止められた回数）を渡してくる。落ちた・固まった記録は、次に起動したときに届く
/// - **メモリ不足で iOS に止められた回数も分かる。** 旅のダイジェストで落ちていた件はこれで、
///   ふつうのクラッシュの記録には残らなかった
/// - 送るのは `DiagnosticsSummary` がまとめた文だけ（個人の情報は入らない）。送り先はご意見と同じ CloudKit の公開データベース
/// - 設定（ヘルプ・サポート）の「不具合の情報を送る」をオフにしていれば、受け取っても送らない
/// - 送れなかった分は端末に取っておき、次に起動したときに送り直す
final class DiagnosticsReporter: NSObject, MXMetricManagerSubscriber {

    static let shared = DiagnosticsReporter()

    /// 送るかどうか（設定のスイッチ）。初めは送る
    static let enabledKey = "sendsDiagnostics"
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// まだ送れていない文
    private let pendingKey = "pendingDiagnostics"
    /// 取っておく数の上限（送れないまま溜まり続けないように）
    private let maxPending = 5

    private let defaults: UserDefaults
    private let isEnabled: () -> Bool
    private let send: (String) async -> Bool

    /// 送っている最中か。送るのは一度に1つの流れだけにする（4.4）
    @MainActor private var isFlushing = false
    /// 送っている最中に増えた分があり、終わったらもう一回りする
    @MainActor private var needsAnotherPass = false

    private override convenience init() {
        self.init(defaults: .standard, isEnabled: { DiagnosticsReporter.isEnabled },
                  send: { await FeedbackService.shared.submitDiagnostic($0) })
    }

    /// テストでは、取っておく場所と送り先を差し替える
    init(defaults: UserDefaults, isEnabled: @escaping () -> Bool, send: @escaping (String) async -> Bool) {
        self.defaults = defaults
        self.isEnabled = isEnabled
        self.send = send
        super.init()
    }

    /// 起動時に1回呼ぶ。MetricKit に登録し、前に送れなかった分を送り直す
    func start() {
        MXMetricManager.shared.add(self)
        Task { await flush() }
    }

    // MARK: MXMetricManagerSubscriber

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let texts = payloads.compactMap { DiagnosticsSummary.diagnostics(fromJSON: $0.jsonRepresentation()) }
        Task { await enqueue(texts) }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        let texts = payloads.compactMap { DiagnosticsSummary.exits(fromJSON: $0.jsonRepresentation()) }
        Task { await enqueue(texts) }
    }

    // MARK: 送る

    /// MetricKit を通さずに、アプリが自分で気づいたことを送る（3.8。データを開けなかったときなど）
    func report(_ text: String) {
        Task { await enqueue([text]) }
    }

    /// 取っておく文に足して送る。足すのも送るのもメインスレッドで順に行う
    @MainActor
    func enqueue(_ texts: [String]) async {
        guard isEnabled(), !texts.isEmpty else { return }
        var pending = defaults.stringArray(forKey: pendingKey) ?? []
        pending.append(contentsOf: texts)
        defaults.set(Array(pending.suffix(maxPending)), forKey: pendingKey)
        await flush()
    }

    /// 取っておいた文を順に送る。送れたものだけ消す。
    ///
    /// **同時に2つの流れで送らない（4.4）。** 以前は起動時の送り直しと、MetricKit から届いた分の送信が
    /// 同時に走ることがあり、どちらも同じ1通目を送って、開発者に同じ記録が2通ずつ届いていた。
    /// 送っている間に増えた分も上書きで消していた。送っている最中に呼ばれたら、終わってからもう一回りする
    @MainActor
    func flush() async {
        guard isEnabled() else {
            // オフにしたら、取っておいた分も捨てる
            defaults.removeObject(forKey: pendingKey)
            return
        }
        guard !isFlushing else {
            needsAnotherPass = true
            return
        }
        isFlushing = true
        defer { isFlushing = false }
        repeat {
            needsAnotherPass = false
            // 送るたびに読み直す（送っている間に足された分を消さないように）
            while let text = (defaults.stringArray(forKey: pendingKey) ?? []).first {
                guard await send(text) else { return }
                var pending = defaults.stringArray(forKey: pendingKey) ?? []
                if let index = pending.firstIndex(of: text) { pending.remove(at: index) }
                defaults.set(pending, forKey: pendingKey)
            }
        } while needsAnotherPass
    }
}
