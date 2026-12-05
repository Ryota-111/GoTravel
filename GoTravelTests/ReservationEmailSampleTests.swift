import Testing
import Foundation
import UIKit
@testable import GoTravel

/// 実際の予約確認メールで、読み取りの精度を測る。
///
/// メールは個人情報を含むので、リポジトリには入れない。
/// `~/Developer/travory-reservation-emails/` に置いた `.txt` と、同じ名前の
/// `.expected.json`（正解）を比べ、結果を同じフォルダの `report.md` に書き出す。
/// 確認画面のスクリーンショット（`.png` `.jpg`）も同じように置ける（文字認識してから読む）。
///
/// **精度を測るためのもの。外れてもテストは失敗にしない**（読み取りの改善で数字を上げていく）。
/// フォルダやメールが無ければ飛ばす
struct ReservationEmailSampleTests {

    /// `/Users/<名前>/Developer/travory-reservation-emails`。
    /// シミュレーターの中からでも Mac のフォルダを読めるので、このファイルの場所からホームを割り出す
    static var samplesFolder: URL {
        let parts = URL(fileURLWithPath: #filePath).pathComponents
        let home = parts.count > 2 ? "/" + parts[1...2].joined(separator: "/") : NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Developer/travory-reservation-emails")
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic"]

    /// 精度を測るのは、頼んだときだけ（4.1）。
    /// 全部のテストと一緒に流すと、AI の読み取り（1回で約2分半）がほかのテストと取り合って、テストの実行ごと止まっていたため。
    /// 測るときは `TEST_RUNNER_TRAVORY_MEASURE=1 xcodebuild test … -only-testing:GoTravelTests/ReservationEmailSampleTests`
    static var measures: Bool {
        ProcessInfo.processInfo.environment["TRAVORY_MEASURE"] == "1" && !sampleFiles.isEmpty
    }

    /// サブフォルダ（「予約メールサンプル」など）の中も読む
    static var sampleFiles: [URL] {
        guard let enumerator = FileManager.default.enumerator(at: samplesFolder, includingPropertiesForKeys: nil) else { return [] }
        return enumerator.compactMap { $0 as? URL }
            .filter { ($0.pathExtension == "txt" && !$0.lastPathComponent.hasSuffix(".ocr.txt")) || imageExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path < $1.path }
    }

    /// メールはそのまま、画像は文字認識して、読み取りに渡す文字にする
    private static func sourceText(of file: URL) async throws -> String {
        guard imageExtensions.contains(file.pathExtension.lowercased()) else {
            return try String(contentsOf: file, encoding: .utf8)
        }
        guard let image = UIImage(contentsOfFile: file.path)?.cgImage else { return "" }
        let text = (try? await ReservationImageTextReader.text(from: image)) ?? ""
        // 読み違えたときに原因を追えるよう、読み取った文字を見本の横に残す（見本のフォルダは git にも iCloud にも入らない）
        try? text.write(to: file.deletingPathExtension().appendingPathExtension("ocr.txt"), atomically: true, encoding: .utf8)
        return text
    }

    /// 比べる項目。正解の JSON に書いた項目だけ比べる（null と書けば「読み取らないこと」が正解）
    private static let fields = ["kind", "title", "confirmationNumber", "transportNumber",
                                 "departurePlace", "arrivalPlace", "start", "arrival", "end", "cost", "seat"]

    @Test("実際のメールで精度を測る", .enabled(if: measures))
    func measureAccuracy() async throws {
        try await measure(reportName: "report.md", title: "予約メールの読み取り精度") { text, date in
            ReservationEmailParser.parse(text, referenceDate: date)
        }
    }

    /// 端末の中の AI（Foundation Models）で埋めたときの精度。AI が使えない環境では何もしない
    @Test("ルール＋AI で精度を測る", .enabled(if: measures))
    func measureAccuracyWithAI() async throws {
        guard #available(iOS 26.0, *), ReservationAIReader.isAvailable else {
            try? "AI（Foundation Models）が使えない環境のため測っていません\n"
                .write(to: Self.samplesFolder.appendingPathComponent("report-ai.md"), atomically: true, encoding: .utf8)
            return
        }
        try await measure(reportName: "report-ai.md", title: "予約の読み取り精度（ルール＋AI）") { text, date in
            await ReservationReader.read(text, referenceDate: date)
        }
    }

    private func measure(reportName: String, title: String,
                         read: (String, Date) async -> [ReservationDraft]) async throws {
        var fieldHits: [String: Int] = [:]
        var fieldTotals: [String: Int] = [:]
        // 外れ方を分けて数える（3.8）。誤った値を入れたのか、読めずに空けたのかで、重さが違う
        var fieldWrong: [String: Int] = [:]     // 正解と違う値を入れた
        var fieldMissing: [String: Int] = [:]   // 正解があるのに空けた
        var fieldSpurious: [String: Int] = [:]  // 正解は「無い」のに値を入れた
        var perfect = 0
        var measured = 0
        var lines: [String] = []

        for file in Self.sampleFiles {
            // サブフォルダのものは「フォルダ/名前」で出す
            let relative = file.path.replacingOccurrences(of: Self.samplesFolder.path + "/", with: "")
            let name = (relative as NSString).deletingPathExtension
            let expectedURL = file.deletingPathExtension().appendingPathExtension("expected.json")
            let text = try await Self.sourceText(of: file)

            guard let data = try? Data(contentsOf: expectedURL),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let expected = json["reservations"] as? [[String: Any]] else {
                lines.append("- `\(name)`：正解（.expected.json）がまだありません")
                continue
            }

            let referenceDate = (json["referenceDate"] as? String).flatMap(Self.parseDay) ?? Date()
            let drafts = await read(text, referenceDate)
            measured += 1

            var misses: [String] = []
            if drafts.count != expected.count {
                misses.append("件数 \(drafts.count)（正解 \(expected.count)）")
            }
            for (index, answer) in expected.enumerated() {
                let draft = index < drafts.count ? drafts[index] : nil
                for field in Self.fields where answer.keys.contains(field) {
                    let want = answer[field] as? String
                    let got = draft.flatMap { Self.value(of: field, in: $0) }
                    fieldTotals[field, default: 0] += 1
                    if want == got {
                        fieldHits[field, default: 0] += 1
                    } else {
                        switch (want, got) {
                        case (nil, _?): fieldSpurious[field, default: 0] += 1
                        case (_?, nil): fieldMissing[field, default: 0] += 1
                        default: fieldWrong[field, default: 0] += 1
                        }
                        misses.append("\(index + 1)件目の \(field)：\(got ?? "なし")（正解 \(want ?? "なし")）")
                    }
                }
            }

            if misses.isEmpty {
                perfect += 1
                lines.append("- `\(name)`：✅")
            } else {
                lines.append("- `\(name)`：" + misses.joined(separator: "、"))
            }
        }

        var report = ["# \(title)", "",
                      "測った日：\(Self.dayString(Date()))", "",
                      "**直さずに保存できた割合：\(perfect) / \(measured)**", "",
                      "誤った値（違う値・無いはずの値）は、空欄より重い外れ。0 を保つ", "",
                      "| 項目 | 正解 | 違う値を入れた | 無いはずの値を入れた | 空けた |", "|---|---|---|---|---|"]
        for field in Self.fields where fieldTotals[field] != nil {
            let hits = fieldHits[field] ?? 0
            let total = fieldTotals[field] ?? 0
            report.append("| \(field) | \(hits) / \(total)（\(total == 0 ? 0 : hits * 100 / total)%） | "
                          + "\(fieldWrong[field] ?? 0) | \(fieldSpurious[field] ?? 0) | \(fieldMissing[field] ?? 0) |")
        }
        let wrong = fieldWrong.values.reduce(0, +) + fieldSpurious.values.reduce(0, +)
        let checked = fieldTotals.values.reduce(0, +)
        report += ["", "**誤った値を入れた割合：\(wrong) / \(checked) 項目**　"
                   + "**読めずに空けた割合：\(fieldMissing.values.reduce(0, +)) / \(checked) 項目**"]
        report += ["", "## メールごと", ""] + lines

        let output = report.joined(separator: "\n")
        try? output.write(to: Self.samplesFolder.appendingPathComponent(reportName), atomically: true, encoding: .utf8)
        print(output)
    }

    // MARK: - 比べやすい形にする

    private static func value(of field: String, in draft: ReservationDraft) -> String? {
        switch field {
        case "kind": return draft.kind.rawValue
        case "title": return draft.title.isEmpty ? nil : draft.title
        case "confirmationNumber": return draft.confirmationNumber
        case "transportNumber": return draft.transportNumber
        case "departurePlace": return draft.departurePlace
        case "arrivalPlace": return draft.arrivalPlace
        case "start": return text(of: draft.start)
        case "arrival": return text(of: draft.arrival)
        case "end": return text(of: draft.end)
        // "6000"（円）
        case "cost": return draft.cost.map { String(Int($0)) }
        case "seat": return draft.seat
        default: return nil
        }
    }

    /// "2026-10-06 07:00"（時刻が無ければ "2026-10-06"）
    private static func text(of c: DateComponents?) -> String? {
        guard let c, let y = c.year, let m = c.month, let d = c.day else { return nil }
        guard let h = c.hour else { return String(format: "%04d-%02d-%02d", y, m, d) }
        return String(format: "%04d-%02d-%02d %02d:%02d", y, m, d, h, c.minute ?? 0)
    }

    private static func parseDay(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: string)
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
