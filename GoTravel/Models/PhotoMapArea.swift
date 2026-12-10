import Foundation

/// フォトマップの1区画。日本のフォトマップは都道府県、世界のフォトマップは国（4.2）。
///
/// 写真の一覧・スライド・1枚の画面は、どちらの区画でも同じものを使う
enum PhotoMapArea: Hashable, Identifiable {
    case prefecture(Prefecture)
    /// ISO 3166-1 の2文字（"JP" "FR"）
    case country(String)
    /// 韓国の道・広域市、アメリカの州。ISO 3166-2（"KR-11" "US-CA"）（4.2）
    case region(String)

    var id: String {
        switch self {
        case .prefecture(let prefecture): return prefecture.rawValue
        case .country(let code): return "country-" + code
        case .region(let code): return "region-" + code
        }
    }

    /// 「東京都」「フランス」。国の名前は端末の言語で（iOS が持っている国名を使う）
    var name: String {
        switch self {
        case .prefecture(let prefecture): return prefecture.name
        case .country(let code): return Self.countryName(code)
        case .region(let code):
            let prefix = String(code.prefix(2))
            return PhotoMapShapes.forRegion(prefix)?.name(of: code) ?? code
        }
    }

    static func countryName(_ code: String) -> String {
        AppLanguage.locale.localizedString(forRegionCode: code) ?? code
    }

    /// 国旗の絵文字（"JP" → 🇯🇵）
    static func flag(_ code: String) -> String {
        code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined()
    }
}

// MARK: - 写真のファイル名と区画

/// 世界のフォトマップの写真は `country-FR__<UUID>.jpg`、韓国・アメリカの地図は `region-KR-11__<UUID>.jpg`。日本のフォトマップの `tokyo__<UUID>.jpg` と同じ並べ方で、
/// アルバムの `photoFileNames` に入れる（CloudKit のスキーマは変えない）
extension PhotoMapFiles {

    static func newFileName(for area: PhotoMapArea) -> String {
        "\(area.id)__\(UUID().uuidString).jpg"
    }

    /// ファイル名から区画を読む
    static func area(of fileName: String) -> PhotoMapArea? {
        if let prefecture = prefecture(of: fileName) { return .prefecture(prefecture) }
        let base = fileName.hasSuffix(".jpg") ? String(fileName.dropLast(4)) : fileName
        let key = base.components(separatedBy: "__").first ?? base
        if key.hasPrefix("region-") {
            let code = String(key.dropFirst("region-".count))
            return code.count >= 4 && code.dropFirst(2).hasPrefix("-") ? .region(code) : nil
        }
        guard key.hasPrefix("country-") else { return nil }
        let code = String(key.dropFirst("country-".count))
        return code.count == 2 ? .country(code) : nil
    }

    /// 道・州ごとに、並びの順のまま分ける（"KR" なら韓国の区画だけ）
    static func groupedRegions(_ fileNames: [String], prefix: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for fileName in fileNames {
            guard case .region(let code)? = area(of: fileName), code.hasPrefix(prefix + "-") else { continue }
            result[code, default: []].append(fileName)
        }
        return result
    }

    /// その区画の写真（先頭が代表）
    static func photos(of area: PhotoMapArea, in fileNames: [String]) -> [String] {
        fileNames.filter { self.area(of: $0) == area }
    }

    static func remainingSlots(for area: PhotoMapArea, in fileNames: [String]) -> Int {
        max(0, maxPhotosPerPrefecture - photos(of: area, in: fileNames).count)
    }

    /// 国ごとに、並びの順のまま分ける
    static func groupedCountries(_ fileNames: [String]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for fileName in fileNames {
            guard case .country(let code)? = area(of: fileName) else { continue }
            result[code, default: []].append(fileName)
        }
        return result
    }

    /// 代表にする。同じ区画の写真の中で先頭へ動かす
    static func makingCover(_ fileName: String, inArea fileNames: [String]) -> [String] {
        guard let area = area(of: fileName),
              let firstIndex = fileNames.firstIndex(where: { self.area(of: $0) == area }),
              fileNames.contains(fileName) else { return fileNames }
        var result = fileNames
        result.removeAll { $0 == fileName }
        result.insert(fileName, at: min(firstIndex, result.count))
        return result
    }
}
