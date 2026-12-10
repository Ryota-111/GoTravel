import Testing
import SwiftUI
import UIKit
@testable import GoTravel

/// 韓国の地図・アメリカの地図のフォトマップと、日本の外の人の最初の設定（4.2）
@MainActor
struct RegionPhotoMapTests {

    @Test("韓国は17の道・広域市、アメリカは50州とワシントンD.C.。名前は3つの言葉である")
    func shapes() {
        #expect(PhotoMapShapes.korea.shapes.count == 17)
        #expect(PhotoMapShapes.usa.shapes.count == 51)
        for map in [PhotoMapShapes.korea, .usa] {
            for shape in map.shapes {
                let names = map.names[shape.code] ?? [:]
                #expect(["ja", "en", "ko"].allSatisfy { !(names[$0] ?? "").isEmpty }, "\(shape.code)")
                #expect(map.canvas.width > 0 && shape.bounds.maxX <= map.canvas.width + 1 && shape.bounds.maxY <= map.canvas.height + 1)
            }
        }
        #expect(PhotoMapShapes.korea.names["KR-11"]?["ko"] == "서울특별시")
        #expect(PhotoMapShapes.usa.names["US-CA"]?["en"] == "California")
        #expect(PhotoMapShapes.usa.insets.count == 2)
    }

    @Test("ソウル・大邱・光州を押すと、まわりの道ではなくその市になる")
    func tapEnclosedCity() {
        let map = PhotoMapShapes.korea
        for code in ["KR-11", "KR-27", "KR-29"] {
            let shape = map.shape(code)!
            let center = CGPoint(x: shape.bounds.midX, y: shape.bounds.midY)
            #expect(map.code(at: center) == code, "\(code)")
        }
        let california = PhotoMapShapes.usa.shape("US-CA")!.bounds
        #expect(PhotoMapShapes.usa.code(at: CGPoint(x: california.midX, y: california.midY)) == "US-CA")
    }

    @Test("写真のファイル名から道・州を読む。国や県の写真とは混ざらない")
    func fileNames() {
        let seoul = PhotoMapFiles.newFileName(for: .region("KR-11"))
        #expect(seoul.hasPrefix("region-KR-11__"))
        #expect(PhotoMapFiles.area(of: seoul) == .region("KR-11"))
        #expect(PhotoMapFiles.prefecture(of: seoul) == nil)
        let files = [seoul, "tokyo__A.jpg", "country-KR__B.jpg", "region-US-CA__C.jpg", "region-KR-11__D.jpg"]
        #expect(PhotoMapShapes.korea.grouped(files) == ["KR-11": [seoul, "region-KR-11__D.jpg"]])
        #expect(PhotoMapShapes.usa.grouped(files) == ["US-CA": ["region-US-CA__C.jpg"]])
        #expect(PhotoMapShapes.world.grouped(files) == ["KR": ["country-KR__B.jpg"]])
        #expect(PhotoMapFiles.area(of: "region-XX__E.jpg") == nil)
    }

    @Test("日本語の人はいつも日本地図。韓国語・韓国の人は韓国地図、アメリカの人はアメリカ地図")
    func homeMap() {
        #expect(AlbumType.homeMap(isJapanese: true, isKorean: false, region: "US") == .japan)
        #expect(AlbumType.homeMap(isJapanese: true, isKorean: false, region: "KR") == .japan)
        #expect(AlbumType.homeMap(isJapanese: false, isKorean: true, region: "US") == .korea)
        #expect(AlbumType.homeMap(isJapanese: false, isKorean: false, region: "KR") == .korea)
        #expect(AlbumType.homeMap(isJapanese: false, isKorean: false, region: "US") == .usa)
        #expect(AlbumType.homeMap(isJapanese: false, isKorean: false, region: "GB") == .japan)
        #expect(AlbumType.korea.isPhotoMap && AlbumType.usa.isPhotoMap && !AlbumType.travel.isPhotoMap)
        // 4.1 以前の版で保存された名前の無い種類は、カスタムとして読む（今の版で korea は読める）
        #expect(AlbumType(rawValue: "korea") == .korea)
    }

    private func freshDefaults() -> UserDefaults {
        let name = "RegionPhotoMapTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("日本の外で初めて使う人だけ、旅行の通貨を地域の通貨にする。前から使っている人・日本語の人は円のまま")
    func preferredCurrency() {
        let new = freshDefaults()
        CurrencyCatalog.setUpPreferredCurrencyIfNeeded(defaults: new, regionCurrency: "USD", isJapanese: false)
        #expect(new.string(forKey: CurrencyCatalog.preferredTripCurrencyKey) == "USD")

        let existing = freshDefaults()
        existing.set(true, forKey: "hasCompletedOnboarding")
        CurrencyCatalog.setUpPreferredCurrencyIfNeeded(defaults: existing, regionCurrency: "USD", isJapanese: false)
        #expect(existing.string(forKey: CurrencyCatalog.preferredTripCurrencyKey) == nil)

        let japanese = freshDefaults()
        CurrencyCatalog.setUpPreferredCurrencyIfNeeded(defaults: japanese, regionCurrency: "USD", isJapanese: true)
        #expect(japanese.string(forKey: CurrencyCatalog.preferredTripCurrencyKey) == nil)

        let chosen = freshDefaults()
        chosen.set("EUR", forKey: CurrencyCatalog.preferredTripCurrencyKey)
        CurrencyCatalog.setUpPreferredCurrencyIfNeeded(defaults: chosen, regionCurrency: "KRW", isJapanese: false)
        #expect(chosen.string(forKey: CurrencyCatalog.preferredTripCurrencyKey) == "EUR")

        let yen = freshDefaults()
        CurrencyCatalog.setUpPreferredCurrencyIfNeeded(defaults: yen, regionCurrency: "JPY", isJapanese: false)
        #expect(yen.string(forKey: CurrencyCatalog.preferredTripCurrencyKey) == nil)
    }

    nonisolated static var folder: String? { ProcessInfo.processInfo.environment["TRAVORY_WIDGET_SHOTS"] }

    @Test(.enabled(if: folder != nil)) func shot() throws {
        let photo = try #require(UIImage(contentsOfFile: "/private/tmp/claude-501/-Users-ryotafujitsuka-Library-Mobile-Documents-com-apple-CloudDocs-SwiftUI-GoTravel/6dc18b45-6c95-4751-8c6c-244c09707c48/scratchpad/cover.jpg"))
        let sets: [(String, PhotoMapShapes, [String])] = [
            ("korea", .korea, ["KR-41", "KR-49", "KR-26", "KR-27"]),
            ("usa", .usa, ["US-CA", "US-NY", "US-HI", "US-TX", "US-DC", "US-AK"]),
        ]
        for (name, map, codes) in sets {
            let covers = Dictionary(uniqueKeysWithValues: codes.map { ($0, photo) })
            for dark in [false, true] {
                let view = WorldMapCanvas(map: map, covers: covers, ink: dark ? .white : .black, accent: .blue, onTap: { _ in })
                    .frame(width: 390, height: 390 * map.canvas.height / map.canvas.width)
                    .padding(8)
                    .background(dark ? Color.black : Color(white: 0.97))
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let data = try #require(renderer.uiImage?.pngData())
                try data.write(to: URL(fileURLWithPath: Self.folder!).appendingPathComponent(name + (dark ? "_dark.png" : ".png")))
            }
        }
    }
}
