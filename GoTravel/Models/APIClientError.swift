import Foundation

// MARK: - API Client Error
enum APIClientError: Error {
    case authenticationError
    case networkError
    case parseError
    case firestoreError(Error)
    case storageError(Error)
    case notFound
    case unknown(Error)

    var localizedDescription: String {
        switch self {
        case .authenticationError:
            return String(localized: "ログインしていません")
        case .networkError:
            return String(localized: "ネットワークエラーが発生しました")
        case .parseError:
            return String(localized: "データの解析に失敗しました")
        case .firestoreError(let error):
            return String(localized: "Firestoreエラー: \(error.localizedDescription)")
        case .storageError(let error):
            return String(localized: "Storageエラー: \(error.localizedDescription)")
        case .notFound:
            return String(localized: "データが見つかりませんでした")
        case .unknown(let error):
            return String(localized: "不明なエラー: \(error.localizedDescription)")
        }
    }
}
