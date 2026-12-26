import UIKit
import ImageIO

/// 端末に置いた写真（旅行の表紙・場所の写真）を、画面で使う大きさに縮めて読む（4.4.1）。
///
/// 4.4 までは一覧の小さな枠にも元の写真（長辺 2048px）をそのまま使い、場所の写真は使わない分まで全部読んでいた。
/// 必要な大きさだけを読み、読んだものはしばらく取っておく（メモリが足りなくなれば iOS が捨てる）。
/// 写真のファイル名は保存のたびに新しくなるので、中身が古いまま出ることはない
enum LocalPhotoCache {

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 80 * 1024 * 1024
        return cache
    }()

    /// - Parameter maxPixel: 長いほうの辺の大きさ。枠いっぱいに切り抜いて出すので、枠の短い辺より余裕を持たせる
    static func image(named fileName: String, maxPixel: CGFloat) -> UIImage? {
        let key = "\(fileName)@\(Int(maxPixel))" as NSString
        if let cached = cache.object(forKey: key) { return cached }

        let url = FileManager.documentsDirectory().appendingPathComponent(fileName)
        // ファイルが無いときだけ、預けてあるものから書き戻す（機種変更の直後）
        guard PhotoSyncService.shared.restoreIfMissing(fileName: fileName, folder: .documents),
              let image = downsampled(url, maxPixel: maxPixel) else { return nil }
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    /// ファイルから、必要な大きさだけを読む。元の写真をまるごと広げない
    nonisolated static func downsampled(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
