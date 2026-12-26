import Testing
import Foundation
@testable import GoTravel

/// 機種変更や入れ直しで二重になった、はじめのデータをまとめる（4.4.1）
struct DefaultDataDuplicateTests {

    private func album(_ id: String, createdAt: TimeInterval, photos: [String], isDefault: Bool = true) -> Album {
        var album = Album(id: id, title: id, isDefaultAlbum: isDefault, type: .japan, userId: "me")
        album.photoFileNames = photos
        album.createdAt = Date(timeIntervalSince1970: createdAt)
        return album
    }

    @Test("既定のフォトマップが2つあれば、古いほうに写真を集めて1つにする")
    func mergesDefaultMaps() throws {
        let old = album("old", createdAt: 100, photos: ["a.jpg", "b.jpg"])
        let new = album("new", createdAt: 200, photos: ["b.jpg", "c.jpg"])
        // 自分で作ったフォトマップには触らない
        let own = album("own", createdAt: 50, photos: ["z.jpg"], isDefault: false)
        let merge = try #require(AlbumManager.duplicateDefaultMerge([new, own, old]))
        #expect(merge.removedIds == ["new"])
        #expect(merge.kept.map(\.id) == ["old"])
        #expect(merge.kept.first?.photoFileNames == ["a.jpg", "b.jpg", "c.jpg"])
    }

    @Test("二重でなければ何もしない")
    func nothingToMerge() {
        #expect(AlbumManager.duplicateDefaultMerge([album("old", createdAt: 100, photos: [])]) == nil)
    }

    @Test("同じ名前の候補は、種類ごとに古いほうだけを残す")
    func duplicatePresets() {
        let t = { Date(timeIntervalSince1970: $0) }
        let ids = PackingPresetManager.duplicateIds([
            ("new", "packing", "傘", t(200)), ("old", "packing", "傘", t(100)),
            ("gift", "souvenir", "傘", t(300)), ("only", "packing", "充電器", t(100))
        ])
        #expect(ids == ["new"])
    }
}
