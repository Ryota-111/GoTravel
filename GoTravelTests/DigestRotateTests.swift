import Testing
import Foundation
import CoreImage
@testable import GoTravel

/// 旅のダイジェストで写真を回すことと、時刻を出さない文字（3.9.1、ご要望から）
@MainActor
struct DigestRotateTests {

    @Test("回すたびに 90° 進み、4回で元に戻る。回すと見せる位置は真ん中に戻る")
    func rotateCycles() {
        var edit = DigestClipEdit()
        edit.focusX = 0.2
        edit.zoom = 2
        edit = edit.rotatedRight()
        #expect(edit.turns == 1)
        #expect(edit.focusX == 0.5 && edit.zoom == 2)
        #expect(!edit.isUntrimmed)
        edit = edit.rotatedRight().rotatedRight().rotatedRight()
        #expect(edit.turns == 0 && edit.quarterTurns == nil)
    }

    @Test("回したあとの大きさは、縦と横が入れ替わる")
    func rotatedSize() {
        var edit = DigestClipEdit()
        edit.quarterTurns = 1
        #expect(edit.rotatedSize(CGSize(width: 400, height: 300)) == CGSize(width: 300, height: 400))
        edit.quarterTurns = 2
        #expect(edit.rotatedSize(CGSize(width: 400, height: 300)) == CGSize(width: 400, height: 300))
    }

    @Test("昔に覚えたコマ（回す項目が無い）も読める")
    func decodesOldEdit() throws {
        let data = #"{"focusX":0.3,"focusY":0.5,"zoom":1.5}"#.data(using: .utf8)!
        let edit = try JSONDecoder().decode(DigestClipEdit.self, from: data)
        #expect(edit.turns == 0 && edit.focusX == 0.3)
    }

    @Test("右に回すと、横長の絵が縦長になる（左上の赤が右上に来る）")
    func rotatesImage() {
        // 横 4 × 縦 2。左上（CIImage では上が大きい y）だけ赤
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 1, width: 1, height: 1))
        let base = red.composited(over: CIImage(color: CIColor(red: 0, green: 0, blue: 1))
                                    .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 2)))
        let rotated = TripDigestComposer.rotated(base, turns: 1)
        #expect(rotated.extent.size == CGSize(width: 2, height: 4))
        // 右上の画素を読む
        let corner = rotated.cropped(to: CGRect(x: rotated.extent.maxX - 1, y: rotated.extent.maxY - 1, width: 1, height: 1))
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(corner, toBitmap: &pixel, rowBytes: 4, bounds: corner.extent, format: .RGBA8, colorSpace: nil)
        #expect(pixel[0] > 200 && pixel[2] < 50)
    }

    @Test("「時刻を出す」を切ると、場所の名前や入れた文字は残したまま時刻を描かない")
    func hidesTimeKeepsCaption() {
        let key = TripDigestComposer.TextPosition.showsTimeKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        let clip = TripDigest.Clip(sourceId: "a", dayNumber: 1, date: Date(), timeText: "14:05", placeName: "首里城")
        UserDefaults.standard.set(true, forKey: key)
        let withTime = TripDigestComposer.overlayImage(for: clip, title: nil, subtitle: "")
        UserDefaults.standard.set(false, forKey: key)
        let withoutTime = TripDigestComposer.overlayImage(for: clip, title: nil, subtitle: "")
        #expect(TripDigestComposer.TextPosition.showsTime == false)
        #expect(withTime != nil && withoutTime != nil)
        // 文字（白い画素）は残るが、時刻の分だけ減る
        let a = whiteCount(withTime!), b = whiteCount(withoutTime!)
        #expect(b > 0 && b < a)
    }

    private func whiteCount(_ image: CIImage) -> Int {
        let extent = image.extent
        let width = Int(extent.width), height = Int(extent.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        CIContext().render(image, toBitmap: &bytes, rowBytes: width * 4, bounds: extent, format: .RGBA8, colorSpace: nil)
        var count = 0
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i] > 240 && bytes[i + 1] > 240 && bytes[i + 3] > 240 {
            count += 1
        }
        return count
    }
}
