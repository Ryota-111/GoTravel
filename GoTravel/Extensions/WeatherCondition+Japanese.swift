import Foundation
import WeatherKit

extension WeatherCondition {
    /// 日本語の天気表現。
    ///
    /// `description` は端末やアプリの言語設定に依存し、
    /// このアプリはローカライズを持たない（knownRegions が en のみ）ため英語のままになる。
    /// UIは日本語で統一しているので、ここで明示的に対応付ける。
    var japaneseDescription: String {
        switch self {
        case .clear: return String(localized: "快晴")
        case .mostlyClear: return String(localized: "晴れ")
        case .partlyCloudy: return String(localized: "晴れ時々くもり")
        case .mostlyCloudy: return String(localized: "くもり時々晴れ")
        case .cloudy: return String(localized: "くもり")
        case .haze: return String(localized: "かすみ")
        case .foggy: return String(localized: "霧")
        case .smoky: return String(localized: "煙霧")
        case .breezy: return String(localized: "そよ風")
        case .windy: return String(localized: "強風")
        case .blowingDust: return String(localized: "砂じん")
        case .drizzle: return String(localized: "霧雨")
        case .rain: return String(localized: "雨")
        case .heavyRain: return String(localized: "大雨")
        case .isolatedThunderstorms: return String(localized: "所により雷雨")
        case .scatteredThunderstorms: return String(localized: "ところどころ雷雨")
        case .strongStorms: return String(localized: "激しい雷雨")
        case .thunderstorms: return String(localized: "雷雨")
        case .freezingDrizzle: return String(localized: "着氷性の霧雨")
        case .freezingRain: return String(localized: "着氷性の雨")
        case .sunShowers: return String(localized: "天気雨")
        case .hail: return String(localized: "ひょう")
        case .flurries: return String(localized: "にわか雪")
        case .snow: return String(localized: "雪")
        case .heavySnow: return String(localized: "大雪")
        case .sleet: return String(localized: "みぞれ")
        case .wintryMix: return String(localized: "雨まじりの雪")
        case .blowingSnow: return String(localized: "地ふぶき")
        case .blizzard: return String(localized: "ふぶき")
        case .sunFlurries: return String(localized: "晴れ時々にわか雪")
        case .frigid: return String(localized: "厳寒")
        case .hot: return String(localized: "猛暑")
        case .tropicalStorm: return String(localized: "熱帯低気圧")
        case .hurricane: return String(localized: "ハリケーン")
        @unknown default: return description
        }
    }
}
