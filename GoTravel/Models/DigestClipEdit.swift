import CoreGraphics
import Foundation
import UIKit
import CoreImage

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}

// MARK: - 旅のダイジェストの調整（3.2）
//
// - コマごと：トリミング（どこを・どれだけ大きく見せるか）と、動画を何秒目から使うか（`DigestClipEdit`）
// - 動画全体：色味（`DigestLook`）・画面の形（`DigestShape`）・1コマの秒数（`DigestPace`）
//
// 無料と Pro の分け方：直すための機能（トリミング・使いはじめ）と、人に見せられる1本に要るもの
// （題名・地図・縦長・1コマの秒数）は無料。もっと自分らしくするもの（色味・正方形と横長・曲の全部・文字の書体）は Pro

/// 1コマの調整。写真・動画の id ごとに、旅行ごとに端末に覚えておく
nonisolated struct DigestClipEdit: Codable, Equatable, Hashable {
    /// 画面の真ん中に来る位置（写真の左上が 0、右下が 1）
    var focusX: Double = 0.5
    var focusY: Double = 0.5
    /// 画面いっぱいに広げた大きさからの倍率（`minZoom`〜`maxZoom`）。
    /// 1 より小さくすると写真の端まで入り、余ったところは黒くなる（4.5。ご要望から）
    var zoom: Double = 1
    /// 動画を何秒目から使うか。nil なら真ん中（撮りはじめと撮り終わりはぶれやすい）
    var videoStart: Double?
    /// 動画を何秒使うか（3.9。ご要望から）。nil なら1コマの秒数
    var videoLength: Double?
    /// 並べる位置（1970年からの秒）。並べ替えたコマだけ持ち、撮った時刻の代わりにこれで並べる（3.9。ご要望から）
    var sortTime: Double?
    /// 右回りに何回 90° 回すか（3.9.1。ご要望から）。nil なら回さない。
    /// 回してからトリミングする（`focusX` などは回したあとの絵の上の位置）
    var quarterTurns: Int?
    /// 明るさ・コントラスト・あざやかさ（4.4。ご要望から）。-1〜1、nil なら 0（そのまま）。
    /// 写真や動画によって白く飛んだり暗すぎたりするのを、別のアプリを使わずにコマごとに直せるように
    var brightness: Double?
    var contrast: Double?
    var saturation: Double?

    static let maxZoom: Double = 3
    /// 動画1コマの長さの範囲（秒）
    static let videoLengthRange: ClosedRange<Double> = 0.5...10

    /// トリミングしていない
    var isUncropped: Bool { abs(zoom - 1) < 0.0001 && abs(focusX - 0.5) < 0.0001 && abs(focusY - 0.5) < 0.0001 }
    /// 見え方（トリミングと動画の範囲）を変えていない。並べ替えは含めない
    var isUntrimmed: Bool { isUncropped && videoStart == nil && videoLength == nil && turns == 0 }
    /// 明るさ・コントラスト・あざやかさを変えていない
    var isUnadjusted: Bool { [brightness, contrast, saturation].allSatisfy { abs($0 ?? 0) < 0.005 } }
    /// 何も変えていない（覚えておく必要がない）
    var isDefault: Bool { isUntrimmed && isUnadjusted && sortTime == nil }

    /// 明るさ・コントラスト・あざやかさをかける（色味より先に、HDR をふつうの明るさに収めたあとの絵に）。
    /// 明るさは露出で ±1 段（白が白のまま足し算で灰色に浮かない）、コントラストは 0.6〜1.4 倍、
    /// あざやかさは 0（白黒）〜2 倍
    func adjusted(_ image: CIImage) -> CIImage {
        guard !isUnadjusted else { return image }
        var result = image
        let ev = (brightness ?? 0).clamped(to: -1...1)
        if abs(ev) >= 0.005 {
            result = result.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: ev])
        }
        let c = (contrast ?? 0).clamped(to: -1...1), s = (saturation ?? 0).clamped(to: -1...1)
        if abs(c) >= 0.005 || abs(s) >= 0.005 {
            result = result.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1 + 0.4 * c,
                kCIInputSaturationKey: 1 + s,
                kCIInputBrightnessKey: 0,
            ])
        }
        // 明るくして 1 を超えたところは、色味をかける前に切っておく（色味のトーンカーブで飛ばないように）
        return result.applyingFilter("CIColorClamp")
    }

    /// 明るさなどだけを元に戻したもの
    func resettingAdjustments() -> DigestClipEdit {
        var edit = self
        edit.brightness = nil
        edit.contrast = nil
        edit.saturation = nil
        return edit
    }

    /// 右回りに回す回数（0〜3）
    var turns: Int { ((quarterTurns ?? 0) % 4 + 4) % 4 }

    /// もう 90° 右に回したもの。回すと絵の縦横が変わるので、見せる位置は真ん中に戻す（大きさはそのまま）
    func rotatedRight() -> DigestClipEdit {
        var edit = self
        let next = (turns + 1) % 4
        edit.quarterTurns = next == 0 ? nil : next
        edit.focusX = 0.5
        edit.focusY = 0.5
        return edit
    }

    /// 回したあとの絵の大きさ
    func rotatedSize(_ size: CGSize) -> CGSize {
        turns % 2 == 1 ? CGSize(width: size.height, height: size.width) : size
    }

    /// 写真（大きさ source）を画面（canvas）いっぱいに広げて、zoom 倍したときの大きさ
    static func filledSize(of source: CGSize, in canvas: CGSize, zoom: Double) -> CGSize {
        guard source.width > 0, source.height > 0 else { return canvas }
        let scale = max(canvas.width / source.width, canvas.height / source.height) * zoom
        return CGSize(width: source.width * scale, height: source.height * scale)
    }

    /// 写真の全体がちょうど画面に入る倍率（1 以下）。これより小さくはしない（4.5）
    static func minZoom(of source: CGSize, in canvas: CGSize) -> Double {
        guard source.width > 0, source.height > 0, canvas.width > 0, canvas.height > 0 else { return 1 }
        let x = canvas.width / source.width, y = canvas.height / source.height
        return min(x, y) / max(x, y)
    }

    /// 写真の全体が入っているか（縦横の比が画面と同じ写真では、いっぱいに広げた状態がそのまま全体）
    func showsWhole(of source: CGSize, in canvas: CGSize) -> Bool {
        zoom <= Self.minZoom(of: source, in: canvas) + 0.0001
    }

    /// 写真の全体を入れたもの
    func fittingWhole(of source: CGSize, in canvas: CGSize) -> DigestClipEdit {
        var edit = self
        edit.zoom = Self.minZoom(of: source, in: canvas)
        edit.focusX = 0.5
        edit.focusY = 0.5
        return edit
    }

    /// 動画に描くときの倍率。写真を少しずつ寄せる動き（motion）は、縮めたコマではかけない
    /// （全体を入れたのに、寄るうちに端が切れてしまうため）。
    /// 画面の形を変えたあとでも、全体より小さくはしない
    func drawnZoom(motion: Double, source: CGSize, canvas: CGSize) -> Double {
        zoom < 0.9999 ? max(zoom, Self.minZoom(of: source, in: canvas)) : zoom * motion
    }

    /// 写真の左上の位置（画面の左上から。上が 0 の向き）。写真のほうが大きい向きでは、画面に写真の外が
    /// 見えないよう端で止める。写真のほうが小さい向きでは真ん中に置く
    static func origin(of source: CGSize, in canvas: CGSize, zoom: Double, focus: CGPoint) -> CGPoint {
        let size = filledSize(of: source, in: canvas, zoom: zoom)
        let x = canvas.width / 2 - focus.x * size.width
        let y = canvas.height / 2 - focus.y * size.height
        func placed(_ value: CGFloat, _ room: CGFloat) -> CGFloat { room > 0 ? room / 2 : min(0, max(room, value)) }
        return CGPoint(x: placed(x, canvas.width - size.width), y: placed(y, canvas.height - size.height))
    }

    /// 真ん中の位置と倍率を、動かせる範囲に収めたもの
    func clamped(source: CGSize, canvas: CGSize) -> DigestClipEdit {
        var edit = self
        edit.zoom = min(max(zoom, Self.minZoom(of: source, in: canvas)), Self.maxZoom)
        let size = Self.filledSize(of: source, in: canvas, zoom: edit.zoom)
        guard size.width > 0, size.height > 0 else { return edit }
        let halfX = canvas.width / 2 / size.width, halfY = canvas.height / 2 / size.height
        // 写真のほうが小さい向きには動かせない（真ん中のまま）
        edit.focusX = halfX >= 0.5 ? 0.5 : min(max(focusX, halfX), 1 - halfX)
        edit.focusY = halfY >= 0.5 ? 0.5 : min(max(focusY, halfY), 1 - halfY)
        return edit
    }

    /// 動画（長さ duration 秒）のうち使う範囲。使う長さより短い動画は全部。
    /// 長さを決めていれば（`videoLength`）その長さ
    func videoRange(duration: Double, length: Double) -> (start: Double, length: Double) {
        let wanted = videoLength.map { min(max($0, Self.videoLengthRange.lowerBound), Self.videoLengthRange.upperBound) } ?? length
        let used = min(wanted, max(duration, 0))
        let latest = max(0, duration - used)
        let start = videoStart.map { min(max($0, 0), latest) } ?? latest / 2
        return (start, used)
    }
}

/// 色味。全部のコマを同じ色味にそろえる（題名のカードの背景も）
nonisolated enum DigestLook: String, CaseIterable, Identifiable {
    // 無料の色味（そのまま・デジカメ）を先に並べる
    case natural, digicam, film, warm, crisp, mono, retro, lightLeak, dusty, cinema

    static let storageKey = "tripDigestLook"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .natural: return String(localized: "そのまま")
        case .film: return String(localized: "フィルム")
        case .warm: return String(localized: "あたたかい")
        case .crisp: return String(localized: "すっきり")
        case .mono: return String(localized: "白黒")
        case .digicam: return String(localized: "デジカメ")
        case .retro: return String(localized: "レトロ")
        case .lightLeak: return String(localized: "光もれ")
        case .dusty: return String(localized: "ヴィンテージ")
        case .cinema: return String(localized: "シネマ")
        }
    }


    /// Pro の色味。「そのまま」と「デジカメ」は無料（4.0。デジカメは特別に無料にし、代わりに Pro にシネマを足した）
    var isPro: Bool { self != .natural && self != .digicam }

    static var current: DigestLook {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DigestLook.init(rawValue:)) ?? .natural
    }
}

/// 画面の形
enum DigestShape: String, CaseIterable, Identifiable {
    /// 縦長（リール・ストーリーズ・TikTok）
    case vertical
    /// 正方形（投稿）
    case square
    /// 横長（テレビ・パソコン）
    case landscape

    static let storageKey = "tripDigestShape"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .vertical: return String(localized: "縦長")
        case .square: return String(localized: "正方形")
        case .landscape: return String(localized: "横長")
        }
    }

    /// Pro の形（縦長はリール・TikTok に使えるので無料）
    var isPro: Bool { self != .vertical }

    var size: CGSize {
        switch self {
        case .vertical: return CGSize(width: 1080, height: 1920)
        case .square: return CGSize(width: 1080, height: 1080)
        case .landscape: return CGSize(width: 1920, height: 1080)
        }
    }

    static var current: DigestShape {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DigestShape.init(rawValue:)) ?? .vertical
    }
}

/// 1コマの秒数
enum DigestPace {
    static let storageKey = "tripDigestClipSeconds"
    static let choices: [Double] = [1.5, 2, 3, 4]
    static let standard: Double = 2

    static var current: Double {
        let value = UserDefaults.standard.double(forKey: storageKey)
        return choices.contains(value) ? value : standard
    }

    /// 「1.5秒」「2秒」
    static func text(_ seconds: Double) -> String {
        seconds == seconds.rounded() ? String(localized: "\(Int(seconds))秒") : String(localized: "\(seconds, format: .number.precision(.fractionLength(1)).grouping(.never))秒")
    }
}

/// 文字の書体（3.5。Travory Pro）。時刻・場所の名前・題名・地図のカードの文字に使う。
///
/// 端末に入っている書体だけを使う（取り込みや通信をしない）。英字の書体は日本語を持たないので、
/// 日本語は合う書体へつなぐ（エレガント → 明朝、タイプ → 角ゴシック）
nonisolated enum DigestFont: String, CaseIterable, Identifiable {
    case standard, mincho, maru, elegant, typewriter

    static let storageKey = "tripDigestFont"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: return String(localized: "ふつう")
        case .mincho: return String(localized: "明朝")
        case .maru: return String(localized: "まる")
        case .elegant: return String(localized: "エレガント")
        case .typewriter: return String(localized: "タイプ")
        }
    }

    /// Pro の書体（「ふつう」以外）
    var isPro: Bool { self != .standard }

    static var current: DigestFont {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DigestFont.init(rawValue:)) ?? .standard
    }

    /// 太い字か（書体ごとに、太字と細字の2つを使い分ける）
    private static func isBold(_ weight: UIFont.Weight) -> Bool { weight.rawValue >= UIFont.Weight.semibold.rawValue }

    /// この書体の文字。書体が端末に無ければ、ふつうの文字にする
    func font(ofSize size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let bold = Self.isBold(weight)
        let names: [String]
        switch self {
        case .standard:
            return .systemFont(ofSize: size, weight: weight)
        case .mincho:
            names = [bold ? "HiraMinProN-W6" : "HiraMinProN-W3"]
        case .maru:
            names = ["HiraMaruProN-W4"]
        case .elegant:
            names = [bold ? "Didot-Bold" : "Didot", bold ? "HiraMinProN-W6" : "HiraMinProN-W3"]
        case .typewriter:
            names = [bold ? "AmericanTypewriter-Bold" : "AmericanTypewriter", bold ? "HiraginoSans-W6" : "HiraginoSans-W3"]
        }
        guard let first = names.first, let base = UIFont(name: first, size: size) else {
            return .systemFont(ofSize: size, weight: weight)
        }
        let fallbacks = names.dropFirst().map { UIFontDescriptor(fontAttributes: [.name: $0]) }
        guard !fallbacks.isEmpty else { return base }
        return UIFont(descriptor: base.fontDescriptor.addingAttributes([.cascadeList: fallbacks]), size: size)
    }
}
