import Foundation

/// MetricKit から届いた診断（JSON）を、送るための短い文にまとめる。
///
/// **個人の情報は入れない。** 入るのは、落ちた・固まった場所（どの部品の何バイト目か）、
/// 落ち方の種類、アプリと OS の版、機種、止められた回数だけ。旅行計画や写真などのデータは含まれない。
///
/// 場所は記号の名前ではなく「部品の UUID とずれ」で届く。読み解くには、そのビルドの dSYM と
/// `atos -arch arm64 -o GoTravel.app.dSYM/Contents/Resources/DWARF/GoTravel -l 0x100000000 <ずれ+0x100000000>` を使う
///
/// JSON の形は Apple の `MXDiagnosticPayload.jsonRepresentation()` / `MXMetricPayload.jsonRepresentation()`。
/// 鍵の名前が変わっても落ちないよう、辞書として読み、無い鍵は飛ばす
enum DiagnosticsSummary {

    /// 落ちたときの処理の段を、上から何段まで送るか
    static let maxFrames = 30
    /// 1回に送る文の長さの上限（CloudKit の1件の大きさに余裕を持たせる）
    static let maxLength = 12_000

    /// いま動いているアプリの版とビルド番号。1日分の計測には版が入っていないことがあるので、
    /// ビルド番号が同じならこれで補う（3.5）
    typealias AppVersion = (version: String, build: String)
    static var currentApp: AppVersion? {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String,
              let build = info?["CFBundleVersion"] as? String else { return nil }
        return (version, build)
    }

    // MARK: 落ちた・固まった（MXDiagnosticPayload）

    /// 診断の JSON から、落ちた・固まったことをまとめた文。何も無ければ nil
    static func diagnostics(fromJSON data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var sections: [String] = []

        for crash in root["crashDiagnostics"] as? [[String: Any]] ?? [] {
            let meta = crash["diagnosticMetaData"] as? [String: Any] ?? [:]
            var lines = [String(localized: "■ 落ちた"), versionLine(meta)]
            if let type = meta["exceptionType"] { lines.append("例外の種類: \(type)  コード: \(meta["exceptionCode"] ?? "-")  シグナル: \(meta["signal"] ?? "-")") }
            if let reason = meta["terminationReason"] as? String {
                // 固まって止められたのが裏にいるときなら、使っている人の画面には出ていない（3.5）
                if reason.contains("WatchdogVisibility: Background") {
                    lines.append(String(localized: "※ 裏にいるときに止められた（画面には出ていない）"))
                }
                lines.append(String(localized: "理由: \(reason)"))
            }
            if let message = (crash["exceptionReason"] as? [String: Any])?["composedMessage"] as? String {
                lines.append(String(localized: "例外: \(message)"))
            }
            lines.append(contentsOf: frames(of: crash["callStackTree"]))
            sections.append(lines.joined(separator: "\n"))
        }

        for hang in root["hangDiagnostics"] as? [[String: Any]] ?? [] {
            let meta = hang["diagnosticMetaData"] as? [String: Any] ?? [:]
            var lines = [String(localized: "■ 固まった"), versionLine(meta)]
            if let duration = meta["hangDuration"] { lines.append("固まった時間: \(duration)") }
            lines.append(contentsOf: frames(of: hang["callStackTree"]))
            sections.append(lines.joined(separator: "\n"))
        }

        guard !sections.isEmpty else { return nil }
        return String(sections.joined(separator: "\n\n").prefix(maxLength))
    }

    // MARK: 止められた回数（MXMetricPayload）

    /// 1日分の計測の JSON から、ふつうでない終わり方（メモリ上限・落ちた・固まって止められた）の回数。
    /// ふつうの終わり方しか無ければ nil
    ///
    /// **裏にいるときにメモリ不足で止められたのは数えない（3.5）。** iOS がほかのアプリのためにメモリを空けただけで、
    /// どのアプリにも起きる。使っている人は気づかず、次に開くと最初から起動するだけ。
    /// 3.4 ではこれも送っていたので、落ちていないのに「落ちた報告」が並んでしまった
    static func exits(fromJSON data: Data, currentApp: AppVersion? = currentApp) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exits = root["applicationExitMetrics"] as? [String: Any] else { return nil }
        var lines: [String] = []
        for (scope, label) in [("foregroundExitData", String(localized: "画面に出ているとき")), ("backgroundExitData", String(localized: "裏にいるとき"))] {
            guard let counts = exits[scope] as? [String: Any] else { continue }
            let abnormal = counts
                .compactMap { key, value -> (String, Int)? in
                    guard let count = (value as? NSNumber)?.intValue, count > 0,
                          // 「Normal」を含むかで見ると「Abnormal」まで外れるので、頭で見る
                          !key.hasPrefix("cumulativeNormal"),
                          !(scope == "backgroundExitData" && key.contains("MemoryPressure")) else { return nil }
                    return (exitLabel(key), count)
                }
                .sorted { $0.0 < $1.0 }
            guard !abnormal.isEmpty else { continue }
            lines.append("\(label): " + abnormal.map { "\($0.0) \($0.1)回" }.joined(separator: "、"))
        }
        guard !lines.isEmpty else { return nil }
        let meta = root["metaData"] as? [String: Any] ?? [:]
        // どの日の分か（4.4）。何日分かまとめて届くと同じ文が並び、二重に届いたのと見分けられなかった
        let day = (root["timeStampBegin"] as? String).map { String($0.prefix(10)) }
        return ([String(localized: "■ ふつうでない終わり方（1日分）"), versionLine(meta, currentApp: currentApp)]
                + (day.map { [String(localized: "日付: \($0)")] } ?? []) + lines).joined(separator: "\n")
    }

    // MARK: - Helpers

    /// 版が無くてもビルド番号がいまのアプリと同じなら、いまの版を入れる（3.4 では「?（30）」になっていた）
    private static func versionLine(_ meta: [String: Any], currentApp: AppVersion? = nil) -> String {
        let build = meta["appBuildVersion"] as? String ?? "?"
        let app = meta["appVersion"] as? String
            ?? (currentApp?.build == build ? currentApp?.version : nil)
            ?? "?"
        let os = meta["osVersion"] as? String ?? "?"
        let device = meta["deviceType"] as? String ?? "?"
        return String(localized: "版: \(app)（\(build)） / \(os) / \(device)")
    }

    /// 落ちた（または固まった）スレッドの処理の段を、上から順に1行ずつ
    static func frames(of tree: Any?) -> [String] {
        guard let tree = tree as? [String: Any],
              let stacks = tree["callStacks"] as? [[String: Any]] else { return [] }
        let stack = stacks.first { ($0["threadAttributed"] as? Bool) == true } ?? stacks.first
        var result: [String] = []
        var frame = (stack?["callStackRootFrames"] as? [[String: Any]])?.first
        while let current = frame, result.count < maxFrames {
            let binary = current["binaryName"] as? String ?? "?"
            let offset = (current["offsetIntoBinaryTextSegment"] as? NSNumber)?.uint64Value ?? 0
            let uuid = (current["binaryUUID"] as? String).map { " [\($0.prefix(8))]" } ?? ""
            result.append("  \(result.count)  \(binary) +0x\(String(offset, radix: 16))\(uuid)")
            frame = (current["subFrames"] as? [[String: Any]])?.first
        }
        return result
    }

    /// 「cumulativeMemoryResourceLimitExitCount」→「メモリの上限」
    private static func exitLabel(_ key: String) -> String {
        let names: [(String, String)] = [
            ("MemoryResourceLimit", String(localized: "メモリの上限で止められた")),
            ("MemoryPressure", String(localized: "メモリ不足で止められた")),
            ("AppWatchdog", String(localized: "固まって止められた")),
            ("Watchdog", String(localized: "固まって止められた")),
            ("BadAccess", String(localized: "落ちた（不正なメモリ参照）")),
            ("IllegalInstruction", String(localized: "落ちた（不正な命令）")),
            ("Abnormal", String(localized: "落ちた（そのほか）")),
            ("CPUResourceLimit", String(localized: "CPU の使いすぎで止められた")),
            ("BackgroundTaskAssertionTimeout", String(localized: "裏での処理が長すぎて止められた")),
            ("SuspendedWithLockedFile", String(localized: "ファイルを開いたまま止められた"))
        ]
        return names.first { key.contains($0.0) }?.1 ?? key
    }
}
