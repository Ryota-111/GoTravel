import Foundation
import CloudKit
import UIKit

/// 要望や不具合の報告を CloudKit のパブリックDBへ送る。
///
/// メールアプリの設定に左右されず、アプリを離れずに送れるようにするためのもの。
/// バージョンや機種を自動で添えることで、どの環境で起きたのかを聞き返さずに済むようにしている。
@MainActor
final class FeedbackService {
    static let shared = FeedbackService()

    /// CloudKit 側のレコードタイプ名。Console で中身を読むときの名前でもある
    static let recordType = "Feedback"

    /// 本文の上限。CloudKit の String は十分長く入るが、読む側が破綻しない範囲に収める
    static let messageLimit = 2000

    enum SubmitError: LocalizedError {
        case emptyMessage
        case rateLimited
        case iCloudUnavailable
        case failed

        var errorDescription: String? {
            switch self {
            case .emptyMessage:
                return String(localized: "内容を入力してください。")
            case .rateLimited:
                return String(localized: "本日の送信上限に達しました。お手数ですが、明日以降にお試しください。")
            case .iCloudUnavailable:
                return ICloudGuidanceText.feedbackUnavailable
            case .failed:
                return String(localized: "送信できませんでした。通信環境をご確認のうえ、もう一度お試しください。")
            }
        }
    }

    /// 誤操作や連投で埋まらないよう、端末側で1日の件数を抑える
    private let dailyLimit = 3
    private let historyKey = "feedbackSubmittedAt"

    private let container = CKContainer(identifier: "iCloud.com.gmail.taismryotasis.Travory")

    private init() {}

    var remainingToday: Int {
        max(0, dailyLimit - todaysSubmissions().count)
    }

    /// - Parameter diagnostics: データの診断の結果（`DataDiagnostics.text`）。本文の後ろに添える。
    ///   レコードに項目を足すと Production へのスキーマ反映が要るため、本文に入れて送る
    func submit(kind: FeedbackKind, message: String, contactEmail: String, diagnostics: String? = nil) async throws {
        let typed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty || diagnostics != nil else { throw SubmitError.emptyMessage }
        var body = String(typed.prefix(Self.messageLimit))
        if let diagnostics {
            body += (body.isEmpty ? "" : "\n\n") + String(localized: "--- データの診断 ---\n") + diagnostics
        }
        guard remainingToday > 0 else { throw SubmitError.rateLimited }

        // サインインしていないと保存が必ず失敗するので、送信前に理由を出し分ける
        let status = try? await container.accountStatus()
        guard status == .available else { throw SubmitError.iCloudUnavailable }

        let record = CKRecord(recordType: Self.recordType)
        record["kind"] = kind.rawValue as CKRecordValue
        record["message"] = body as CKRecordValue
        record["contactEmail"] = contactEmail.trimmingCharacters(in: .whitespacesAndNewlines) as CKRecordValue
        record["appVersion"] = Self.appVersion as CKRecordValue
        record["osVersion"] = UIDevice.current.systemVersion as CKRecordValue
        record["deviceModel"] = Self.deviceModel as CKRecordValue
        record["submittedAt"] = Date() as CKRecordValue

        do {
            _ = try await container.publicCloudDatabase.save(record)
        } catch {
            // 利用者には短い案内を出すが、原因が分からないと調べようがないので開発中は残す
            #if DEBUG
            if let ckError = error as? CKError {
                print("[FeedbackService] save failed: code=\(ckError.code.rawValue) \(ckError.localizedDescription)")
                print("[FeedbackService] detail: \(ckError)")
            } else {
                print("[FeedbackService] save failed: \(error)")
            }
            #endif
            throw SubmitError.failed
        }

        #if DEBUG
        print("[FeedbackService] saved to Development. CloudKit Console の Development で \(Self.recordType) を確認してください。")
        #endif

        recordSubmission()
    }

    // MARK: - 不具合の情報（MetricKit）

    /// MetricKit の診断（`DiagnosticsSummary` でまとめた文）を送る。
    ///
    /// ご意見と同じ `Feedback` に、種類 "diagnostic" として入れる（新しい種類のレコードを作ると、
    /// Production へのスキーマ反映が要るため）。ご意見の1日3件の上限には数えない。
    /// 連絡先は入れない。送れなければ false（呼び出し側が次の起動で送り直す）
    func submitDiagnostic(_ text: String) async -> Bool {
        guard (try? await container.accountStatus()) == .available else { return false }
        let record = CKRecord(recordType: Self.recordType)
        record["kind"] = "diagnostic" as CKRecordValue
        record["message"] = text as CKRecordValue
        record["contactEmail"] = "" as CKRecordValue
        record["appVersion"] = Self.appVersion as CKRecordValue
        record["osVersion"] = UIDevice.current.systemVersion as CKRecordValue
        record["deviceModel"] = Self.deviceModel as CKRecordValue
        record["submittedAt"] = Date() as CKRecordValue
        do {
            _ = try await container.publicCloudDatabase.save(record)
            return true
        } catch {
            #if DEBUG
            print("[FeedbackService] 不具合の情報を送れませんでした: \(error)")
            #endif
            return false
        }
    }

    // MARK: - 送信履歴

    private func todaysSubmissions() -> [Date] {
        let stored = UserDefaults.standard.array(forKey: historyKey) as? [Date] ?? []
        return stored.filter { Calendar.current.isDateInToday($0) }
    }

    private func recordSubmission() {
        var history = todaysSubmissions()
        history.append(Date())
        UserDefaults.standard.set(history, forKey: historyKey)
    }

    // MARK: - 環境情報

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    /// "iPhone16,2" のような機種識別子。UIDevice.model は "iPhone" しか返さず区別できない
    static var deviceModel: String {
        var systemInfo = utsname()
        uname(&systemInfo)

        let identifier = Mirror(reflecting: systemInfo.machine).children
            .reduce(into: "") { result, element in
                guard let value = element.value as? Int8, value != 0 else { return }
                result.append(Character(UnicodeScalar(UInt8(value))))
            }

        return identifier.isEmpty ? UIDevice.current.model : identifier
    }
}
