import Foundation
import SwiftUI

/// フォトマップに描く形のまとまり。世界地図（国）と、韓国の地図（道・広域市）・アメリカの地図（州）（4.2）。
///
/// 描き方・広げ方・押した場所の判定は、どれも同じ `WorldMapRenderer` を使う。
/// 形は**面積の大きい順**に並べて描くので、まわりに囲まれた区画（ソウル・光州・大邱など）が上に出る。
/// 押した場所は、上に描いたもの（小さいほう）から探す
struct PhotoMapShapes {
    /// "world" / "KR" / "US"
    let id: String
    /// 地図の大きさ（形の座標はこの四角の中）
    let canvas: CGSize
    let shapes: [WorldCountry]
    /// 本土から離して描いた島の枠（アラスカ・ハワイ・鬱陵島）
    let insets: [CGRect]
    /// 区画の名前（"ja" / "en" / "ko"）。世界地図は iOS の国名を使うので空
    let names: [String: [String: String]]

    var isWorld: Bool { id == "world" }

    static let world = PhotoMapShapes(id: "world", canvas: WorldMapData.canvas,
                                      shapes: sortedByArea(WorldMapData.countries), insets: [], names: [:])
    static let korea = load(resource: "korea_regions", id: "KR")
    static let usa = load(resource: "us_states", id: "US")

    /// その区画を写真の区画にする
    func area(_ code: String) -> PhotoMapArea {
        isWorld ? .country(code) : .region(code)
    }

    /// 写真を、区画ごとに並びの順のまま分ける
    func grouped(_ fileNames: [String]) -> [String: [String]] {
        isWorld ? PhotoMapFiles.groupedCountries(fileNames) : PhotoMapFiles.groupedRegions(fileNames, prefix: id)
    }

    func shape(_ code: String) -> WorldCountry? {
        shapes.first { $0.code == code }
    }

    /// 押した場所（地図の座標）の区画。上に描いたもの（あとのもの）から探す
    func code(at point: CGPoint) -> String? {
        shapes.last { $0.bounds.contains(point) && $0.path.contains(point) }?.code
    }

    /// 区画の名前（「ソウル特別市」「カリフォルニア州」）。アプリの言語で
    func name(of code: String) -> String {
        guard let names = names[code] else { return isWorld ? PhotoMapArea.countryName(code) : code }
        let language = AppLanguage.isKorean ? "ko" : AppLanguage.isEnglish ? "en" : "ja"
        return names[language] ?? names["en"] ?? code
    }

    /// 名前の順（一覧に並べる順）
    var codesByName: [String] {
        shapes.map(\.code).sorted { name(of: $0).localizedStandardCompare(name(of: $1)) == .orderedAscending }
    }

    static func forRegion(_ prefix: String) -> PhotoMapShapes? {
        switch prefix {
        case "KR": return korea
        case "US": return usa
        default: return nil
        }
    }

    private static func sortedByArea(_ shapes: [WorldCountry]) -> [WorldCountry] {
        shapes.sorted { $0.bounds.width * $0.bounds.height > $1.bounds.width * $1.bounds.height }
    }

    // MARK: 読み込み

    private struct Raw: Decodable {
        let w: Double
        let h: Double
        let insets: [[Double]]
        let regions: [Region]
        struct Region: Decodable {
            let c: String
            let n: [String: String]
            let p: [[Double]]
        }
    }

    /// `Resources/RegionMaps` の形（Natural Earth の州・道の境界を、地図の座標に移して間引いたもの）。
    /// 並びは面積の大きい順で入っている
    private static func load(resource: String, id: String) -> PhotoMapShapes {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode(Raw.self, from: data) else {
            return PhotoMapShapes(id: id, canvas: CGSize(width: 1000, height: 1000), shapes: [], insets: [], names: [:])
        }
        var names: [String: [String: String]] = [:]
        let shapes: [WorldCountry] = raw.regions.compactMap { region in
            names[region.c] = region.n
            var path = Path()
            var parts: [(path: Path, bounds: CGRect)] = []
            for ring in region.p where ring.count >= 6 {
                var part = Path()
                part.move(to: CGPoint(x: ring[0], y: ring[1]))
                for i in stride(from: 2, to: ring.count - 1, by: 2) {
                    part.addLine(to: CGPoint(x: ring[i], y: ring[i + 1]))
                }
                part.closeSubpath()
                path.addPath(part)
                parts.append((part, part.boundingRect))
            }
            guard !path.isEmpty else { return nil }
            return WorldCountry(code: region.c, continent: "", path: path, bounds: path.boundingRect, parts: parts)
        }
        let insets = raw.insets.filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }
        return PhotoMapShapes(id: id, canvas: CGSize(width: raw.w, height: raw.h), shapes: shapes, insets: insets, names: names)
    }
}
