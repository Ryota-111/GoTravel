import Foundation
import AVFoundation
import Combine
import Photos
import SwiftUI

/// 旅のダイジェストの仕上げの設定（3.2）。端末に覚えておき、次に作るときも同じにする
struct DigestFinish {
    static let openingKey = "tripDigestOpening"
    static let mapKey = "tripDigestMap"
    static let musicKey = "tripDigestMusic"
    static let keepsSoundKey = "tripDigestKeepSound"
    /// 音楽を敷かないときの値
    static let noMusic = "none"

    var opening = true
    var map = true
    var music: TripDigestMusic.Track?
    var keepsSound = true

    /// 今の設定。決めていなければ、題名と地図のカードは入れ、曲は1曲目を敷く
    static var current: DigestFinish {
        let defaults = UserDefaults.standard
        func bool(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
        let musicID = defaults.string(forKey: musicKey) ?? TripDigestMusic.tracks.first?.id
        return DigestFinish(opening: bool(openingKey), map: bool(mapKey),
                            music: TripDigestMusic.track(id: musicID), keepsSound: bool(keepsSoundKey))
    }

    /// 今の設定のうち、Pro の機能の名前（「「フィルム」の色味」など）。無ければ空
    static var proFeatures: [String] {
        var names: [String] = []
        let look = DigestLook.current
        if look.isPro { names.append(String(localized: "「\(look.name)」の色味")) }
        let shape = DigestShape.current
        if shape.isPro { names.append(String(localized: "\(shape.name)の形")) }
        if let track = current.music, TripDigestMusic.isPro(track) { names.append(String(localized: "「\(track.name)」の曲")) }
        let font = DigestFont.current
        if font.isPro { names.append(String(localized: "「\(font.name)」の書体")) }
        return names
    }

    /// Pro の機能を、無料のもの（そのまま・縦長・無料の1曲目）に戻す
    static func dropPro() {
        let defaults = UserDefaults.standard
        if DigestLook.current.isPro { defaults.set(DigestLook.natural.rawValue, forKey: DigestLook.storageKey) }
        if DigestShape.current.isPro { defaults.set(DigestShape.vertical.rawValue, forKey: DigestShape.storageKey) }
        if DigestFont.current.isPro { defaults.set(DigestFont.standard.rawValue, forKey: DigestFont.storageKey) }
        if let track = current.music, TripDigestMusic.isPro(track) {
            defaults.set(TripDigestMusic.tracks.first?.id ?? noMusic, forKey: musicKey)
        }
    }

    /// 題名のカードに出す文字（旅行名・日付・行き先）
    static func opening(plan: TravelPlan, scope: TripDigest.Scope) -> TripDigestComposer.Opening {
        let destination = plan.destination.trimmingCharacters(in: .whitespacesAndNewlines)
        return TripDigestComposer.Opening(title: plan.title, subtitle: DigestMaker.subtitle(plan: plan, scope: scope),
                                          destination: destination.isEmpty ? nil : destination)
    }

    /// 地図のカードの文字。小さい1行（「Day 2」）と大きい文字（行き先。旅行全体は旅行名）
    static func mapLabel(plan: TravelPlan, scope: TripDigest.Scope) -> (caption: String, headline: String) {
        let destination = plan.destination.trimmingCharacters(in: .whitespacesAndNewlines)
        switch scope {
        case .day(let n):
            return ("Day \(n)", destination.isEmpty ? plan.title : destination)
        case .trip:
            let days = max(plan.dayCount, 1)
            return (days > 1 ? "Day 1〜\(days)" : "Day 1", plan.title)
        }
    }
}

/// 仕上げの設定を選ぶ欄（動画を作る画面の下。種類ごとのタブで出し分ける）。
/// 見本は動画と同じ部品で描く
struct DigestFinishOptions: View {
    let plan: TravelPlan
    let scope: TripDigest.Scope
    /// 題名のカードの背景にする1コマ目
    let sample: TripDigest.Clip?
    let assets: [String: PHAsset]
    /// 地図のカードの文字も、選んでいる位置に出す
    let textPosition: TripDigestComposer.TextPosition
    /// どの設定を出すか（3.9。色味・文字・仕上げ・音楽に分けた）
    var part: DigestEditTab = .finish
    @AppStorage("tripDigestTextPosition") private var textPositionValue = TripDigestComposer.TextPosition.bottomLeft.rawValue
    @AppStorage(TripDigestComposer.TextPosition.showsTimeKey) private var showsTime = true

    @AppStorage(DigestFinish.openingKey) private var opening = true
    @AppStorage(DigestFinish.mapKey) private var map = true
    @AppStorage(DigestFinish.musicKey) private var music = TripDigestMusic.tracks.first?.id ?? DigestFinish.noMusic
    @AppStorage(DigestFinish.keepsSoundKey) private var keepsSound = true
    @AppStorage(DigestLook.storageKey) private var look = DigestLook.natural.rawValue
    @AppStorage(DigestShape.storageKey) private var shape = DigestShape.vertical.rawValue
    @AppStorage(DigestPace.storageKey) private var pace = DigestPace.standard
    /// 文字の書体（3.5。Pro）
    @AppStorage(DigestFont.storageKey) private var font = DigestFont.standard.rawValue

    @ObservedObject private var proStore = ProStore.shared
    @StateObject private var player = DigestMusicPreview()
    @State private var openingText: UIImage?
    @State private var mapPreview: UIImage?
    /// 地図を読めなかった（電波が無いなど）
    @State private var mapFailed = false
    /// 色味の見本（色味ごと。1枚目の写真に、動画と同じ部品でかけたもの）
    @State private var lookSamples: [DigestLook: UIImage] = [:]

    private var stops: [TripDigest.MapStop] { TripDigest.mapStops(plan: plan, scope: scope) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch part {
            case .look: lookSection
            case .text: textSection
            case .finish: finishSection
            case .photos: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(plan.title)|\(plan.destination)|\(scope.id)|\(shape)|\(font)") { renderOpeningText() }
        .task(id: "\(scope.id)|\(textPosition.rawValue)|\(proStore.isPurchased)|\(stops.count)|\(shape)|\(font)") { await renderMap() }
        .task(id: "\(sample?.sourceId ?? "")|\(shape)") { await renderLooks() }
        .onDisappear { player.stop() }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: 色味

    private var lookSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(String(localized: "色味"))
            lookRow
            note(String(localized: "全部のコマを同じ色味にそろえます。「デジカメ」を選ぶと、文字は「カメラの日付」になります（「文字」で変えられます）。"))
        }
    }

    // MARK: 文字

    private var textSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            DigestTextPositionPicker(selection: $textPositionValue, sample: sample, assets: assets)
            switch TripDigestComposer.TextPosition(rawValue: textPositionValue) ?? .bottomLeft {
            case .cameraDate: note(String(localized: "昔のカメラのように、右下に撮った日付と時刻をオレンジで写し込みます。場所の名前は出ません。"))
            case .hidden: note(String(localized: "日付も場所の名前も、入れた文字も出しません。写真だけを流します。時刻だけ消したいときは、左下・真ん中・右上を選んで「時刻を出す」を切ってください。"))
            default:
                // 時刻だけ消して、場所の名前や入れた文字は残す（3.9.1。ご要望から）
                Toggle(isOn: $showsTime) {
                    Text("時刻を出す")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(.accentColor)
                note(showsTime ? String(localized: "その日の何日目と時刻、近くの予定の場所の名前を出します。写真を押すと、場所の名前を好きな文字に変えられます（Pro）。")
                     : String(localized: "場所の名前だけを出します（何日目と時刻は出しません）。写真を押すと、場所の名前を好きな文字に変えられます（Pro）。"))
            }
            // 文字の書体（3.5。Pro）。その書体で書いた「旅」と名前を並べる
            choiceRow(String(localized: "書体")) {
                ForEach(DigestFont.allCases) { candidate in
                    chip(selected: font == candidate.rawValue,
                         accessibility: String(localized: "文字の書体：\(candidate.name)") + (candidate.isPro && !proStore.isPurchased ? String(localized: "（Pro）") : "")) {
                        font = candidate.rawValue
                    } label: {
                        HStack(spacing: 5) {
                            Text("Aa 旅")
                                .font(Font(candidate.font(ofSize: 15, weight: .bold)))
                            Text(candidate.name)
                            if candidate.isPro && !proStore.isPurchased {
                                ProBadge(onAccent: font == candidate.rawValue)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 仕上げ

    private var finishSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(String(localized: "最初と最後のカード"))
            HStack(alignment: .top, spacing: 14) {
                tile(name: String(localized: "題名"), isOn: $opening) {
                    ZStack {
                        AssetImage(asset: sample.flatMap { assets[$0.sourceId] }, target: CGSize(width: 300, height: 540))
                            .blur(radius: 6)
                        Color.black.opacity(0.42)
                        if let openingText {
                            Image(uiImage: openingText).resizable()
                        }
                    }
                }
                if !stops.isEmpty {
                    tile(name: String(localized: "行程の地図"), isOn: $map) {
                        ZStack {
                            Color(white: 0.12)
                            if let mapPreview {
                                Image(uiImage: mapPreview).resizable()
                            } else if mapFailed {
                                VStack(spacing: 4) {
                                    Image(systemName: "wifi.slash")
                                    Text("地図を読めません")
                                }
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.7))
                            } else {
                                ProgressView().tint(.white)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            heading(String(localized: "形と長さ"))
                .padding(.top, 6)
            choiceRow(String(localized: "形")) {
                ForEach(DigestShape.allCases) { candidate in
                    chip(selected: shape == candidate.rawValue, accessibility: String(localized: "画面の形：\(candidate.name)")) {
                        shape = candidate.rawValue
                    } label: {
                        HStack(spacing: 5) {
                            // 形そのものを小さな枠で見せる
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .stroke(lineWidth: 1.5)
                                .frame(width: 14 * min(1, candidate.size.width / candidate.size.height),
                                       height: 14 * min(1, candidate.size.height / candidate.size.width))
                            Text(candidate.name)
                            if candidate.isPro && !proStore.isPurchased {
                                ProBadge(onAccent: shape == candidate.rawValue)
                            }
                        }
                    }
                }
            }
            choiceRow(String(localized: "1コマ")) {
                ForEach(DigestPace.choices, id: \.self) { seconds in
                    chip(selected: pace == seconds, accessibility: String(localized: "1コマの長さ：\(DigestPace.text(seconds))")) {
                        pace = seconds
                    } label: {
                        Text(DigestPace.text(seconds))
                    }
                }
            }
            heading(String(localized: "音"))
                .padding(.top, 6)
            // 曲がアプリに入っていれば曲も選ぶ。入っていなければ、動画の音を入れるかだけ（3.9。「音楽」のタブはやめた）
            if TripDigestMusic.tracks.isEmpty {
                Toggle(isOn: $keepsSound) {
                    Label("動画の音を入れる", systemImage: keepsSound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.subheadline)
                }
                note(String(localized: "動画のコマで録れた音を、そのまま入れるかを選べます。写真のコマは音なしです。"))
            } else {
                soundRow
                note(String(localized: "曲を押すと少し流れます。右のスピーカーで、動画のコマの音を残すか消すかを選べます。"))
            }
        }
    }


    /// 見本の絵を押して、入れる・入れないを切り替える（「文字の位置」と同じ大きさと選び方）
    private func tile<Content: View>(name: String, isOn: Binding<Bool>, @ViewBuilder content: () -> Content) -> some View {
        let selected = isOn.wrappedValue
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { isOn.wrappedValue.toggle() }
        } label: {
            VStack(spacing: 5) {
                Color.clear
                    .aspectRatio(TripDigestComposer.aspectRatio, contentMode: .fit)
                    .frame(maxWidth: 130, maxHeight: 231)
                    .overlay { content() }
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .opacity(selected ? 1 : 0.35)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 3 : 1)
                    )
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, selected ? Color.accentColor : Color.black.opacity(0.25))
                            .padding(6)
                    }
                    .shadow(color: .black.opacity(selected ? 0.15 : 0.05), radius: 4, y: 2)
                Text(selected ? name : String(localized: "\(name)なし"))
                    .font(.caption2.weight(selected ? .bold : .regular))
                    .foregroundColor(selected ? .accentColor : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name)のカード")
        .accessibilityValue(selected ? String(localized: "入れる") : String(localized: "入れない"))
    }

    /// 曲を選ぶ丸いボタン（押すと少し流れる）と、動画の音を残すかのスピーカー
    private var soundRow: some View {
        HStack(spacing: 10) {
            if TripDigestMusic.tracks.isEmpty {
                Text("動画の音")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            } else {
                Image(systemName: "music.note")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        musicChip(id: DigestFinish.noMusic, name: String(localized: "なし"))
                        ForEach(TripDigestMusic.tracks) { track in
                            musicChip(id: track.id, name: track.name, track: track)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { keepsSound.toggle() }
            } label: {
                Image(systemName: keepsSound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(keepsSound ? .accentColor : .secondary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(keepsSound ? Color.accentColor.opacity(0.15) : Color(.tertiarySystemFill)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("動画の音")
            .accessibilityValue(keepsSound ? String(localized: "残す") : String(localized: "消す"))
        }
    }

    /// 色味：1枚目の写真に色味をかけた見本を横に並べ、押して選ぶ
    /// 色味の見本を、横に送らず全部並べる（下が空いているので、3.9 で折り返して並べるようにした）
    private var lookRow: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 62, maximum: 90), spacing: 10)], spacing: 12) {
                ForEach(DigestLook.allCases) { candidate in
                    let selected = look == candidate.rawValue
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            look = candidate.rawValue
                            // デジカメらしく、日付の写し込みにする（文字の出し方は「文字」で変えられる）
                            if candidate == .digicam {
                                textPositionValue = TripDigestComposer.TextPosition.cameraDate.rawValue
                            }
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Color(.tertiarySystemFill)
                                .aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    if let image = lookSamples[candidate] {
                                        Image(uiImage: image).resizable().scaledToFill()
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selected ? Color.accentColor : Color.primary.opacity(0.1),
                                                lineWidth: selected ? 3 : 1)
                                )
                                .overlay(alignment: .topTrailing) {
                                    if candidate.isPro && !proStore.isPurchased { ProBadge().padding(4) }
                                }
                            Text(candidate.name)
                                .font(.caption2.weight(selected ? .bold : .regular))
                                .foregroundColor(selected ? .accentColor : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("色味：\(candidate.name)\(candidate.isPro && !proStore.isPurchased ? "（Pro）" : "")")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
        }
        .padding(.vertical, 2)
    }

    /// 左に小さな見出し、右に丸いボタンを並べる行（形・1コマの秒数）
    private func choiceRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .frame(width: 34, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { content() }
                    .padding(.vertical, 2)
            }
        }
    }

    private func chip<Label: View>(selected: Bool, accessibility: String, action: @escaping () -> Void,
                                   @ViewBuilder label: () -> Label) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { action() }
        } label: {
            label()
                .font(.footnote.weight(selected ? .semibold : .regular))
                .foregroundColor(selected ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(selected ? Color.accentColor : Color(.tertiarySystemFill)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func musicChip(id: String, name: String, track: TripDigestMusic.Track? = nil) -> some View {
        let selected = music == id
        let playing = player.playingID == id
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { music = id }
            if let track, !playing { player.play(track) } else { player.stop() }
        } label: {
            HStack(spacing: 4) {
                if track != nil && selected {
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 9, weight: .bold))
                }
                Text(name)
                if let track, TripDigestMusic.isPro(track), !proStore.isPurchased {
                    ProBadge(onAccent: selected)
                }
            }
            .font(.footnote.weight(selected ? .semibold : .regular))
            .foregroundColor(selected ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(selected ? Color.accentColor : Color(.tertiarySystemFill)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("音楽：\(name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 題名のカードの文字を、動画と同じ部品で描く（背景はその場でぼかす）
    private func renderOpeningText() {
        guard let text = TripDigestComposer.openingTextImage(DigestFinish.opening(plan: plan, scope: scope)),
              let cg = CIContext().createCGImage(text, from: CGRect(origin: .zero, size: TripDigestComposer.renderSize))
        else { return }
        openingText = UIImage(cgImage: cg).downscaled(maxPixel: 720)
    }

    /// 色味の見本を描く。1枚目の写真を小さく読み、動画と同じ部品で色味をかける
    private func renderLooks() async {
        guard let asset = sample.flatMap({ assets[$0.sourceId] }) else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .fast
        let image: UIImage? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 180, height: 180),
                                                  contentMode: .aspectFill, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
        guard let cg = image?.cgImage else { return }
        let input = CIImage(cgImage: cg)
        let context = CIContext()
        var result: [DigestLook: UIImage] = [:]
        for candidate in DigestLook.allCases {
            if let output = context.createCGImage(candidate.apply(to: input), from: input.extent) {
                result[candidate] = UIImage(cgImage: output)
            }
        }
        lookSamples = result
    }

    /// 地図のカードの最後のコマ（経路を引き終えたところ）を、動画と同じ部品で描く
    private func renderMap() async {
        guard !stops.isEmpty else { return }
        mapFailed = false
        let label = DigestFinish.mapLabel(plan: plan, scope: scope)
        guard let card = await TripDigestComposer.mapCard(stops: stops, caption: label.caption, headline: label.headline,
                                                          position: textPosition, watermark: !proStore.isPurchased),
              let frame = card.frame(at: TripDigestComposer.MapCard.seconds),
              let cg = CIContext().createCGImage(frame, from: CGRect(origin: .zero, size: TripDigestComposer.renderSize))
        else {
            mapFailed = true
            return
        }
        mapPreview = UIImage(cgImage: cg).downscaled(maxPixel: 720)
    }
}

/// 曲を選んだときに、はじめの10秒ほどを試しに流す
@MainActor
final class DigestMusicPreview: ObservableObject {
    @Published private(set) var playingID: String?
    private var player: AVAudioPlayer?
    private var stopping: Task<Void, Never>?

    func play(_ track: TripDigestMusic.Track) {
        stop()
        guard let player = try? AVAudioPlayer(contentsOf: track.url) else { return }
        self.player = player
        player.volume = 0.8
        player.play()
        playingID = track.id
        stopping = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            player.setVolume(0, fadeDuration: 1)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        stopping?.cancel()
        stopping = nil
        player?.stop()
        player = nil
        playingID = nil
    }
}

/// Pro の機能に付ける小さな印。選んで試せるが、作るときに Pro の案内を出す
struct ProBadge: View {
    /// 塗った面（選んでいる丸いボタン）の上に置く
    var onAccent = false

    var body: some View {
        Text("Pro")
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(onAccent ? Color.white.opacity(0.3) : Color.black.opacity(0.55)))
            .accessibilityHidden(true)
    }
}

/// 色味の見本（Pro の紹介に出す）。描いた風景の絵に、動画と同じ部品で色味をかけて並べる
struct DigestLookShowcase: View {
    @State private var samples: [DigestLook: UIImage] = [:]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(DigestLook.allCases) { look in
                VStack(spacing: 4) {
                    Color(.tertiarySystemFill)
                        .aspectRatio(9 / 16, contentMode: .fit)
                        .overlay {
                            if let image = samples[look] { Image(uiImage: image).resizable().scaledToFill() }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text(look.name)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("色味の見本：そのまま、フィルム、あたたかい、すっきり、白黒")
        .task { render() }
    }

    private func render() {
        guard samples.isEmpty, let cg = Self.scenery().cgImage else { return }
        let input = CIImage(cgImage: cg)
        let context = CIContext()
        var result: [DigestLook: UIImage] = [:]
        for look in DigestLook.allCases {
            if let output = context.createCGImage(look.apply(to: input), from: input.extent) {
                result[look] = UIImage(cgImage: output)
            }
        }
        samples = result
    }

    /// 夕方の海と山の絵（写真の代わり。色味の違いが分かるよう、空・山・海・砂浜の色を入れる）
    static func scenery() -> UIImage {
        let size = CGSize(width: 180, height: 320)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let sky = [UIColor(red: 0.29, green: 0.53, blue: 0.86, alpha: 1).cgColor,
                       UIColor(red: 0.98, green: 0.74, blue: 0.47, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: space, colors: sky, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.55), options: [])
            }
            UIColor(red: 1, green: 0.86, blue: 0.55, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: 104, y: 112, width: 40, height: 40))
            func mountain(_ points: [CGPoint], _ color: UIColor) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: size.height * 0.56))
                points.forEach { path.addLine(to: $0) }
                path.addLine(to: CGPoint(x: size.width, y: size.height * 0.56))
                path.close()
                color.setFill()
                path.fill()
            }
            mountain([CGPoint(x: 40, y: 120), CGPoint(x: 90, y: 165), CGPoint(x: 140, y: 140)],
                     UIColor(red: 0.31, green: 0.45, blue: 0.4, alpha: 1))
            mountain([CGPoint(x: 10, y: 160), CGPoint(x: 70, y: 150), CGPoint(x: 120, y: 175), CGPoint(x: 170, y: 160)],
                     UIColor(red: 0.18, green: 0.36, blue: 0.27, alpha: 1))
            UIColor(red: 0.12, green: 0.42, blue: 0.62, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: size.height * 0.56, width: size.width, height: size.height * 0.26))
            UIColor(red: 0.93, green: 0.82, blue: 0.64, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: size.height * 0.82, width: size.width, height: size.height * 0.18))
            UIColor(white: 1, alpha: 0.5).setFill()
            for y in [0.62, 0.69, 0.76] {
                cg.fill(CGRect(x: 30 + y * 40, y: size.height * y, width: 60, height: 2))
            }
        }
    }
}

/// 動画を作る画面の下で、選ぶ設定の種類（3.9）
enum DigestEditTab: String, CaseIterable, Identifiable {
    case photos, look, text, finish

    var id: String { rawValue }

    var name: String {
        switch self {
        case .photos: return String(localized: "写真")
        case .look: return String(localized: "色味")
        case .text: return String(localized: "文字")
        case .finish: return String(localized: "仕上げ")
        }
    }

    var systemImage: String {
        switch self {
        case .photos: return "photo.on.rectangle"
        case .look: return "camera.filters"
        case .text: return "textformat"
        case .finish: return "rectangle.stack"
        }
    }
}

/// 設定の種類を切り替える帯（アイコンと名前）
struct DigestEditTabBar: View {
    @Binding var selection: DigestEditTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(DigestEditTab.allCases) { tab in
                let selected = selection == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { selection = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(height: 22)
                        Text(tab.name)
                            .font(.caption2.weight(selected ? .bold : .medium))
                    }
                    .foregroundColor(selected ? .accentColor : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? Color.accentColor.opacity(0.12) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
