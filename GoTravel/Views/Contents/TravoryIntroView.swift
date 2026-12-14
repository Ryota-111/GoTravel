//
//  TravoryIntroView.swift
//  Travory
//
//  エントリー画面のアニメーション（4.0。4.4 で見せ方を磨いた）。
//  1. オレンジのペン先が左から走り、「Travory」をペンで書くように左から出していく（約1秒）
//  2. 書き終わった「y」の払いの先から飛行機が飛び立ち、細い線から太くなる飛行機雲を引いて
//     文字の上を回り、左の画面外へ抜ける（約1.3秒）
//  3. 飛行機が抜けるところで onFinish を呼ぶ。文字だけ止まって待たせる時間は作らない
//
//  前は文字の輪郭を二重の線でなぞっていて手書きに見えず、飛行機も小さくてほとんど見えず、
//  抜けたあと文字だけで約1秒止まっていた。
//
//  色はブランドの色（標準テーマ）：文字は青、ペン先・飛行機・飛行機雲はオレンジ。
//  背景は白（ダークは黒）なので、飛行機雲は白ではなくオレンジにしている。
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
    /// 速さ。1 でふつう（約2.2秒）、2 なら半分の時間。2回目からの起動は速くする（4.1）
    var speed: Double = 1
    /// false のあいだは動き出さない（裏でホームを組み立て終えるのを待つ。4.4）
    var isReady = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock = IntroClock()

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !isReady)) { context in
            let time = reduceMotion ? TravoryIntroTiming.writeDuration
                : clock.advance(to: context.date, speed: isReady ? max(speed, 0.1) : 0)
            TravoryIntroScene(time: time, showsFlight: !reduceMotion, background: background)
                .onChange(of: !reduceMotion && time >= TravoryIntroTiming.finish) { _, done in
                    if done { onFinish() }
                }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Travory")
        .task(id: isReady) {
            guard reduceMotion, isReady else { return }
            try? await Task.sleep(for: .milliseconds(600))
            onFinish()
        }
    }
}

/// アニメーションの時計。コマとコマの間が空いても（起動の直後は重くて画面が止まることがある）、
/// 1コマで進めるのは 1/30 秒までにする。止まったあいだに書くところや飛ぶところを飛ばさず、続きから動かすため
final class IntroClock {
    private var last: Date?
    private(set) var elapsed: Double = 0

    func advance(to now: Date, speed: Double) -> Double {
        if let last, speed > 0 {
            elapsed += min(max(now.timeIntervalSince(last), 0), 1.0 / 30) * speed
        }
        last = now
        return elapsed
    }
}

/// 時間の配分（秒。速さ 1 のとき）。絵はこの時刻だけで決まる
enum TravoryIntroTiming {
    static let writeDuration = 1.05
    /// 書き終わる直前に飛び立つ（ペン先がそのまま飛行機になって見えるように）
    static let takeoff = 0.95
    static let flightDuration = 1.35
    /// 飛行機が画面の外へ抜けるところで次の画面へ（抜けたあとに待たせない）
    static let finish = takeoff + flightDuration - 0.15

    /// 書き出しはすっと、終わりはゆっくり
    static let writeCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.35, y: 0),
                                             endControlPoint: UnitPoint(x: 0.3, y: 1))
    /// 飛び立ちはゆっくり、上に回りながらだんだん速く、最後は勢いよく抜ける
    static let flightCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.45, y: 0),
                                              endControlPoint: UnitPoint(x: 0.75, y: 0.8))

    static func write(at time: Double) -> CGFloat {
        CGFloat(writeCurve.value(at: min(max(time / writeDuration, 0), 1)))
    }

    static func flight(at time: Double) -> CGFloat {
        CGFloat(flightCurve.value(at: min(max((time - takeoff) / flightDuration, 0), 1)))
    }
}

/// ある時刻の絵
struct TravoryIntroScene: View {
    var time: Double
    var showsFlight = true
    var background: Color = .white
    /// 文字の色（標準テーマの青）
    var wordColor: Color = .blue
    /// ペン先・飛行機・飛行機雲の色（標準テーマのオレンジ）
    var planeColor: Color = .orange

    var body: some View {
        Canvas { context, size in
            let g = IntroGeometry.make(for: size)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(background))
            drawWord(in: &context, g, size: size)
            if showsFlight { drawFlight(in: &context, g) }
        }
    }

    /// 文字を左から出す。出ていく端はぼかし、そこにペン先の光を置く
    private func drawWord(in context: inout GraphicsContext, _ g: IntroGeometry, size: CGSize) {
        let write = TravoryIntroTiming.write(at: time)
        guard write > 0 else { return }
        let bounds = g.wordBounds
        let feather: CGFloat = 26
        let front = bounds.minX - feather + (bounds.width + feather * 2) * write
        context.drawLayer { layer in
            layer.fill(g.word, with: .color(wordColor))
            layer.blendMode = .destinationIn
            layer.fill(Path(CGRect(origin: .zero, size: size)),
                       with: .linearGradient(Gradient(colors: [.black, .clear]),
                                             startPoint: CGPoint(x: front - feather, y: 0),
                                             endPoint: CGPoint(x: front, y: 0)))
        }

        // ペン先：出ていく端の、インクのあるあたり。出だしと書き終わりはふわっと
        guard write < 1 else { return }
        let x = min(max(front - feather * 0.45, bounds.minX), bounds.maxX)
        let tip = CGPoint(x: x, y: g.inkY(at: x))
        let alpha = min(write * 10, 1) * min((1 - write) * 10, 1)
        let glow: CGFloat = 16
        context.fill(Path(ellipseIn: CGRect(x: tip.x - glow, y: tip.y - glow, width: glow * 2, height: glow * 2)),
                     with: .radialGradient(Gradient(colors: [planeColor.opacity(0.5 * alpha), planeColor.opacity(0)]),
                                           center: tip, startRadius: 0, endRadius: glow))
        context.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)),
                     with: .color(planeColor.opacity(alpha)))
    }

    /// 飛行機と、後ろに伸びる飛行機雲（尾は細く薄く、飛行機の近くは太く濃く）
    private func drawFlight(in context: inout GraphicsContext, _ g: IntroGeometry) {
        let progress = TravoryIntroTiming.flight(at: time)
        guard progress > 0, progress < 1 else { return }

        let trail = g.flight.points(from: max(0, progress - 0.5), to: progress)
        if trail.count > 1 {
            for i in 1..<trail.count {
                let f = CGFloat(i) / CGFloat(trail.count - 1)
                var segment = Path()
                segment.move(to: trail[i - 1])
                segment.addLine(to: trail[i])
                context.stroke(segment, with: .color(planeColor.opacity(0.6 * f)),
                               style: StrokeStyle(lineWidth: 0.8 + 4.2 * f, lineCap: .round))
            }
        }

        let pose = g.flight.pose(progress)
        let lift = min(progress / 0.3, 1)  // 飛び立ってから大きくなりきるまで
        let plane = context.resolve(Text(Image(systemName: "airplane"))
            .font(.system(size: 40, weight: .semibold))
            .foregroundColor(planeColor))
        var c = context
        c.translateBy(x: pose.point.x, y: pose.point.y)
        c.rotate(by: pose.angle)
        let scale = 0.45 + 0.65 * lift * (2 - lift)
        c.scaleBy(x: scale, y: scale)
        c.draw(plane, at: .zero, anchor: .center)
    }
}

/// 画面の大きさごとの形（文字・飛行機の道・ペン先の高さ）。毎コマ作り直さないよう、最後の1つを持っておく
struct IntroGeometry {
    let size: CGSize
    let word: Path
    let wordBounds: CGRect
    let flight: IntroFlightPath
    /// 横 2pt ごとの、インクのある高さ（ペン先を文字の上に置くため）
    private let inkYs: [CGFloat]
    private static let inkStep: CGFloat = 2

    nonisolated(unsafe) private static var last: IntroGeometry?

    static func make(for size: CGSize) -> IntroGeometry {
        if let last, last.size == size { return last }
        let made = IntroGeometry(size: size)
        last = made
        return made
    }

    private init(size: CGSize) {
        self.size = size
        var t = TravoryWord.transform(in: size)
        word = TravoryWord.glyphPath.copy(using: &t).map(Path.init) ?? Path()
        let bounds = TravoryWord.wordBounds(in: size)
        wordBounds = bounds
        flight = IntroFlightPath(size: size)

        // 輪郭の点を縦の帯ごとに平均し、空いた帯は両隣からつなぎ、なめらかにする
        let n = max(Int((bounds.width / Self.inkStep).rounded(.up)) + 1, 1)
        var sums = [CGFloat](repeating: 0, count: n), counts = [Int](repeating: 0, count: n)
        for point in TravoryWord.outlinePoints {
            let p = point.applying(t)
            let i = Int(((p.x - bounds.minX) / Self.inkStep).rounded())
            guard i >= 0, i < n else { continue }
            sums[i] += p.y
            counts[i] += 1
        }
        var ys: [CGFloat?] = (0..<n).map { counts[$0] > 0 ? sums[$0] / CGFloat(counts[$0]) : nil }
        let known = ys.indices.filter { ys[$0] != nil }
        if known.isEmpty {
            ys = Array(repeating: bounds.midY, count: n)
        } else {
            for i in ys.indices where ys[i] == nil {
                let before = known.last { $0 < i }, after = known.first { $0 > i }
                switch (before, after) {
                case let (b?, a?):
                    let f = CGFloat(i - b) / CGFloat(a - b)
                    ys[i] = ys[b]! + (ys[a]! - ys[b]!) * f
                case let (b?, nil): ys[i] = ys[b]
                case let (nil, a?): ys[i] = ys[a]
                default: break
                }
            }
        }
        let raw = ys.map { $0 ?? bounds.midY }
        let window = 6
        inkYs = raw.indices.map { i in
            let lo = max(0, i - window), hi = min(raw.count - 1, i + window)
            return raw[lo...hi].reduce(0, +) / CGFloat(hi - lo + 1)
        }
    }

    func inkY(at x: CGFloat) -> CGFloat {
        guard !inkYs.isEmpty else { return wordBounds.midY }
        let i = Int(((x - wordBounds.minX) / Self.inkStep).rounded())
        return inkYs[min(max(i, 0), inkYs.count - 1)]
    }
}

// MARK: - 文字の形

/// 「Travory」の文字の輪郭。画面の中央に収まるように拡大・配置する
enum TravoryWord {
    /// 筆記体のフォント（iOS 標準搭載）。見つからなければ標準のフォントになる
    static let fontName = "SnellRoundhand-Bold"
    static let text = "Travory"

    /// 文字の輪郭（フォント座標系・y は上向き）と、飛行機が飛び立つ位置
    nonisolated(unsafe) private static let built = build()
    static var glyphPath: CGPath { built.path }
    static var takeoffPoint: CGPoint { built.takeoff }
    /// 輪郭の上の点（曲線は途中の点も入れる）。ペン先の高さを決めるのに使う
    static var outlinePoints: [CGPoint] { built.outline }

    private static func build() -> (path: CGPath, takeoff: CGPoint, outline: [CGPoint]) {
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
        var outline: [CGPoint] = []
        var current = CGPoint.zero
        result.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint, .addLineToPoint:
                let end = e.points[0]
                if e.type == .addLineToPoint {
                    for k in 1...3 {
                        let t = CGFloat(k) / 4
                        outline.append(CGPoint(x: current.x + (end.x - current.x) * t, y: current.y + (end.y - current.y) * t))
                    }
                }
                current = end
            case .addQuadCurveToPoint:
                let c = e.points[0], end = e.points[1]
                for k in 1...7 {
                    let t = CGFloat(k) / 8, u = 1 - t
                    outline.append(CGPoint(x: u * u * current.x + 2 * u * t * c.x + t * t * end.x,
                                           y: u * u * current.y + 2 * u * t * c.y + t * t * end.y))
                }
                current = end
            case .addCurveToPoint:
                let c1 = e.points[0], c2 = e.points[1], end = e.points[2]
                for k in 1...7 {
                    let t = CGFloat(k) / 8, u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    outline.append(CGPoint(x: a * current.x + b * c1.x + c * c2.x + d * end.x,
                                           y: a * current.y + b * c1.y + c * c2.y + d * end.y))
                }
                current = end
            default:
                return
            }
            outline.append(current)
            if current.x > rightmost.x { rightmost = current }  // 線の上の点だけ
        }
        return (result, rightmost.x.isFinite ? rightmost : .zero, outline)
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

    /// 道のりの割合 from〜to の間の点（飛行機雲を描くため）
    func points(from: CGFloat, to: CGFloat) -> [CGPoint] {
        guard to > from else { return [] }
        let count = max(Int((to - from) * 120), 2)
        return (0...count).map { pose(from + (to - from) * CGFloat($0) / CGFloat(count)).point }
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

#Preview {
    TravoryIntroView()
}
