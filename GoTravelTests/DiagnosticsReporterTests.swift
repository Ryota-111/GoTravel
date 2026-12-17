import Foundation
import Testing
@testable import GoTravel

/// 不具合の情報を、同じものを2通送らない（4.4。同じ記録が2通ずつ届いていた）
@MainActor
struct DiagnosticsReporterTests {
    /// 送った文を覚え、送るのに少し時間がかかる送り先
    @MainActor final class Outbox {
        var sent: [String] = []
        func send(_ text: String) async -> Bool {
            try? await Task.sleep(nanoseconds: 20_000_000)
            sent.append(text)
            return true
        }
    }

    private func makeDefaults() -> UserDefaults {
        let name = "DiagnosticsReporterTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func concurrentFlushesSendEachTextOnce() async {
        let defaults = makeDefaults()
        let outbox = Outbox()
        let reporter = DiagnosticsReporter(defaults: defaults, isEnabled: { true }, send: { await outbox.send($0) })
        defaults.set(["A"], forKey: "pendingDiagnostics")

        // 起動時の送り直しと、届いた分の送信が同時に走る
        async let first: Void = reporter.flush()
        async let second: Void = reporter.enqueue(["B"])
        _ = await (first, second)

        #expect(outbox.sent == ["A", "B"])
        #expect((defaults.stringArray(forKey: "pendingDiagnostics") ?? []).isEmpty)
    }

    @Test func failedSendKeepsText() async {
        let defaults = makeDefaults()
        let reporter = DiagnosticsReporter(defaults: defaults, isEnabled: { true }, send: { _ in false })
        await reporter.enqueue(["A"])
        #expect(defaults.stringArray(forKey: "pendingDiagnostics") == ["A"])
    }

    @Test func dailyExitsSayWhichDay() throws {
        let payload: [String: Any] = [
            "timeStampBegin": "2026-12-10 00:00:00 +0900",
            "applicationExitMetrics": ["foregroundExitData": ["cumulativeAppWatchdogExitCount": 1]]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let text = try #require(DiagnosticsSummary.exits(fromJSON: data))
        #expect(text.contains("日付: 2026-12-10"))
    }
}
