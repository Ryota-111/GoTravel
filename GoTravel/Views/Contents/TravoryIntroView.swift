//
//  TravoryIntroView.swift
//  Travory
//
//  エントリー画面のアニメーション。
//  1. 「Travory」の文字を、線で書いていく（約1.2秒）
//  2. 文字の右端（「y」の払いの先）から飛行機が飛び立ち、文字の上をなぞるように左へ回って、
//     そのまま左へ抜けていく（約1.5秒）。飛び立つのに合わせて文字を塗りつぶし、軌跡はあとで消える
//  3. 終わったら onFinish を呼ぶ
//
//  色はブランドの色（標準テーマ）：文字は青、飛行機と軌跡はオレンジ。
//  「視差効果を減らす」がオンの場合は、アニメーションせず完成形を表示します。
//

import SwiftUI
import CoreText

// MARK: - 画面

struct TravoryIntroView: View {
    /// アニメーションが終わったときに呼ばれる
    var onFinish: () -> Void = {}
    /// 背景色（Launch Screen の背景色と同じにすると、切り替わりがちらつきません）
    var background: Color = .white
    /// 速さ。1 でふつう（約2.8秒）、2 なら半分の時間（約1.4秒）。2回目からの起動は速くする（4.1）
    var speed: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draw: CGFloat = 0     // 文字を書く進み具合 0→1
    @State private var fill: Double = 0      // 文字の塗り 0→1
    @State private var flight: CGFloat = 0   // 飛行機の進み具合 0→1（道のりの長さで）
    @State private var trail: Double = 1     // 軌跡の濃さ（最後に消す）

    var body: some View {
        TravoryIntroScene(draw: draw, fill: fill, flight: flight, trail: trail, background: background)
            .ignoresSafeArea()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Travory")
            .task { await run() }
    }

    private func run() async {
        if reduceMotion {
            draw = 1
            fill = 1
            try? await Task.sleep(for: .milliseconds(600))
            onFinish()
            return
        }

        let speed = max(speed, 0.1)
        withAnimation(TravoryIntroTiming.drawAnimation.speed(speed)) { draw = 1 }
        try? await Task.sleep(for: .seconds(TravoryIntroTiming.takeoff / speed))

        withAnimation(TravoryIntroTiming.flightAnimation.speed(speed)) { flight = 1 }
        withAnimation(TravoryIntroTiming.fillAnimation.speed(speed)) { fill = 1 }
        withAnimation(TravoryIntroTiming.trailAnimation.speed(speed)) { trail = 0 }
        try? await Task.sleep(for: .seconds((TravoryIntroTiming.total - TravoryIntroTiming.takeoff) / speed))

        onFinish()
    }
}

/// 時間の配分（動画で確かめるときも同じ値を使う）
enum TravoryIntroTiming {
    static let drawDuration = 1.2
    /// 書き終わる少し前に飛び立つ（止まらずにつながって見えるように）
    static let takeoff = 1.1
    static let flightDuration = 1.5
    static let total = 2.8

    static var drawAnimation: Animation { .timingCurve(0.45, 0, 0.25, 1, duration: drawDuration) }
    /// 飛び立ちはゆっくり、上に回りながらだんだん速く、最後は勢いよく抜ける
    static var flightAnimation: Animation { .timingCurve(0.5, 0, 0.7, 0.75, duration: flightDuration) }
    static var fillAnimation: Animation { .easeOut(duration: 0.5).delay(0.1) }
    static var trailAnimation: Animation { .easeIn(duration: 0.4).delay(flightDuration - 0.25) }
}

/// ある瞬間の絵（アニメーションはこの値を動かす）
struct TravoryIntroScene: View {
    var draw: CGFloat
    var fill: Double
    var flight: CGFloat
    var trail: Double
    var background: Color = .white
    /// 文字の色（標準テーマの青）
    var wordColor: Color = .blue
    /// 飛行機と軌跡の色（標準テーマのオレンジ）
    var planeColor: Color = .orange

    var body: some View {
        GeometryReader { geo in
            ZStack {
                background

                // 塗り（飛び立つのに合わせてふわっと出す）
                TravoryWordShape()
                    .fill(wordColor)
                    .opacity(fill)

                // 書いていく線
                TravoryWordShape()
                    .trim(from: 0, to: draw)
                    .stroke(wordColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .opacity(1 - fill * 0.6)

                // 飛行機の軌跡（点線。道のりの長さで伸びる）
                IntroFlightPathShape()
                    .trim(from: 0, to: flight)
                    .stroke(planeColor.opacity(0.55),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 8]))
                    .opacity(trail)

                // 飛行機
                Image(systemName: "airplane")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(planeColor)
                    .modifier(PlaneAlongPath(progress: flight, size: geo.size))
                    .opacity(flight > 0 && flight < 1 ? 1 : 0)
            }
        }
    }
}

// MARK: - 文字の形

/// 「Travory」の文字の輪郭。画面の中央に収まるように拡大・配置する
struct TravoryWordShape: Shape {
    func path(in rect: CGRect) -> Path {
        var t = TravoryWord.transform(in: rect.size)
        guard let p = TravoryWord.glyphPath.copy(using: &t) else { return Path() }
        return Path(p)
    }
}

enum TravoryWord {
    /// 筆記体のフォント（iOS 標準搭載）。見つからなければ標準のフォントになる
    static let fontName = "SnellRoundhand-Bold"
    static let text = "Travory"

    /// 文字の輪郭（フォント座標系・y は上向き）と、飛行機が飛び立つ位置
    nonisolated(unsafe) private static let built = build()
    static var glyphPath: CGPath { built.path }
    static var takeoffPoint: CGPoint { built.takeoff }

    private static func build() -> (path: CGPath, takeoff: CGPoint) {
        let font = CTFontCreateWithName(fontName as CFString, 100, nil)
        let attr = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(attr)
        let result = CGMutablePath()

        let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
        for run in runs {
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont: CTFont = attrs[kCTFontAttributeName as String].map { $0 as! CTFont } ?? font
            for i in 0..<CTRunGetGlyphCount(run) {
                let range = CFRange(location: i, length: 1)
                var glyph = CGGlyph()
                var position = CGPoint.zero
                CTRunGetGlyphs(run, range, &glyph)
                CTRunGetPositions(run, range, &position)
                if let glyphPath = CTFontCreatePathForGlyph(runFont, glyph, nil) {
                    result.addPath(glyphPath, transform: CGAffineTransform(translationX: position.x, y: position.y))
                }
            }
        }

        // 飛び立つ位置は、文字のいちばん右の点（「y」の払いの先）
        var rightmost = CGPoint(x: -CGFloat.infinity, y: 0)
        result.applyWithBlock { element in
            let e = element.pointee
            let n: Int
            switch e.type {
            case .moveToPoint, .addLineToPoint: n = 1
            case .addQuadCurveToPoint: n = 2
            case .addCurveToPoint: n = 3
            default: n = 0
            }
            if n > 0, e.points[n - 1].x > rightmost.x { rightmost = e.points[n - 1] }  // 線の上の点だけ
        }
        return (result, rightmost.x.isFinite ? rightmost : .zero)
    }

    /// 文字を置く枠（画面幅の 76%、縦方向の中央）
    static func wordRect(in size: CGSize) -> CGRect {
        let w = size.width * 0.76
        let h = w * 0.5
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// フォント座標 → 画面座標（y を反転し、枠に収める）
    static func transform(in size: CGSize) -> CGAffineTransform {
        let rect = wordRect(in: size)
        let bb = glyphPath.boundingBoxOfPath
        guard bb.width > 0, bb.height > 0 else { return .identity }
        let s = min(rect.width / bb.width, rect.height / bb.height)
        return CGAffineTransform(a: s, b: 0, c: 0, d: -s,
                                 tx: rect.midX - bb.midX * s,
                                 ty: rect.midY + bb.midY * s)
    }

    /// 画面の上の、文字が描かれている範囲
    static func wordBounds(in size: CGSize) -> CGRect {
        glyphPath.boundingBoxOfPath.applying(transform(in: size))
    }
}

// MARK: - 飛行機の道

/// 「y」の払いの先から飛び立ち、文字の上を1本のきれいな弧で回って、左の画面外へ抜ける道。
/// 道のりの長さで位置を決める（速さがむらにならないように）
struct IntroFlightPath {
    private(set) var samples: [CGPoint] = []
    private var lengths: [CGFloat] = []   // 最初からの道のり

    init(size: CGSize) {
        let word = TravoryWord.wordBounds(in: size)
        let tip = TravoryWord.takeoffPoint.applying(TravoryWord.transform(in: size))
        // 1本の3次ベジェで、払いの先から右上へ上がり、文字の上を大きな弧で回って左の画面外へ。
        // 出だしの向きは「y」の払いの向き（右上）に合わせる
        let start = tip
        let c1 = CGPoint(x: tip.x + word.width * 0.32, y: tip.y - word.height * 1.9)
        let c2 = CGPoint(x: word.minX + word.width * 0.25, y: word.minY - word.height * 1.5)
        let end = CGPoint(x: -90, y: word.minY - word.height * 0.2)
        samples = (0...240).map { i in
            let t = CGFloat(i) / 240, u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
            return CGPoint(x: a * start.x + b * c1.x + c * c2.x + d * end.x,
                           y: a * start.y + b * c1.y + c * c2.y + d * end.y)
        }
        lengths = [0]
        for i in 1..<samples.count {
            lengths.append(lengths[i - 1] + hypot(samples[i].x - samples[i - 1].x, samples[i].y - samples[i - 1].y))
        }
    }

    var path: Path {
        var p = Path()
        guard let first = samples.first else { return p }
        p.move(to: first)
        for point in samples.dropFirst() { p.addLine(to: point) }
        return p
    }

    /// 道のりの割合 t（0→1）の位置と、進む向き
    func pose(_ t: CGFloat) -> (point: CGPoint, angle: Angle) {
        guard samples.count > 1, let total = lengths.last, total > 0 else { return (.zero, .zero) }
        let target = min(max(t, 0), 1) * total
        var i = 1
        while i < lengths.count - 1, lengths[i] < target { i += 1 }
        let a = samples[i - 1], b = samples[i]
        let span = max(lengths[i] - lengths[i - 1], 0.0001)
        let f = (target - lengths[i - 1]) / span
        let point = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
        // 向きは少し先の点から（カクつかないように）
        let ahead = samples[min(i + 3, samples.count - 1)]
        let behind = samples[max(i - 3, 0)]
        return (point, .radians(atan2(ahead.y - behind.y, ahead.x - behind.x)))
    }
}

struct IntroFlightPathShape: Shape {
    func path(in rect: CGRect) -> Path { IntroFlightPath(size: rect.size).path }
}

/// 飛行機を道に沿って動かし、進む向きに向ける（SF Symbols の airplane は右向き）。
/// 飛び立ちは小さく、上がるにつれて大きく（近づいてくるように）、曲がるときは少し傾ける
struct PlaneAlongPath: ViewModifier, Animatable {
    var progress: CGFloat
    let size: CGSize

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let path = IntroFlightPath(size: size)
        let pose = path.pose(progress)
        let lift = min(progress / 0.35, 1)  // 飛び立ってから大きくなりきるまで
        content
            .scaleEffect(0.55 + 0.6 * lift * (2 - lift))
            .rotationEffect(pose.angle)
            .position(pose.point)
    }
}

#Preview {
    TravoryIntroView()
}
