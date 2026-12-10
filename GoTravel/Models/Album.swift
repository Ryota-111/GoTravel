import Foundation
import SwiftUI

// MARK: - Album Model
struct Album: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var photoFileNames: [String]
    var coverColor: Color?
    var icon: String
    var createdAt: Date
    var updatedAt: Date
    var travelPlanId: String?
    var isDefaultAlbum: Bool
    /// アルバムの種別。日本全国フォトマップの判定にタイトル文字列を使わないために保持する
    var type: AlbumType
    var userId: String?

    /// 日本全国フォトマップかどうか（専用画面へ遷移する判定に使う）
    var isJapanPhotoMap: Bool { type == .japan }
    /// 世界各国フォトマップ（4.2）
    var isWorldPhotoMap: Bool { type == .world }
    /// 韓国・アメリカの地図のフォトマップ（4.2）
    var isRegionPhotoMap: Bool { type.regionMap != nil }
    /// フォトマップ（日本・世界・韓国・アメリカ）。写真は `JapanPhotos` のフォルダーにある
    var isPhotoMap: Bool { type.isPhotoMap }

    enum CodingKeys: String, CodingKey {
        case id, title, photoFileNames, coverColorHex, icon, createdAt, updatedAt, travelPlanId, isDefaultAlbum, type, userId
    }

    var coverColorHex: String? {
        guard let color = coverColor else { return nil }
        let uiColor = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r*255), Int(g*255), Int(b*255))
    }

    init(id: String = UUID().uuidString,
         title: String,
         photoFileNames: [String] = [],
         coverColor: Color? = nil,
         icon: String = "photo.on.rectangle.angled",
         createdAt: Date = Date(),
         updatedAt: Date = Date(),
         travelPlanId: String? = nil,
         isDefaultAlbum: Bool = false,
         type: AlbumType = .custom,
         userId: String? = nil) {
        self.id = id
        self.title = title
        self.photoFileNames = photoFileNames
        self.coverColor = coverColor
        self.icon = icon
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.travelPlanId = travelPlanId
        self.isDefaultAlbum = isDefaultAlbum
        self.type = type
        self.userId = userId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        photoFileNames = try container.decode([String].self, forKey: .photoFileNames)
        icon = try container.decode(String.self, forKey: .icon)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        travelPlanId = try container.decodeIfPresent(String.self, forKey: .travelPlanId)
        isDefaultAlbum = try container.decodeIfPresent(Bool.self, forKey: .isDefaultAlbum) ?? false
        userId = try container.decodeIfPresent(String.self, forKey: .userId)

        // 種別を持たない旧データはタイトルから復元する（移行時のみの互換処理）
        if let rawType = try container.decodeIfPresent(String.self, forKey: .type),
           let decodedType = AlbumType(rawValue: rawType) {
            type = decodedType
        } else {
            type = title == AlbumType.legacyJapanTitle || title == AlbumType.japan.title ? .japan : .custom
        }

        if let hex = try container.decodeIfPresent(String.self, forKey: .coverColorHex) {
            coverColor = Color(hex: hex)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(photoFileNames, forKey: .photoFileNames)
        try container.encode(icon, forKey: .icon)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(travelPlanId, forKey: .travelPlanId)
        try container.encode(isDefaultAlbum, forKey: .isDefaultAlbum)
        try container.encode(type.rawValue, forKey: .type)
        try container.encodeIfPresent(userId, forKey: .userId)

        if let hex = coverColorHex {
            try container.encode(hex, forKey: .coverColorHex)
        }
    }
}

// MARK: - 表示する名前

extension Album {
    /// 画面に出す名前。4.1 までに作られた既定のフォトマップは「日本全国フォトマップ」という名前で保存されているので、
    /// 名前を変えていなければ「日本地図」と出す（保存している名前は書き換えない。古い版の端末と同期で取り合わないように）
    var displayTitle: String {
        if type == .japan, title == AlbumType.legacyJapanTitle || title == String(localized: "日本全国フォトマップ") {
            return AlbumType.japan.title
        }
        return title
    }
}

// MARK: - Predefined Album Types
enum AlbumType: String, Codable, CaseIterable {
    /// 4.1 までの既定のフォトマップの名前（保存されている値）
    static let legacyJapanTitle = "日本全国フォトマップ"

    case japan
    /// 世界各国フォトマップ（4.2）。4.1 以前の版では、ふつうのアルバム（カスタム）として出る
    case world
    /// 韓国の地図（道・広域市ごと）・アメリカの地図（州ごと）のフォトマップ（4.2）。
    /// 韓国語の人・アメリカの人には、日本地図の代わりにこちらを出す。4.1 以前の版ではカスタムとして出る
    case korea
    case usa
    case travel
    case family
    case landscape
    case food
    case custom

    var title: String {
        switch self {
        // 4.2 で「日本全国フォトマップ」「世界各国フォトマップ」から短くした
        case .japan: return String(localized: "日本地図")
        case .world: return String(localized: "世界地図")
        case .korea: return String(localized: "韓国地図")
        case .usa: return String(localized: "アメリカ地図")
        case .travel: return String(localized: "旅行")
        case .family: return String(localized: "家族")
        case .landscape: return String(localized: "風景")
        case .food: return String(localized: "グルメ")
        case .custom: return String(localized: "カスタム")
        }
    }

    var icon: String {
        switch self {
        case .japan: return "map.fill"
        case .world: return "globe.asia.australia.fill"
        case .korea, .usa: return "map.fill"
        case .travel: return "airplane"
        case .family: return "person.3.fill"
        case .landscape: return "mountain.2.fill"
        case .food: return "fork.knife"
        case .custom: return "photo.on.rectangle.angled"
        }
    }

    var coverColor: Color {
        let themeManager = ThemeManager.shared
        switch self {
        case .japan, .world, .korea, .usa: return themeManager.currentTheme.japan
        case .travel: return themeManager.currentTheme.travel
        case .family: return themeManager.currentTheme.family
        case .landscape: return themeManager.currentTheme.landscape
        case .food: return themeManager.currentTheme.food
        case .custom: return themeManager.currentTheme.custom
        }
    }

    /// 種別選択UIで使う固定色。テーマに依存しないため、
    /// 白黒テーマでも種別ごとの区別がつく
    var defaultCoverColor: Color {
        switch self {
        case .japan: return .blue
        case .world: return .teal
        case .korea, .usa: return .blue
        case .travel: return .orange
        case .family: return .pink
        case .landscape: return .green
        case .food: return .red
        case .custom: return .purple
        }
    }
}

// MARK: - Deterministic Color Palette
extension Album {
    /// 旅行計画に色が設定されていない場合の代替色を決める共通処理。
    /// String.hashValue は実行ごとに変わるため使わず、文字から安定した値を作る
    static func fallbackColor(forKey key: String) -> Color {
        let palette: [Color] = [
            .blue, .purple, .pink, .orange, .teal,
            .indigo, Color(red: 0.2, green: 0.65, blue: 0.4),
            Color(red: 0.85, green: 0.35, blue: 0.25)
        ]
        var hash: UInt64 = 5381
        for byte in key.utf8 {
            hash = hash &* 33 &+ UInt64(byte)
        }
        return palette[Int(hash % UInt64(palette.count))]
    }

    /// 旅行計画のカードカラーを、白に近すぎる場合は安定した代替色に置き換えて返す
    static func resolvedPlanColor(for plan: TravelPlan) -> Color {
        let fallback = fallbackColor(forKey: plan.id ?? plan.title)

        guard let color = plan.cardColor else { return fallback }

        let uiColor = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) else { return fallback }

        // 知覚輝度 > 0.85 は白に近すぎるためパレットを使用
        let brightness = 0.299 * r + 0.587 * g + 0.114 * b
        return brightness < 0.85 ? color : fallback
    }
}

// MARK: - フォトマップの種類（4.2）

extension AlbumType {
    /// フォトマップか
    var isPhotoMap: Bool { [.japan, .world, .korea, .usa].contains(self) }

    /// 韓国・アメリカの地図の形。ほかは nil
    var regionMap: PhotoMapShapes? {
        switch self {
        case .korea: return .korea
        case .usa: return .usa
        default: return nil
        }
    }

    /// その人の国の地図。韓国語の人（または韓国の人）は韓国地図、アメリカの人はアメリカ地図、ほかは日本地図。
    ///
    /// **日本語で開いている人は、いつも日本地図**（これまでと変わらない）
    static var homeMap: AlbumType {
        homeMap(isJapanese: AppLanguage.isJapanese, isKorean: AppLanguage.isKorean,
                region: Locale.current.region?.identifier)
    }

    /// 新しいアルバムで選べる種類。国の地図は3つとも出し、その人の国の地図を先に、世界地図を最後に並べる
    static var creatableTypes: [AlbumType] { creatableTypes(home: homeMap) }

    static func creatableTypes(home: AlbumType) -> [AlbumType] {
        [.travel, .family, .landscape, .food, .custom, home]
            + [AlbumType.japan, .korea, .usa].filter { $0 != home }
            + [.world]
    }

    static func homeMap(isJapanese: Bool, isKorean: Bool, region: String?) -> AlbumType {
        if isJapanese { return .japan }
        if isKorean || region == "KR" { return .korea }
        if region == "US" { return .usa }
        return .japan
    }
}
