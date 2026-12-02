import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import MapKit
import UIKit

// MARK: - 旅のダイジェストの仕上げ（3.2）
//
// ほかの Vlog アプリと比べて足りなかった3つ。
// - 最初の題名のカード（旅行名・Day・日付・行き先）
// - 最後の地図のカード（その日の行程を番号つきのピンと線で）
// - 音楽（アプリに入れた曲を下に敷き、最後はだんだん小さくする）

extension TripDigestComposer {

    /// 最初のカードに出す文字
    struct Opening {
        var title: String
        var subtitle: String
        var destination: String?
    }

    /// 題名のカードの長さ
    static let openingSeconds = 2.4

    /// 題名のカードの、その時点での見え方。
    /// 0〜0.35秒で文字が下から出て、1.0〜1.5秒で消える。1.0秒から1.4秒かけてゆっくりぼかしと暗さが抜け、最後のコマでは
    /// 1コマ目の最初の絵そのものになる（つなぎ目が見えない）
    struct OpeningLook: Equatable {
        /// ぼかし（0〜1。1 で一番ぼかす）
        var blur: Double
        /// 文字の濃さ（0〜1）
        var textAlpha: Double
        /// 文字が下から上がってくる残り（0〜1。1 で一番下）
        var textRise: Double

        static func at(_ time: Double) -> OpeningLook {
            func smooth(_ from: Double, _ to: Double) -> Double {
                let x = min(max((time - from) / (to - from), 0), 1)
                return x * x * (3 - 2 * x)
            }
            let textIn = smooth(0, 0.35)
            return OpeningLook(blur: 1 - smooth(1.0, openingSeconds),
                               textAlpha: textIn * (1 - smooth(1.0, 1.5)),
                               textRise: 1 - textIn)
        }
    }

    /// 題名のカードの1コマ。background は1コマ目の最初の絵（画面いっぱいに広げたもの）
    static func openingFrame(background: CIImage, text: CIImage?, time: Double) -> CIImage {
        let look = OpeningLook.at(time)
        let canvas = CGRect(origin: .zero, size: renderSize)
        var scene = background
        if look.blur > 0.01 {
            scene = background.clampedToExtent()
                .applyingGaussianBlur(sigma: 36 * look.blur)
                .cropped(to: canvas)
            let dim = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0.42 * look.blur)).cropped(to: canvas)
            scene = dim.composited(over: scene)
        }
        guard let text else { return scene }
        // CIImage は上が +y。下から上がってくるので、はじめは少し下げておく
        let risen = text.transformed(by: CGAffineTransform(translationX: 0, y: -36 * look.textRise))
        return scene.applyingOverlay(risen, alpha: look.textAlpha)
    }

    /// 題名のカードの止まった見本（文字がいちばん見えているところ）。背景が無ければ暗い色の上に
    static func openingImage(_ opening: Opening, background: CIImage?) -> CIImage? {
        let base = background.map { fill($0, zoom: 1).composited(over: .black) }
            ?? CIImage(color: CIColor(red: 0.08, green: 0.09, blue: 0.12)).cropped(to: CGRect(origin: .zero, size: renderSize))
        return openingFrame(background: base, text: openingTextImage(opening), time: 0.7)
    }

    /// 題名のカードの文字だけ（地は透明）。行き先・題名・短い線・日付
    static func openingTextImage(_ opening: Opening) -> CIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let W = renderSize.width, H = renderSize.height
        let text = UIGraphicsImageRenderer(size: renderSize, format: format).image { context in
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byWordWrapping
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.45)
            shadow.shadowBlurRadius = 12
            // 文字の書体（3.5。Pro）
            let typeface = DigestFont.current
            func draw(_ string: String, size: CGFloat, weight: UIFont.Weight, alpha: CGFloat, top: CGFloat,
                      lines: Int = 1, kern: CGFloat = 0) -> CGFloat {
                var fontSize = size
                func attrs() -> [NSAttributedString.Key: Any] {
                    [.font: typeface.font(ofSize: fontSize, weight: weight),
                     .foregroundColor: UIColor.white.withAlphaComponent(alpha),
                     .paragraphStyle: style, .shadow: shadow, .kern: kern]
                }
                let width = W - 140
                var box = (string as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                            options: [.usesLineFragmentOrigin], attributes: attrs(), context: nil)
                // 何行になったかは、同じ文字を1行で書いたときの高さと比べて数える（行の高い書体でも縮めすぎない。3.5）
                func lineHeight() -> CGFloat {
                    (string as NSString).boundingRect(with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
                                                      options: [.usesLineFragmentOrigin], attributes: attrs(), context: nil).height
                }
                while box.height > lineHeight() * CGFloat(lines) * 1.2 && fontSize > size * 0.35 {
                    fontSize -= 2
                    box = (string as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                            options: [.usesLineFragmentOrigin], attributes: attrs(), context: nil)
                }
                let height = ceil(box.height)
                (string as NSString).draw(with: CGRect(x: 70, y: top, width: width, height: height),
                                          options: [.usesLineFragmentOrigin], attributes: attrs(), context: nil)
                return height
            }

            var top = H * 0.36
            if let destination = opening.destination, !destination.isEmpty {
                top += draw(destination.uppercased(), size: 40, weight: .semibold, alpha: 0.85, top: top, kern: 6) + 28
            }
            top += draw(opening.title, size: 104, weight: .heavy, alpha: 1, top: top, lines: 2) + 30
            // 題名と日付の間の短い線
            context.cgContext.setFillColor(UIColor.white.withAlphaComponent(0.8).cgColor)
            context.cgContext.fill(CGRect(x: W / 2 - 40, y: top, width: 80, height: 4))
            top += 34
            _ = draw(opening.subtitle, size: 44, weight: .semibold, alpha: 0.92, top: top)
        }
        return text.cgImage.map { CIImage(cgImage: $0) }
    }

    // MARK: 地図のカード

    /// 地図のカード。画面いっぱいの地図に、回った順に経路が伸びていき、着いたところで番号のピンが出る。
    /// 文字はほかのコマと同じ部品（`overlayImage`）で、選んだ位置に出す
    struct MapCard {
        static let seconds = 3.0
        /// 場所の名前の札を付ける上限（多いと地図が埋まる）
        static let maxLabels = 6
        /// 経路を引き終えるまで（そのあとは止めて見せる）
        static let drawStart = 0.25, drawEnd = 2.2

        let map: UIImage
        /// 場所の位置（絵の左上から）
        let points: [CGPoint]
        let names: [String]
        let overlay: CIImage?

        /// i 番目のピンが出る時刻
        func arrival(_ i: Int) -> Double {
            guard points.count > 1 else { return Self.drawStart }
            return Self.drawStart + (Self.drawEnd - Self.drawStart) * Double(i) / Double(points.count - 1)
        }

        func frame(at time: Double) -> CIImage? {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let blue = UIColor.systemBlue, orange = UIColor.systemOrange
            let image = UIGraphicsImageRenderer(size: renderSize, format: format).image { context in
                let cg = context.cgContext
                map.draw(in: CGRect(origin: .zero, size: renderSize))

                // 経路（白い点線）。今いる区間は途中まで
                if points.count >= 2, time > Self.drawStart {
                    let path = UIBezierPath()
                    path.move(to: points[0])
                    for i in 1..<points.count {
                        let from = arrival(i - 1), to = arrival(i)
                        if time >= to {
                            path.addLine(to: points[i])
                        } else {
                            let x = (time - from) / (to - from)
                            let a = points[i - 1], b = points[i]
                            path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * x, y: a.y + (b.y - a.y) * x))
                            break
                        }
                    }
                    path.lineWidth = 9
                    path.lineCapStyle = .round
                    path.lineJoinStyle = .round
                    path.setLineDash([0.1, 20], count: 2, phase: 0)
                    cg.setShadow(offset: .zero, blur: 6, color: UIColor.black.withAlphaComponent(0.5).cgColor)
                    UIColor.white.withAlphaComponent(0.95).setStroke()
                    path.stroke()
                    cg.setShadow(offset: .zero, blur: 0, color: nil)
                }

                // ピンと名前の札。着いた瞬間に少し大きく出て、元の大きさに戻る
                for (i, center) in points.enumerated() {
                    let elapsed = time - arrival(i)
                    guard elapsed >= 0 else { continue }
                    let x = min(elapsed / 0.25, 1)
                    let pop = 1 + 0.25 * sin(x * .pi) * (1 - x)
                    let appear = min(elapsed / 0.12, 1)
                    let radius = 32 * CGFloat(pop) * CGFloat(0.4 + 0.6 * appear)
                    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    cg.setAlpha(CGFloat(appear))
                    cg.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: UIColor.black.withAlphaComponent(0.4).cgColor)
                    (i == points.count - 1 ? orange : blue).setFill()
                    UIBezierPath(ovalIn: rect).fill()
                    cg.setShadow(offset: .zero, blur: 0, color: nil)
                    UIColor.white.setStroke()
                    let ring = UIBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3))
                    ring.lineWidth = 5
                    ring.stroke()
                    let number = "\(i + 1)" as NSString
                    let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 30 * CGFloat(pop), weight: .bold),
                                                                .foregroundColor: UIColor.white]
                    let size = number.size(withAttributes: attrs)
                    number.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: attrs)

                    if i < names.count {
                        drawLabel(names[i], next: center, alpha: appear)
                    }
                    cg.setAlpha(1)
                }
            }
            guard let cg = image.cgImage else { return nil }
            return CIImage(cgImage: cg).applyingOverlay(overlay)
        }

        /// ピンの横の名前の札（右に入らなければ左に）
        private func drawLabel(_ name: String, next center: CGPoint, alpha: Double) {
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 30, weight: .semibold),
                                                        .foregroundColor: UIColor.white]
            let maxText: CGFloat = 360
            let textSize = (name as NSString).boundingRect(with: CGSize(width: maxText, height: 40),
                                                           options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                                           attributes: attrs, context: nil).size
            let chip = CGSize(width: ceil(min(textSize.width, maxText)) + 28, height: 52)
            var x = center.x + 44
            if x + chip.width > renderSize.width - 24 { x = center.x - 44 - chip.width }
            let rect = CGRect(x: max(x, 24), y: center.y - chip.height / 2, width: chip.width, height: chip.height)
            UIColor.black.withAlphaComponent(0.55).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: chip.height / 2).fill()
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            var textAttrs = attrs
            textAttrs[.paragraphStyle] = style
            (name as NSString).draw(in: CGRect(x: rect.minX + 14, y: rect.midY - textSize.height / 2,
                                               width: rect.width - 28, height: textSize.height),
                                    withAttributes: textAttrs)
        }
    }

    /// 地図のカードを作る（地図を読む）。電波が無いなどで読めなければ nil（カードを入れずに作る）
    /// - Parameters:
    ///   - caption: 小さい1行（「Day 2」）
    ///   - headline: 大きい文字（行き先や旅行名）
    static func mapCard(stops: [TripDigest.MapStop], caption: String, headline: String,
                        position: TextPosition, watermark: Bool) async -> MapCard? {
        guard !stops.isEmpty else { return nil }
        let W = renderSize.width, H = renderSize.height
        // 経路を置く範囲。文字の位置と重ならないところ
        let area: CGRect = {
            switch position.forMapCard {
            case .bottomLeft, .cameraDate, .hidden: return CGRect(x: W * 0.14, y: H * 0.12, width: W * 0.72, height: H * 0.5)
            case .topRight: return CGRect(x: W * 0.14, y: H * 0.36, width: W * 0.72, height: H * 0.5)
            case .center: return CGRect(x: W * 0.14, y: H * 0.1, width: W * 0.72, height: H * 0.5)
            }
        }()
        let fitted = mapRect(fitting: stops, into: area)
        let options = MKMapSnapshotter.Options()
        options.mapRect = fitted.rect
        options.size = renderSize
        options.scale = 1
        // 写真のあいだに入れてもなじむよう、色を抑えた暗い地図にする
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }

        // 絵の中の位置は自分で出す。日付変更線をまたぐ地図では、`snapshot.point(for:)` が
        // 地球の反対側の写しの位置を返すことがあるため
        let points = fitted.mapPoints.map { point in
            CGPoint(x: (point.x - fitted.rect.minX) / fitted.perPixel, y: (point.y - fitted.rect.minY) / fitted.perPixel)
        }
        let overlay = overlayImage(caption: caption, headline: headline, title: nil, subtitle: "",
                                   position: position.forMapCard, watermark: watermark, centerTop: 0.7)
        return MapCard(map: snapshot.image, points: points,
                       names: stops.count <= MapCard.maxLabels ? stops.map(\.name) : [],
                       overlay: overlay)
    }

    /// 全部の場所が area（絵の中の範囲）に収まる地図の範囲。1か所だけなら、その周り1.5kmほど。
    ///
    /// 日付変更線をまたぐ旅行（羽田 → ホノルル → ロサンゼルス）は、経度のいちばん短い弧で囲む。
    /// 地図の座標のまま最小と最大を取ると、地球を反対に回ってヨーロッパと大西洋の側が映り、
    /// 道のりの線もそちらを通っていた。弧の真ん中から半周より遠い場所は、地球1周分ずらして並べる
    /// - Returns: 地図の範囲、絵の1点あたりの地図の長さ、ずらしたあとの各場所の位置
    private static func mapRect(fitting stops: [TripDigest.MapStop], into area: CGRect)
        -> (rect: MKMapRect, perPixel: Double, mapPoints: [MKMapPoint]) {
        let coordinates = stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        let world = MKMapSize.world.width
        let centerLongitude = MapRegionFitting.shortestLongitudeArc(coordinates.map(\.longitude)).center
        let arcCenterX = MKMapPoint(CLLocationCoordinate2D(latitude: 0, longitude: centerLongitude)).x
        let mapPoints = coordinates.map { coordinate -> MKMapPoint in
            var point = MKMapPoint(coordinate)
            if point.x - arcCenterX > world / 2 { point.x -= world }
            if arcCenterX - point.x > world / 2 { point.x += world }
            return point
        }
        let minX = mapPoints.map(\.x).min()!, maxX = mapPoints.map(\.x).max()!
        let minY = mapPoints.map(\.y).min()!, maxY = mapPoints.map(\.y).max()!
        let minimum = 1500 * MKMapPointsPerMeterAtLatitude(stops[0].latitude)
        // 絵の1点あたりの地図の長さ
        let perPixel = max(max(maxX - minX, minimum) / area.width, max(maxY - minY, minimum) / area.height)
        let width = renderSize.width * perPixel, height = renderSize.height * perPixel
        let centerX = (minX + maxX) / 2, centerY = (minY + maxY) / 2
        let rect = MKMapRect(x: centerX - area.midX * perPixel, y: centerY - area.midY * perPixel, width: width, height: height)
        return (rect, perPixel, mapPoints)
    }
}

// MARK: - 色味

extension DigestLook {
    /// 色味をかける（1コマの絵に。大きさは変えない）
    nonisolated func apply(to image: CIImage) -> CIImage {
        // 大きさの決まらない絵には、大きさを使う色味をかけない
        if image.extent.isInfinite, [.digicam, .lightLeak, .dusty].contains(self) { return image }
        switch self {
        case .natural:
            return image
        case .film:
            // 黒を少し浮かせ、色を抑えて、ほんのり黄色く
            let curve = CIFilter.toneCurve()
            curve.inputImage = image
            curve.point0 = CGPoint(x: 0, y: 0.07)
            curve.point1 = CGPoint(x: 0.25, y: 0.25)
            curve.point2 = CGPoint(x: 0.5, y: 0.51)
            curve.point3 = CGPoint(x: 0.75, y: 0.76)
            curve.point4 = CGPoint(x: 1, y: 0.95)
            let colors = CIFilter.colorControls()
            colors.inputImage = curve.outputImage
            colors.saturation = 0.82
            colors.contrast = 0.97
            return Self.tint(colors.outputImage ?? image, red: 1.03, blue: 0.94)
        case .warm:
            let colors = CIFilter.colorControls()
            colors.inputImage = Self.tint(image, red: 1.07, blue: 0.9)
            colors.saturation = 1.08
            return colors.outputImage ?? image
        case .crisp:
            let vibrance = CIFilter.vibrance()
            vibrance.inputImage = image
            vibrance.amount = 0.35
            let colors = CIFilter.colorControls()
            colors.inputImage = vibrance.outputImage
            colors.contrast = 1.08
            colors.brightness = 0.01
            return Self.tint(colors.outputImage ?? image, red: 0.99, blue: 1.02)
        case .mono:
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = image
            return mono.outputImage ?? image
        case .digicam:
            return Self.digicam(image)
        case .retro:
            return Self.retro(image)
        case .lightLeak:
            return Self.lightLeak(image)
        case .dusty:
            return Self.dusty(image)
        case .cinema:
            return Self.cinema(image)
        }
    }

    /// 明るさを曲線で変える（x が元、y が変えたあと）
    nonisolated private static func curve(_ image: CIImage, _ y: [CGFloat]) -> CIImage {
        let curve = CIFilter.toneCurve()
        curve.inputImage = image
        curve.point0 = CGPoint(x: 0, y: y[0])
        curve.point1 = CGPoint(x: 0.25, y: y[1])
        curve.point2 = CGPoint(x: 0.5, y: y[2])
        curve.point3 = CGPoint(x: 0.75, y: y[3])
        curve.point4 = CGPoint(x: 1, y: y[4])
        return curve.outputImage ?? image
    }

    nonisolated private static func controls(_ image: CIImage, saturation: Float, contrast: Float = 1) -> CIImage {
        let colors = CIFilter.colorControls()
        colors.inputImage = image
        colors.saturation = saturation
        colors.contrast = contrast
        return colors.outputImage ?? image
    }

    /// 赤・緑・青の強さと、足す量
    nonisolated private static func channels(_ image: CIImage, r: CGFloat, g: CGFloat, b: CGFloat,
                                             bias: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)) -> CIImage {
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        matrix.rVector = CIVector(x: r, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: g, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: b, w: 0)
        matrix.biasVector = CIVector(x: bias.0, y: bias.1, z: bias.2, w: 0)
        return matrix.outputImage ?? image
    }

    nonisolated private static func vignette(_ image: CIImage, intensity: Float, radius: Float) -> CIImage {
        let vignette = CIFilter.vignette()
        vignette.inputImage = image
        vignette.intensity = intensity
        vignette.radius = radius
        return vignette.outputImage ?? image
    }

    /// レトロ：黄みがかって色あせ、明暗は強め、四隅を暗く
    nonisolated private static func retro(_ image: CIImage) -> CIImage {
        let extent = image.extent
        // 動画では明るく見えすぎたので、黒の持ち上げと中ほどを下げた（3.9）
        var result = curve(image, [0.06, 0.22, 0.49, 0.76, 0.93])
        result = controls(result, saturation: 0.8, contrast: 1.15)
        result = channels(result, r: 1.05, g: 0.99, b: 0.82, bias: (0.01, 0.005, 0))
        return vignette(result, intensity: 1.1, radius: 1.3).cropped(to: extent)
    }

    /// 光もれ：明るく色あせた写りに、左から赤とオレンジの光が差し、右の端に淡い虹
    nonisolated private static func lightLeak(_ image: CIImage) -> CIImage {
        let extent = image.extent
        let w = extent.width, h = extent.height
        // 動画では明るく見えすぎたので、全体の持ち上げを弱めた（3.9）
        var result = curve(image, [0.05, 0.26, 0.52, 0.78, 0.96])
        result = controls(result, saturation: 0.92)
        result = channels(result, r: 1.03, g: 1.0, b: 0.92, bias: (0.005, 0.01, 0.01))

        func glow(x: CGFloat, y: CGFloat, radius: CGFloat, _ color: CIColor) -> CIImage? {
            let gradient = CIFilter.radialGradient()
            gradient.center = CGPoint(x: extent.minX + x * w, y: extent.minY + y * h)
            gradient.radius0 = 0
            gradient.radius1 = Float(radius * max(w, h))
            gradient.color0 = color
            gradient.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            return gradient.outputImage?.cropped(to: extent)
        }
        let leaks = [glow(x: -0.05, y: 0.58, radius: 0.4, CIColor(red: 1, green: 0.22, blue: 0.08, alpha: 0.75)),
                     glow(x: 0.12, y: 0.4, radius: 0.2, CIColor(red: 1, green: 0.6, blue: 0.15, alpha: 0.45)),
                     glow(x: 0.5, y: -0.05, radius: 0.3, CIColor(red: 1, green: 0.85, blue: 0.4, alpha: 0.22)),
                     glow(x: 1.05, y: 0.75, radius: 0.18, CIColor(red: 0.5, green: 1, blue: 0.6, alpha: 0.3)),
                     glow(x: 1.05, y: 0.85, radius: 0.16, CIColor(red: 0.9, green: 0.4, blue: 1, alpha: 0.25))]
        for case let leak? in leaks {
            result = leak.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: result])
        }
        return result.cropped(to: extent)
    }

    /// ヴィンテージ：青緑に色あせた写りに、ほこりと細い糸くずのキズ
    nonisolated private static func dusty(_ image: CIImage) -> CIImage {
        let extent = image.extent
        // 動画では明るく見えすぎたので、黒の持ち上げと中ほどを下げた（3.9）
        var result = curve(image, [0.06, 0.23, 0.47, 0.72, 0.9])
        result = controls(result, saturation: 0.82, contrast: 1.06)
        result = channels(result, r: 0.93, g: 1.0, b: 1.03, bias: (0, 0.012, 0.02))
        result = vignette(result, intensity: 0.4, radius: 1.8)
        if let dust = dustImage(size: extent.size) {
            result = dust.transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY)).composited(over: result)
        }
        return result.cropped(to: extent)
    }

    /// シネマ：暗いところは青緑、明るいところはオレンジに寄せた、映画のような色（4.0）
    nonisolated private static func cinema(_ image: CIImage) -> CIImage {
        let extent = image.extent
        var base = curve(image, [0.03, 0.22, 0.5, 0.78, 0.97])
        base = controls(base, saturation: 0.9, contrast: 1.08)
        let teal = channels(base, r: 0.86, g: 1.0, b: 1.08, bias: (0, 0.01, 0.02))
        let orange = channels(base, r: 1.08, g: 1.0, b: 0.84)
        // 明るさで混ぜる（明るいところほどオレンジ）
        let mask = base.applyingFilter("CIPhotoEffectMono")
        let result = orange.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: teal, kCIInputMaskImageKey: mask])
        return vignette(result, intensity: 0.5, radius: 1.6).cropped(to: extent)
    }

    nonisolated private static let dustLock = NSLock()
    nonisolated(unsafe) private static var dustCache: (size: CGSize, image: CIImage)?

    /// ほこりとキズの絵（白い点と細い線。いつも同じ並びにするので、大きさごとに1回だけ描く）
    nonisolated private static func dustImage(size: CGSize) -> CIImage? {
        dustLock.lock()
        defer { dustLock.unlock() }
        if let cache = dustCache, cache.size == size { return cache.image }
        let width = Int(size.width), height = Int(size.height)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // いつも同じ並びになる乱数
        var seed: UInt64 = 0x5EED_D057
        func random() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(seed >> 11) / CGFloat(1 << 53)
        }
        let unit = min(size.width, size.height) / 1080
        // 点
        for _ in 0..<160 {
            let radius = (0.8 + random() * 2.4) * unit
            context.setFillColor(CGColor(gray: 1, alpha: 0.35 + random() * 0.5))
            context.fillEllipse(in: CGRect(x: random() * size.width, y: random() * size.height,
                                           width: radius * 2, height: radius * 2))
        }
        // 糸くず（短く曲がった線）
        context.setLineCap(.round)
        for _ in 0..<34 {
            let start = CGPoint(x: random() * size.width, y: random() * size.height)
            let length = (20 + random() * 70) * unit
            let angle = random() * .pi * 2
            let end = CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
            let bend = CGPoint(x: (start.x + end.x) / 2 + (random() - 0.5) * length,
                               y: (start.y + end.y) / 2 + (random() - 0.5) * length)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.35 + random() * 0.4))
            context.setLineWidth((1 + random() * 1.4) * unit)
            context.move(to: start)
            context.addQuadCurve(to: end, control: bend)
            context.strokePath()
        }
        // 縦の細い傷を数本
        for _ in 0..<3 {
            let x = random() * size.width
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.18 + random() * 0.15))
            context.setLineWidth(unit)
            context.move(to: CGPoint(x: x, y: random() * size.height * 0.3))
            context.addLine(to: CGPoint(x: x + (random() - 0.5) * 20 * unit, y: size.height * (0.6 + random() * 0.4)))
            context.strokePath()
        }
        guard let cg = context.makeImage() else { return nil }
        let image = CIImage(cgImage: cg)
        dustCache = (size, image)
        return image
    }

    /// 昔のデジカメ：画素の少ないやわらかな写りに、強すぎる輪郭、白く飛ぶ明るいところ、
    /// 派手で少し青い色、細かなざらつき、ほんのり暗い四隅
    nonisolated private static func digicam(_ image: CIImage) -> CIImage {
        let extent = image.extent
        // いったん小さくしてから戻す（続けて拡大・縮小すると1つにまとめられてしまうので、縮小は別の処理で）
        let down = CIFilter.lanczosScaleTransform()
        down.inputImage = image
        down.scale = 0.42
        down.aspectRatio = 1
        var result = (down.outputImage ?? image)
            .samplingLinear()
            .transformed(by: CGAffineTransform(scaleX: 1 / 0.42, y: 1 / 0.42))
            .clampedToExtent()
            .cropped(to: extent)

        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = result
        sharpen.radius = 2.5
        sharpen.intensity = 1.1
        result = sharpen.outputImage ?? result

        let colors = CIFilter.colorControls()
        colors.inputImage = result
        colors.saturation = 1.3
        colors.contrast = 1.1
        result = colors.outputImage ?? result

        // 少し青と緑に寄せる。動画では空が白く飛びすぎたので、明るくする量を抑えた（3.9）
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = result
        matrix.rVector = CIVector(x: 0.97, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: 1.0, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: 1.05, w: 0)
        matrix.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = matrix.outputImage
        result = clamp.outputImage ?? result

        // 細かなざらつき（灰色の点を薄く重ねる）
        let noise = CIFilter.randomGenerator().outputImage?
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0.025),
            ])
            .cropped(to: extent)
        if let noise { result = noise.composited(over: result) }

        let vignette = CIFilter.vignette()
        vignette.inputImage = result
        vignette.intensity = 0.45
        vignette.radius = 1.6
        return (vignette.outputImage ?? result).cropped(to: extent)
    }

    /// 赤と青の強さを変える（1 より大きいと強く）
    nonisolated private static func tint(_ image: CIImage, red: CGFloat, blue: CGFloat) -> CIImage {
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        matrix.rVector = CIVector(x: red, y: 0, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: blue, w: 0)
        return matrix.outputImage ?? image
    }
}

// MARK: - 音楽

/// ダイジェストに敷く曲。アプリに `DigestMusic_<名前>.m4a`（mp3・caf も可）として入れたものを使う。
///
/// 曲はアプリに入れて配る（ほかのアプリでの使用・配布が許された曲だけを入れること）。
/// 1曲も入っていなければ、音楽の選択は出さない
enum TripDigestMusic {
    struct Track: Identifiable, Hashable {
        var id: String { fileName }
        let fileName: String
        let name: String
        let url: URL
    }

    static let filePrefix = "DigestMusic_"

    static let tracks: [Track] = {
        ["m4a", "mp3", "caf"]
            .flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
            .filter { $0.lastPathComponent.hasPrefix(filePrefix) }
            .map { url in
                let base = url.deletingPathExtension().lastPathComponent
                let name = String(base.dropFirst(filePrefix.count))
                    .replacingOccurrences(of: "_", with: " ")
                    // 並び順のための先頭の番号（「01 」）は見せない
                    .replacingOccurrences(of: #"^\d+\s*"#, with: "", options: .regularExpression)
                return Track(fileName: url.lastPathComponent, name: name, url: url)
            }
            .sorted { $0.fileName < $1.fileName }
    }()

    /// 無料で使える曲の数（先頭から）。ほかの曲は Pro
    static let freeCount = 2

    static func isPro(_ track: Track) -> Bool {
        (tracks.firstIndex(of: track) ?? 0) >= freeCount
    }

    static func track(id: String?) -> Track? {
        guard let id else { return nil }
        return tracks.first { $0.id == id }
    }
}
