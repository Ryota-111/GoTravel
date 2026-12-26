import Testing
import UIKit
@testable import GoTravel

/// 写真を必要な大きさだけ読む（4.4.1）
struct LocalPhotoCacheTests {

    private func writePhoto(_ size: CGSize) throws -> String {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let name = "test_photo_\(UUID().uuidString).jpg"
        try #require(image.jpegData(compressionQuality: 0.8))
            .write(to: FileManager.documentsDirectory().appendingPathComponent(name))
        return name
    }

    @Test("長いほうの辺を指定の大きさまで縮める。小さい写真は引き伸ばさない。無いファイルは nil")
    func downsamples() throws {
        let large = try writePhoto(CGSize(width: 1600, height: 800))
        let small = try writePhoto(CGSize(width: 200, height: 100))
        defer {
            for name in [large, small] {
                try? FileManager.default.removeItem(at: FileManager.documentsDirectory().appendingPathComponent(name))
            }
        }
        #expect(LocalPhotoCache.image(named: large, maxPixel: 400)?.size == CGSize(width: 400, height: 200))
        #expect(LocalPhotoCache.image(named: small, maxPixel: 400)?.size == CGSize(width: 200, height: 100))
        #expect(LocalPhotoCache.image(named: "nothing.jpg", maxPixel: 400) == nil)
    }
}
