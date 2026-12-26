import SwiftUI

extension View {
    /// 大きさを数で決めた文字も、iPhone の「文字サイズを変更」に合わせて大きくする（4.4.1）。
    ///
    /// `.font(.system(size: 13))` はその設定に付いてこないため、文字を大きくしている人には
    /// 予定のメモや場所の名前だけが小さいまま残っていた。
    /// - 標準の設定では、今までとまったく同じ大きさ
    /// - 行からはみ出さないよう、大きくするのは 1.5 倍まで。標準より小さくはしない
    /// - アイコンだけの所・カレンダーのマス・画像に書き出す画面では使わない（大きさが変わると崩れるため）
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, design: design))
    }
}

private struct ScaledSystemFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content.font(.system(size: ScaledFontSize.size(size, scale: scale), weight: weight, design: design))
    }
}

enum ScaledFontSize {
    static let maxScale: CGFloat = 1.5

    static func size(_ size: CGFloat, scale: CGFloat) -> CGFloat {
        size * min(max(scale, 1), maxScale)
    }
}
