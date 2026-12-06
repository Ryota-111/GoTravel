import Foundation
import SwiftUI

/// 世界のフォトマップの国の形（4.2）。
///
/// 形は Natural Earth（パブリックドメインの地図データ）の 1:50m の国境を、アプリに入れる大きさまで
/// 間引いたもの（`Resources/WorldMap/world_countries.json`、約 260KB。南極は除く）。
/// 経度・緯度をミラー図法で平面に移し、`canvas` の四角に収める
struct WorldCountry: Identifiable {
    /// ISO 3166-1 の2文字（"FR"）
    let code: String
    /// 大陸（"Europe" など。一覧の区切りに使う）
    let continent: String
    /// `canvas` の中での形
    let path: Path
    /// `canvas` の中での外枠
    let bounds: CGRect
    /// 島や飛び地ごとの形と外枠。写真は1つずつの形に合わせて敷く
    ///（アメリカ全体の外枠に1枚を敷くと、アラスカまで含んだ大きな四角になり、本土に空しか写らない）
    let parts: [(path: Path, bounds: CGRect)]

    var id: String { code }
}

enum WorldMapData {
    /// 地図の大きさ（経度 360° をこの幅に）。高さは北緯 84°〜南緯 57° が入るだけ
    static let canvas = CGSize(width: 1000, height: 560)

    /// 一覧の区切り。大陸の並びと、見出しの名前
    static let continents: [(key: String, name: String)] = [
        ("Asia", String(localized: "アジア")),
        ("Europe", String(localized: "ヨーロッパ")),
        ("North America", String(localized: "北アメリカ")),
        ("South America", String(localized: "南アメリカ")),
        ("Oceania", String(localized: "オセアニア")),
        ("Africa", String(localized: "アフリカ")),
    ]

    static let countries: [WorldCountry] = load()

    static func country(_ code: String) -> WorldCountry? {
        countries.first { $0.code == code }
    }

    /// ミラー図法。経度・緯度（度）を `canvas` の中の点にする
    static func project(longitude: Double, latitude: Double) -> CGPoint {
        let x: Double = (longitude + 180) / 360 * Double(canvas.width)
        let y: Double = miller(max(min(latitude, 84), -57))
        let fraction: Double = (millerTop - y) / (millerTop - millerBottom)
        return CGPoint(x: x, y: fraction * Double(canvas.height))
    }

    private static let millerTop: Double = miller(84)
    private static let millerBottom: Double = miller(-57)

    private static func miller(_ latitude: Double) -> Double {
        let phi: Double = latitude * Double.pi / 180
        let angle: Double = Double.pi / 4 + 0.4 * phi
        return 1.25 * Foundation.log(Foundation.tan(angle))
    }

    private struct Raw: Decodable {
        let c: String
        let r: String?
        let p: [[Double]]
    }

    private static func load() -> [WorldCountry] {
        guard let url = Bundle.main.url(forResource: "world_countries", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raws = try? JSONDecoder().decode([Raw].self, from: data) else { return [] }
        return raws.compactMap { raw in
            var path = Path()
            var parts: [(path: Path, bounds: CGRect)] = []
            for ring in raw.p where ring.count >= 6 {
                var part = Path()
                for i in stride(from: 0, to: ring.count - 1, by: 2) {
                    let point = project(longitude: ring[i], latitude: ring[i + 1])
                    if part.isEmpty { part.move(to: point) } else { part.addLine(to: point) }
                }
                part.closeSubpath()
                path.addPath(part)
                parts.append((part, part.boundingRect))
            }
            guard !path.isEmpty else { return nil }
            // 大陸が「海」のもの（モルディブなど）は、近いほうに入れる
            let continent: String
            switch raw.r {
            case "Seven seas (open ocean)": continent = ["MV", "IO", "SC", "MU"].contains(raw.c) ? "Asia" : "Africa"
            case .some(let value): continent = value
            case .none: continent = "Asia"
            }
            return WorldCountry(code: raw.c, continent: continent, path: path, bounds: path.boundingRect, parts: parts)
        }
    }
}
