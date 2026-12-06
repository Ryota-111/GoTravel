import Testing
import SwiftUI
import UIKit
@testable import GoTravel

/// 世界各国フォトマップ（4.2）
@MainActor
struct WorldPhotoMapTests {

    @Test("国の形が読める。日本・フランス・シンガポール・モルディブがあり、南極は無い")
    func countries() {
        let codes = Set(WorldMapData.countries.map(\.code))
        #expect(codes.count > 200)
        for code in ["JP", "FR", "SG", "MV", "US", "KR", "TW", "HK"] { #expect(codes.contains(code), "\(code)") }
        #expect(!codes.contains("AQ"))
        #expect(WorldMapData.countries.allSatisfy { WorldMapData.continents.map(\.key).contains($0.continent) })
    }

    @Test("写真のファイル名から国を読む。日本の県の写真とは混ざらない")
    func fileNames() {
        let fr = PhotoMapFiles.newFileName(for: .country("FR"))
        #expect(fr.hasPrefix("country-FR__"))
        #expect(PhotoMapFiles.area(of: fr) == .country("FR"))
        #expect(PhotoMapFiles.prefecture(of: fr) == nil)
        #expect(PhotoMapFiles.area(of: "tokyo__A.jpg") == .prefecture(.tokyo))
        let files = [fr, "tokyo__A.jpg", "country-JP__B.jpg", "country-FR__C.jpg"]
        #expect(PhotoMapFiles.groupedCountries(files) == ["FR": [fr, "country-FR__C.jpg"], "JP": ["country-JP__B.jpg"]])
        #expect(PhotoMapFiles.prefectureCount(in: files) == 1)
        #expect(PhotoMapFiles.makingCover("country-FR__C.jpg", inArea: files).first == "country-FR__C.jpg")
    }

    @Test("押した場所の国")
    func tap() {
        let paris = WorldMapData.project(longitude: 2.35, latitude: 48.85)
        #expect(WorldMapRenderer.country(at: paris) == "FR")
        let tokyo = WorldMapData.project(longitude: 139.7, latitude: 35.7)
        #expect(WorldMapRenderer.country(at: tokyo) == "JP")
    }

    nonisolated static var folder: String? { ProcessInfo.processInfo.environment["TRAVORY_WIDGET_SHOTS"] }

    @Test(.enabled(if: folder != nil)) func shot() throws {
        let photo = try #require(UIImage(contentsOfFile: "/private/tmp/claude-501/-Users-ryotafujitsuka-Library-Mobile-Documents-com-apple-CloudDocs-SwiftUI-GoTravel/6dc18b45-6c95-4751-8c6c-244c09707c48/scratchpad/cover.jpg"))
        var covers: [String: UIImage] = [:]
        for code in ["JP", "FR", "US", "AU", "IT", "TH", "SG", "BR", "KR", "GB", "DE", "CH", "MY", "BE", "AT", "CN"] { covers[code] = photo }
        for dark in [false, true] {
            let view = WorldMapCanvas(covers: covers, ink: dark ? .white : .black, accent: .blue, onTap: { _ in })
                .frame(width: 390, height: 390 * WorldMapData.canvas.height / WorldMapData.canvas.width)
                .padding(8)
                .background(dark ? Color.black : Color(white: 0.97))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let data = try #require(renderer.uiImage?.pngData())
            try data.write(to: URL(fileURLWithPath: Self.folder!).appendingPathComponent(dark ? "world_dark.png" : "world.png"))
        }
        // 大きく広げたところ（シンガポール・日本と韓国・ヨーロッパ）
        let size = CGSize(width: 390, height: 600)
        for (name, lon, lat, zoom) in [("zoom_sg", 103.8, 1.35, 300.0), ("zoom_jpkr", 132.0, 36.0, 12.0), ("zoom_eu", 6.0, 47.0, 8.0)] {
            let fit = min(size.width / WorldMapData.canvas.width, size.height / WorldMapData.canvas.height)
            let scale = fit * CGFloat(zoom)
            let center = WorldMapData.project(longitude: lon, latitude: lat)
            let offset = CGPoint(x: size.width / 2 - center.x * scale, y: size.height / 2 - center.y * scale)
            let view = Canvas { context, canvasSize in
                WorldMapRenderer.draw(in: context, size: canvasSize, scale: scale, offset: offset,
                                      covers: covers, ink: .black, accent: .blue)
            }
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.97))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let data = try #require(renderer.uiImage?.pngData())
            try data.write(to: URL(fileURLWithPath: Self.folder!).appendingPathComponent(name + ".png"))
        }
    }
}
