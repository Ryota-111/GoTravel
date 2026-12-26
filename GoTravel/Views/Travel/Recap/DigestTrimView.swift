import Foundation
import AVFoundation
import Photos
import SwiftUI

/// 1コマのトリミングと、動画のどこを使うかを決める画面（3.2）。
///
/// 枠は作る動画と同じ形。写真を指で動かして見せたいところを枠に入れ、2本指で広げると大きくできる。
/// 動画は下の帯で、使う範囲を選ぶ（3.9。ご要望から、始まりだけでなく終わりも選べるようにした）。
/// 両はしのつまみで始まりと終わりを、真ん中を動かすと長さはそのままで位置を変えられる。
/// 枠の中には、動かしているつまみの時点の絵を出す
struct DigestTrimView: View {
    let clip: TripDigest.Clip
    let asset: PHAsset?
    let look: DigestLook
    let onDone: (DigestClipEdit) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var edit: DigestClipEdit
    /// 指を置いたときの位置と倍率（動かした分を足す元）
    @State private var dragStart: DigestClipEdit?
    @State private var pinchStart: Double?
    /// 枠に出す絵（色味と明るさなどをかけたもの）
    @State private var source: UIImage?
    /// 読んだままの絵（上を上にしただけ）。明るさなどを動かすたびに、ここから作り直す
    @State private var raw: UIImage?
    /// 上の切り替え：トリミングか、明るさ・色か（4.4）
    @State private var mode: Mode = .crop
    enum Mode: Hashable { case crop, adjust }
    @State private var video: AVAsset?
    /// 動画の使う範囲（帯の値）
    @State private var start: Double = 0
    @State private var length: Double = 0
    /// 帯を動かしはじめたときの範囲（動かした分を足す元）
    @State private var rangeBase: (start: Double, length: Double)?
    /// 枠に出す絵の時点（動かしているつまみの位置）
    @State private var previewTime: Double = 0
    /// 帯の中に並べる、動画の小さな絵（写真アプリと同じように、どのあたりか分かるように）
    @State private var filmstrip: [UIImage] = []
    private static let filmstripCount = 10

    init(clip: TripDigest.Clip, asset: PHAsset?, edit: DigestClipEdit, look: DigestLook,
         onDone: @escaping (DigestClipEdit) -> Void) {
        self.clip = clip
        self.asset = asset
        self.look = look
        self.onDone = onDone
        _edit = State(initialValue: edit)
    }

    private var isVideo: Bool { asset?.mediaType == .video }
    private var duration: Double { asset?.duration ?? 0 }
    private var clipSeconds: Double { TripDigest.clipSeconds }
    /// 決めていないときの長さ（1コマの秒数。短い動画は全部）
    private var defaultLength: Double { min(clipSeconds, duration) }
    private var minLength: Double { min(DigestClipEdit.videoLengthRange.lowerBound, duration) }
    private var maxLength: Double { min(DigestClipEdit.videoLengthRange.upperBound, duration) }
    /// 範囲を選べる動画か（とても短い動画は全部使う）
    private var showsRange: Bool { isVideo && duration > DigestClipEdit.videoLengthRange.lowerBound + 0.1 }

    var body: some View {
        VStack(spacing: 18) {
            Picker("編集", selection: $mode) {
                Text("トリミング").tag(Mode.crop)
                Text("明るさ・色").tag(Mode.adjust)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24)
            if mode == .crop {
                Text(isVideo ? String(localized: "指で動かして見せたいところを枠に入れ、2本指で大きさを変えられます。「全体」で端まで入ります。下の帯で、動画のどこからどこまで使うかを選べます。向きは「回転」で変えられます。")
                     : String(localized: "指で動かして見せたいところを枠に入れ、2本指で大きさを変えられます。「全体」を押すと端まで入り、余ったところは黒くなります。向きは「回転」で変えられます。"))
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.65))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            cropFrame
                .padding(.horizontal, 28)
                .frame(maxHeight: .infinity)
            if mode == .adjust {
                adjustPanel
                    .padding(.horizontal, 24)
            } else if showsRange {
                rangeBar
                    .padding(.horizontal, 24)
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        // 背景は黒なので、端末が明るい表示でも暗い表示の見た目にする（4.4）。
        // しないと、上の切り替えの文字と題名が黒のままで、黒い背景に溶けて読めなかった（ご報告から）
        .environment(\.colorScheme, .dark)
        .navigationTitle("編集")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.black, for: .navigationBar, .bottomBar)
        .toolbarBackground(.visible, for: .navigationBar, .bottomBar)
        .toolbarColorScheme(.dark, for: .navigationBar, .bottomBar)
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                Button("元に戻す") {
                    withAnimation(.easeOut(duration: 0.2)) {
                        // 並べ替えた位置は残す（ここで戻すのは見え方だけ）
                        var reset = DigestClipEdit()
                        reset.sortTime = edit.sortTime
                        if mode == .adjust {
                            // 明るさ・色の画面では、明るさなどだけを戻す
                            reset = edit.resettingAdjustments()
                        }
                        edit = reset
                        let range = reset.videoRange(duration: duration, length: clipSeconds)
                        start = range.start
                        length = range.length
                        previewTime = start
                    }
                }
                .disabled(mode == .adjust ? edit.isUnadjusted : edit.isUntrimmed)
            }
            ToolbarItem(placement: .bottomBar) {
                // 端まで全部入れる・画面いっぱいに広げる（4.5。ご要望から）
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { toggleWhole() }
                } label: {
                    // 説明文で「全体」と呼んでいるので、アイコンではなく文字で出す
                    Text(showsWhole ? String(localized: "いっぱい") : String(localized: "全体"))
                }
                .disabled(!canShowWhole || mode == .adjust)
                .accessibilityLabel(showsWhole ? String(localized: "いっぱいに広げる") : String(localized: "全体を入れる"))
            }
            ToolbarItem(placement: .bottomBar) {
                // 横に撮った写真が縦に入っているときなどに（3.9.1。ご要望から）
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { rotate() }
                } label: {
                    Label("回転", systemImage: "rotate.right")
                }
                .disabled(source == nil)
                .accessibilityLabel("右に90度回す")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("決める") {
                    onDone(edit)
                    dismiss()
                }
                .fontWeight(.semibold)
            }
        }
        .task { await load() }
        .task(id: previewTime) { await showFrame(at: previewTime) }
        .task(id: PreviewKey(image: raw, brightness: edit.brightness, contrast: edit.contrast,
                             saturation: edit.saturation)) {
            if let raw { source = styled(raw) }
        }
    }

    /// 枠の絵を作り直すきっかけ（読んだ絵か、明るさなどが変わったとき）
    private struct PreviewKey: Equatable {
        let image: UIImage?
        let brightness: Double?, contrast: Double?, saturation: Double?
        static func == (a: Self, b: Self) -> Bool {
            a.image === b.image && a.brightness == b.brightness && a.contrast == b.contrast && a.saturation == b.saturation
        }
    }

    // MARK: 明るさ・色（4.4）

    private var adjustPanel: some View {
        VStack(spacing: 14) {
            adjustRow(String(localized: "明るさ"), systemImage: "sun.max", value: $edit.brightness)
            adjustRow(String(localized: "コントラスト"), systemImage: "circle.lefthalf.filled", value: $edit.contrast)
            adjustRow(String(localized: "あざやかさ"), systemImage: "drop", value: $edit.saturation)
            Text("フィルム・シネマなどの色味は、動画を作る画面の「色味」で全体にかけられます")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// つまみ1本。真ん中が「そのまま」。名前を2回タップすると戻る
    private func adjustRow(_ title: String, systemImage: String, value: Binding<Double?>) -> some View {
        let current = value.wrappedValue ?? 0
        return VStack(spacing: 4) {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.footnote.weight(.semibold))
                Spacer()
                Text(Self.adjustText(current))
                    .font(.footnote.monospacedDigit())
                    .foregroundColor(.white.opacity(abs(current) < 0.005 ? 0.5 : 1))
            }
            .foregroundColor(.white)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { value.wrappedValue = nil }
            Slider(value: Binding(get: { current },
                                  set: { value.wrappedValue = abs($0) < 0.02 ? nil : $0 }),
                   in: -1...1)
                .tint(.white)
                .accessibilityLabel(title)
                .accessibilityValue(Self.adjustText(current))
        }
    }

    /// 「+20」「0」「-35」
    static func adjustText(_ value: Double) -> String {
        let n = Int((value * 100).rounded())
        return n > 0 ? "+\(n)" : "\(n)"
    }

    // MARK: 枠

    /// 枠に出す絵（回したもの）
    private var shown: UIImage? { source.map { Self.rotated($0, turns: edit.turns) } }

    /// 絵を右回りに turns 回、90° ずつ回して見せる（絵の中身は作り直さず、向きだけ変える）
    static func rotated(_ image: UIImage, turns: Int) -> UIImage {
        guard turns != 0, let cg = image.cgImage, image.imageOrientation == .up else { return image }
        let orientations: [UIImage.Orientation] = [.up, .right, .down, .left]
        return UIImage(cgImage: cg, scale: image.scale, orientation: orientations[turns])
    }

    /// 90° 右に回す。回すと縦横が変わるので、見せる位置は真ん中に戻し、枠に収まるようにする
    private func rotate() {
        let next = edit.rotatedRight()
        guard let source else { edit = next; return }
        let canvas = TripDigestComposer.renderSize
        // 全体を入れていたら、回したあとも全体を入れる（回すと、全体が入る倍率も変わる）
        if edit.zoom < 0.9999, edit.showsWhole(of: edit.rotatedSize(source.size), in: canvas) {
            edit = next.fittingWhole(of: next.rotatedSize(source.size), in: canvas)
        } else {
            edit = next.clamped(source: next.rotatedSize(source.size), canvas: canvas)
        }
    }

    /// 写真の縦横の比が画面と違い、端まで入れると余りができるか
    private var canShowWhole: Bool {
        guard let source else { return false }
        return DigestClipEdit.minZoom(of: edit.rotatedSize(source.size), in: TripDigestComposer.renderSize) < 0.999
    }

    private var showsWhole: Bool {
        guard let source, canShowWhole else { return false }
        return edit.showsWhole(of: edit.rotatedSize(source.size), in: TripDigestComposer.renderSize)
    }

    private func toggleWhole() {
        guard let source else { return }
        if showsWhole {
            edit.zoom = 1
        } else {
            edit = edit.fittingWhole(of: edit.rotatedSize(source.size), in: TripDigestComposer.renderSize)
        }
    }

    private var cropFrame: some View {
        // 余ったところは、動画と同じ黒で見せる
        Color(white: source == nil ? 0.12 : 0)
            .aspectRatio(TripDigestComposer.aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    if let source = shown {
                        let canvas = geo.size
                        let size = DigestClipEdit.filledSize(of: source.size, in: canvas, zoom: edit.zoom)
                        let origin = DigestClipEdit.origin(of: source.size, in: canvas, zoom: edit.zoom,
                                                           focus: CGPoint(x: edit.focusX, y: edit.focusY))
                        Image(uiImage: source)
                            .resizable()
                            .frame(width: size.width, height: size.height)
                            .position(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
                            // 縮めて余った黒いところでも、指で動かせるように
                            .contentShape(Rectangle())
                            .gesture(drag(canvas: canvas, source: source.size)
                                .simultaneously(with: pinch(canvas: canvas, source: source.size)))
                    } else {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .overlay { thirds.allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.8), lineWidth: 1.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 動かしている間だけ出す、3分割の線
    private var thirds: some View {
        GeometryReader { geo in
            Path { path in
                for i in 1...2 {
                    let x = geo.size.width * CGFloat(i) / 3, y = geo.size.height * CGFloat(i) / 3
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: geo.size.height))
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
            }
            .stroke(.white.opacity(0.45), lineWidth: 0.7)
        }
        .opacity(dragStart != nil || pinchStart != nil ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: dragStart != nil || pinchStart != nil)
    }

    private func drag(canvas: CGSize, source: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let base = dragStart ?? edit
                if dragStart == nil { dragStart = edit }
                let size = DigestClipEdit.filledSize(of: source, in: canvas, zoom: base.zoom)
                var next = edit
                // 指を右へ動かすと、写真の左のほうが見えてくる
                next.focusX = base.focusX - value.translation.width / size.width
                next.focusY = base.focusY - value.translation.height / size.height
                edit = next.clamped(source: source, canvas: canvas)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func pinch(canvas: CGSize, source: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let base = pinchStart ?? edit.zoom
                if pinchStart == nil { pinchStart = edit.zoom }
                var next = edit
                next.zoom = base * value.magnification
                edit = next.clamped(source: source, canvas: canvas)
            }
            .onEnded { _ in pinchStart = nil }
    }

    // MARK: 動画の使う範囲

    private var rangeBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text("使う範囲")
                    .font(.footnote.weight(.semibold))
                Spacer()
                Text("\(Self.timeText(start)) 〜 \(Self.timeText(start + length))（\(String(format: "%.1f", length))秒）")
                    .font(.footnote.monospacedDigit())
            }
            .foregroundColor(.white)
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let x0 = width * start / max(duration, 0.01)
                let x1 = width * (start + length) / max(duration, 0.01)
                ZStack(alignment: .leading) {
                    filmstripView
                        .frame(width: width, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    // 使わないところは暗くする
                    Rectangle()
                        .fill(.black.opacity(0.6))
                        .frame(width: max(x0, 0), height: 44)
                    Rectangle()
                        .fill(.black.opacity(0.6))
                        .frame(width: max(width - x1, 0), height: 44)
                        .offset(x: x1)
                    // 使う範囲。真ん中を動かすと、長さはそのままで位置が変わる
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(.white, lineWidth: 3)
                        .frame(width: max(x1 - x0, 4), height: 44)
                        .contentShape(Rectangle())
                        .offset(x: x0)
                        .gesture(rangeDrag(width: width, part: .middle))
                    handle(at: x0, part: .start, width: width)
                    handle(at: x1, part: .end, width: width)
                }
            }
            .frame(height: 44)
            HStack {
                Text(Self.timeText(0))
                Spacer()
                Text("動画の長さ \(Self.timeText(duration))")
            }
            .font(.caption2.monospacedDigit())
            .foregroundColor(.white.opacity(0.55))
        }
    }

    /// 帯の中の小さな絵。読めるまでは薄い灰色
    private var filmstripView: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(filmstrip.indices, id: \.self) { index in
                    Image(uiImage: filmstrip[index])
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width / CGFloat(max(filmstrip.count, 1)), height: geo.size.height)
                        .clipped()
                }
            }
        }
        .background(Color.white.opacity(0.14))
        .accessibilityHidden(true)
    }

    private enum RangePart { case start, end, middle }

    /// 始まり・終わりのつまみ（指で押さえやすいよう、見た目より広く反応する）
    private func handle(at x: CGFloat, part: RangePart, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(.white)
            .frame(width: 12, height: 44)
            .overlay(Image(systemName: part == .start ? "chevron.compact.left" : "chevron.compact.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.black.opacity(0.6)))
            .frame(width: 36, height: 44)
            .contentShape(Rectangle())
            .offset(x: x - 18)
            .gesture(rangeDrag(width: width, part: part))
            .accessibilityElement()
            .accessibilityLabel(part == .start ? String(localized: "使いはじめ") : String(localized: "使い終わり"))
            .accessibilityValue(Self.timeText(part == .start ? start : start + length))
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.5 : -0.5
                rangeBase = (start, length)
                moveRange(part: part, by: step)
                rangeBase = nil
            }
    }

    private func rangeDrag(width: CGFloat, part: RangePart) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if rangeBase == nil { rangeBase = (start, length) }
                moveRange(part: part, by: Double(value.translation.width / width) * duration)
            }
            .onEnded { _ in rangeBase = nil }
    }

    /// 帯を動かした分（秒）だけ、始まり・終わり・全体を動かす。長さは 0.5〜10秒、動画の外には出さない
    private func moveRange(part: RangePart, by delta: Double) {
        guard let base = rangeBase else { return }
        let end = base.start + base.length
        switch part {
        case .start:
            let newStart = min(max(base.start + delta, max(0, end - maxLength)), end - minLength)
            start = newStart
            length = end - newStart
            previewTime = start
        case .end:
            let newEnd = min(max(end + delta, base.start + minLength), min(duration, base.start + maxLength))
            start = base.start
            length = newEnd - base.start
            previewTime = max(start, newEnd - 0.05)
        case .middle:
            start = min(max(base.start + delta, 0), max(0, duration - base.length))
            length = base.length
            previewTime = start
        }
        edit.videoStart = start
        // 1コマの秒数と同じ長さなら覚えない（あとで1コマの秒数を変えたときに合わせて変わるように）
        edit.videoLength = abs(length - defaultLength) < 0.05 ? nil : length
    }

    /// 「0:03.5」
    static func timeText(_ seconds: Double) -> String {
        let tenths = Int((max(seconds, 0) * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
    }

    // MARK: 読む

    private func load() async {
        guard let asset else { return }
        if asset.mediaType == .video {
            let range = edit.videoRange(duration: duration, length: clipSeconds)
            start = range.start
            length = range.length
            previewTime = start
            video = await withCheckedContinuation { continuation in
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .mediumQualityFormat
                PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                    continuation.resume(returning: avAsset)
                }
            }
            await showFrame(at: previewTime)
            await loadFilmstrip()
        } else {
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            let image: UIImage? = await withCheckedContinuation { continuation in
                PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 1600, height: 1600),
                                                      contentMode: .aspectFit, options: options) { image, _ in
                    continuation.resume(returning: image)
                }
            }
            if let image { raw = Self.upright(image) }
        }
    }

    /// 帯の中の小さな絵を、動画の頭から終わりまで等しい間隔で読む
    private func loadFilmstrip() async {
        guard let video, duration > 0 else { return }
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var images: [UIImage] = []
        for index in 0..<Self.filmstripCount {
            let seconds = duration * (Double(index) + 0.5) / Double(Self.filmstripCount)
            guard !Task.isCancelled,
                  let frame = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
            else { continue }
            images.append(UIImage(cgImage: frame))
        }
        filmstrip = images
    }

    /// 動画の、その時点の絵を枠に出す（つまみを動かしている間も追いかける）
    private func showFrame(at seconds: Double) async {
        guard let video else { return }
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1200, height: 1200)
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        guard let frame = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image,
              !Task.isCancelled else { return }
        raw = UIImage(cgImage: frame)
    }

    /// 向きを持つ絵（上が上でないもの）を、上が上の絵に描き直す
    static func upright(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private static let previewContext = CIContext(options: [.cacheIntermediates: false])

    /// 明るさなどと、選んでいる色味をかけて見せる（作る動画と同じ順に）
    private func styled(_ image: UIImage) -> UIImage {
        guard look != .natural || !edit.isUnadjusted, let cg = image.cgImage else { return image }
        let input = CIImage(cgImage: cg)
        let output = look.apply(to: edit.adjusted(TripDigestComposer.standardRange(input))).cropped(to: input.extent)
        guard let result = Self.previewContext.createCGImage(output, from: input.extent) else { return image }
        return UIImage(cgImage: result, scale: image.scale, orientation: .up)
    }
}
