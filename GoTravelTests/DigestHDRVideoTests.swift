import AVFoundation
import CoreImage
import Testing
@testable import GoTravel

private final class FixtureToken {}

/// ダイジェスト動画で、HDR の動画（HLG）が真っ白に飛ばないこと（4.4。ご報告から）
struct DigestHDRVideoTests {
    /// HLG の信号で 25%・50%・75%（基準の白）・100% の4本の縦じま（ffmpeg で作った 640×360・1秒）
    private var fixture: URL? {
        Bundle(for: FixtureToken.self).url(forResource: "hdr_hlg_steps", withExtension: "mov")
    }

    /// 縦じまごとの明るさ（sRGB の 0〜255）
    private func stripes(_ image: CIImage) -> [Int] {
        let context = CIContext()
        return (0..<4).map { i in
            let rect = CGRect(x: image.extent.minX + CGFloat(i) * image.extent.width / 4 + 20,
                              y: image.extent.midY - 20, width: 40, height: 40)
            var pixel = [UInt8](repeating: 0, count: 4)
            let average = CIFilter(name: "CIAreaAverage",
                                   parameters: [kCIInputImageKey: image, kCIInputExtentKey: CIVector(cgRect: rect)])!.outputImage!
            context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return Int(pixel[0])
        }
    }

    @Test func hlgVideoKeepsHighlightsApart() async throws {
        let url = try #require(fixture)
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let range = CMTimeRange(start: .zero, duration: CMTime(seconds: 1, preferredTimescale: 600))
        let stream = try await TripDigestComposer.VideoFrameStream(asset: asset, track: track, range: range)
        defer { stream.cancel() }
        let frame = try #require(stream.frame(at: 0.1))
        let values = stripes(TripDigestComposer.standardRange(frame))
        // 基準の白（75%）が真っ白に張りつかず、いちばん明るいところと見分けがつく
        #expect(values[2] < 220)
        #expect(values[3] - values[2] > 40)
        // 暗いほうから順に明るくなる
        #expect(values == values.sorted())
    }
}

/// コマごとの明るさ・コントラスト・あざやかさ（4.4。ご要望から）
struct DigestClipAdjustmentTests {
    private func gray(_ value: Double) -> CIImage {
        CIImage(color: CIColor(red: value, green: value, blue: value)).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
    }

    private func level(_ image: CIImage) -> Int {
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return Int(pixel[0])
    }

    @Test func untouchedEditChangesNothing() {
        let edit = DigestClipEdit()
        #expect(edit.isUnadjusted)
        #expect(edit.isDefault)
        let image = gray(0.4)
        #expect(edit.adjusted(image) === image)
    }

    @Test func brightnessAndContrastMoveTheRightWay() {
        let base = level(gray(0.4))
        var brighter = DigestClipEdit(); brighter.brightness = 0.5
        var darker = DigestClipEdit(); darker.brightness = -0.5
        #expect(level(brighter.adjusted(gray(0.4))) > base + 10)
        #expect(level(darker.adjusted(gray(0.4))) < base - 10)
        // 明るくしても白は白のまま（1 を超えたところは切る）
        #expect(level(brighter.adjusted(gray(1))) == 255)

        var contrast = DigestClipEdit(); contrast.contrast = 1
        #expect(level(contrast.adjusted(gray(0.2))) < level(gray(0.2)))
        #expect(!contrast.isDefault)
        #expect(contrast.resettingAdjustments().isDefault)
    }

    @Test func oldSavedEditsStillDecode() throws {
        let json = #"{"focusX":0.3,"focusY":0.5,"zoom":1.2}"#.data(using: .utf8)!
        let edit = try JSONDecoder().decode(DigestClipEdit.self, from: json)
        #expect(edit.isUnadjusted)
        #expect(edit.zoom == 1.2)
    }
}
