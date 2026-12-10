import SwiftUI
import Combine

/// 世界各国フォトマップ（4.2）。
///
/// 日本全国フォトマップと同じ作り：地図を主役に画面の幅いっぱいに出し、写真を入れた国は
/// 代表の写真を国の形に切り抜いて出す。国を押すと写真をスライドで見返し、写真の無い国は写真を選ぶ。
/// 国は 230 ほどあるので、一覧は写真を入れた国だけを大陸ごとに並べ、ほかの国は「国を選んで追加」から探す。
/// ご要望（「写真を貼れるマップの世界版もほしい」）から
struct WorldPhotoView: View {
    let albumId: String
    @StateObject private var viewModel: WorldPhotoViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @State private var selectedArea: PhotoMapArea?
    @State private var addingArea: PhotoMapArea?
    @State private var showsCountryPicker = false
    @State private var showsFullMap = false
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dismiss) var dismiss

    init(albumId: String) {
        self.albumId = albumId
        _viewModel = StateObject(wrappedValue: WorldPhotoViewModel(albumId: albumId))
    }

    // MARK: 色（日本全国フォトマップと同じ決め方）

    private var ground: Color {
        colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight
    }
    private var ink: Color { ThemePreset.readableText(on: ground) }
    private var faint: Color { ink.opacity(0.55) }
    private var rule: Color { ink.opacity(0.12) }
    private var accent: Color {
        ThemePreset.readableTintEitherWay(themeManager.currentTheme.primary, on: ground, minimum: 3.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    countSection
                    mapSection
                    addButton
                    ForEach(WorldMapData.continents, id: \.key) { continent in
                        continentSection(continent)
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .background(ground.ignoresSafeArea())
        .fullScreenCover(item: $selectedArea) { area in
            PrefectureSlideView(albumId: albumId, area: area)
        }
        .sheet(item: $addingArea) { area in
            MultiPhotoPicker(selectionLimit: PhotoMapFiles.maxPhotosPerPrefecture) { images in
                let added = AlbumManager.shared.addPhotoMapPhotos(images, area: area, to: albumId)
                if added > 0 { ReviewRequestManager.shared.photoMapPhotosAdded(albumId: albumId) }
            }
        }
        .sheet(isPresented: $showsCountryPicker) {
            CountryPickerView(covered: Set(viewModel.covers.keys)) { code in
                showsCountryPicker = false
                // 選ぶ画面を閉じてから、写真を選ぶ画面を開く
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { open(code) }
            }
        }
        .fullScreenCover(isPresented: $showsFullMap) {
            WorldMapFullScreen(albumId: albumId, viewModel: viewModel)
        }
    }

    private func open(_ code: String) {
        if viewModel.covers[code] == nil {
            addingArea = .country(code)
        } else {
            selectedArea = .country(code)
        }
    }

    // MARK: - 見出し

    private var header: some View {
        HStack {
            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(ink)
                    .frame(width: 38, height: 38)
                    .background(ink.opacity(0.07), in: Circle())
            }
            .accessibilityLabel("閉じる")
            Spacer()
            Text(viewModel.title)
                .font(.headline)
                .foregroundColor(ink)
                .lineLimit(1)
            Spacer()
            Color.clear.frame(width: 38, height: 38)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - 数字（12 か国・大陸の数）

    private var countSection: some View {
        let count = viewModel.covers.count
        let continents = Set(viewModel.covers.keys.compactMap { WorldMapData.country($0)?.continent }).count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(count)")
                    .font(.system(size: 56, weight: .thin).width(.condensed))
                    .monospacedDigit()
                    .foregroundColor(ink)
                Text("か国・地域")
                    .font(.system(size: 20, weight: .light))
                    .foregroundColor(faint)
                Spacer()
                Text("\(continents) / 6 大陸")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(continents == 6 ? accent : faint)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(rule)
                    Capsule().fill(accent)
                        .frame(width: max(geo.size.width * CGFloat(continents) / 6, continents > 0 ? 3 : 0))
                }
            }
            .frame(height: 3)
            Text("写真を入れた国と地域")
                .font(.system(size: 10, weight: .semibold).width(.expanded))
                .foregroundColor(accent)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: - 地図

    private var mapSection: some View {
        WorldMapCanvas(covers: viewModel.covers, ink: ink, accent: accent, onTap: open)
            .aspectRatio(WorldMapData.canvas.width / WorldMapData.canvas.height, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                Button { showsFullMap = true } label: {
                    Label("全画面で見る", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(ink.opacity(0.12), lineWidth: 1))
                }
                .padding(8)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
    }

    private var addButton: some View {
        Button { showsCountryPicker = true } label: {
            Label("国を選んで写真を追加", systemImage: "plus")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(accent, in: RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    // MARK: - 大陸ごとの一覧（写真を入れた国だけ）

    @ViewBuilder
    private func continentSection(_ continent: (key: String, name: String)) -> some View {
        let codes = viewModel.covers.keys
            .filter { WorldMapData.country($0)?.continent == continent.key }
            .sorted { PhotoMapArea.countryName($0) < PhotoMapArea.countryName($1) }
        if !codes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Rectangle().fill(rule).frame(height: 1)
                HStack(alignment: .firstTextBaseline) {
                    Text(continent.name).font(.subheadline.weight(.semibold)).foregroundColor(ink)
                    Spacer()
                    Text("\(codes.count)")
                        .font(.footnote.monospacedDigit())
                        .foregroundColor(faint)
                }
                .padding(.top, 16)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(codes, id: \.self) { code in
                        CountryTile(code: code, photo: viewModel.covers[code],
                                    photoCount: viewModel.photoCount(of: code), ink: ink)
                            .onTapGesture { open(code) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
    }
}

/// 一覧の1か国。写真と、国旗・国名
struct CountryTile: View {
    let code: String
    let photo: UIImage?
    var photoCount: Int = 0
    let ink: Color
    /// 国の代わりに出す名前（韓国・アメリカの地図の道・州。4.2）。nil なら国旗と国名
    var title: String? = nil

    private var label: String { title ?? PhotoMapArea.countryName(code) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else {
                        ink.opacity(0.08)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if photoCount > 1 {
                        Text("\(photoCount)枚")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.5)))
                            .padding(5)
                    }
                }
            Text(title ?? "\(PhotoMapArea.flag(code)) \(PhotoMapArea.countryName(code))")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(ink)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(photo == nil ? label : String(localized: "\(label)、写真\(max(photoCount, 1))枚")))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - 地図

/// 世界地図を描く。どの国も実際の大きさの形で描き、写真を入れた国は代表の写真を国の形に切り抜く。
/// 小さな国は、全画面で大きく広げると写真が見える（4.2。初めは小さな国を写真の丸い印にしていたが、
/// 地図を小さく描くと韓国くらいの国まで丸になったので、実際の大きさにそろえた）
enum WorldMapRenderer {
    /// 地図の点 → 画面の点は `offset + 点 × scale`
    static func draw(in context: GraphicsContext, size: CGSize, scale: CGFloat, offset: CGPoint,
                     map: PhotoMapShapes = .world,
                     covers: [String: UIImage], large: [String: UIImage] = [:], ink: Color, accent: Color,
                     landOpacity: Double = 0.12, drawsBorders: Bool = true) {
        var context = context
        context.translateBy(x: offset.x, y: offset.y)
        context.scaleBy(x: scale, y: scale)
        // 画面に入る範囲（地図の座標）。外の国は描かない
        let visible = CGRect(x: -offset.x / scale, y: -offset.y / scale,
                             width: size.width / scale, height: size.height / scale)
        let land = ink.opacity(landOpacity)
        // 離して描いた島（アラスカ・ハワイなど）の枠
        for inset in map.insets where inset.intersects(visible) {
            context.stroke(Path(roundedRect: inset, cornerRadius: 4 / scale), with: .color(ink.opacity(0.25)), lineWidth: 0.8 / scale)
        }
        // 面積の大きい順に1つずつ描く（囲まれた国や市が、まわりの写真に隠れないように）
        for (index, country) in map.shapes.enumerated() where country.bounds.intersects(visible) {
            guard let thumbnail = covers[country.code] else {
                context.fill(country.path, with: .color(land))
                // 区画の地図（韓国・アメリカ）は、隣との境が分かるよう線を引く
                if !map.isWorld && drawsBorders {
                    context.stroke(country.path, with: .color(ink.opacity(0.22)), lineWidth: 0.6 / scale)
                }
                continue
            }
            // 中に囲まれた、写真の無いところ（京畿道の中のソウルなど）は写真をくり抜く。写真が透けて、入っているように見えないように
            var holes = Path()
            for inner in map.shapes[(index + 1)...]
            where covers[inner.code] == nil && country.bounds.contains(inner.bounds) {
                holes.addPath(inner.path)
            }
            let photo = large[country.code] ?? thumbnail
            let image = Image(uiImage: photo)
            for part in country.parts where part.bounds.intersects(visible) {
                // 画面で1点に満たない島は、差し色で塗るだけ
                if max(part.bounds.width, part.bounds.height) * scale < 3 {
                    context.fill(part.path, with: .color(accent))
                    continue
                }
                context.drawLayer { layer in
                    layer.clip(to: part.path)
                    if !holes.isEmpty { layer.clip(to: holes, options: .inverse) }
                    layer.draw(image, in: fill(photo.size, in: part.bounds))
                }
            }
            context.stroke(country.path, with: .color(.white.opacity(0.85)), lineWidth: 0.8 / scale)
        }
    }

    /// 写真で四角を埋める（縦横の比は変えず、はみ出た分は切る）
    static func fill(_ image: CGSize, in rect: CGRect) -> CGRect {
        guard image.width > 0, image.height > 0 else { return rect }
        let ratio = max(rect.width / image.width, rect.height / image.height)
        let size = CGSize(width: image.width * ratio, height: image.height * ratio)
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// 押した場所（地図の座標）の国
    static func country(at point: CGPoint, map: PhotoMapShapes = .world) -> String? {
        map.code(at: point)
    }

    /// 読み上げに使う地図の説明
    static func accessibilityText(map: PhotoMapShapes, count: Int) -> String {
        map.isWorld ? String(localized: "世界地図。写真を入れた国と地域は \(count)")
            : String(localized: "地図。写真を入れたところは \(count)")
    }
}

/// 画面の幅に合わせた、動かない世界地図（フォトマップの画面とアルバムのカード）
struct WorldMapCanvas: View {
    var map: PhotoMapShapes = .world
    let covers: [String: UIImage]
    let ink: Color
    let accent: Color
    /// 写真の無いところの濃さ。小さな絵（新しいアルバムの種類）では濃くして、境の線は引かない（4.2）
    var landOpacity: Double = 0.12
    var drawsBorders = true
    let onTap: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / map.canvas.width, geo.size.height / map.canvas.height)
            let offset = CGPoint(x: (geo.size.width - map.canvas.width * scale) / 2,
                                 y: (geo.size.height - map.canvas.height * scale) / 2)
            Canvas { context, size in
                WorldMapRenderer.draw(in: context, size: size, scale: scale, offset: offset,
                                      map: map, covers: covers, ink: ink, accent: accent,
                                      landOpacity: landOpacity, drawsBorders: drawsBorders)
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                let point = CGPoint(x: (value.location.x - offset.x) / scale, y: (value.location.y - offset.y) / scale)
                if let code = WorldMapRenderer.country(at: point, map: map) { onTap(code) }
            })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(WorldMapRenderer.accessibilityText(map: map, count: covers.count)))
    }
}

/// つまんで大きく広げられる世界地図（全画面）。
///
/// 広げるたびに描き直すので、いくら広げても線や写真がぼやけない（地図の絵を引き伸ばすのではない）。
/// シンガポールが画面いっぱいになるくらい（約400倍）まで広げられ、画面で大きく見えている国は
/// 写真を大きい画像で読み直す
struct WorldMapZoomView: View {
    var map: PhotoMapShapes = .world
    let covers: [String: UIImage]
    let fileNames: [String]
    let ink: Color
    let accent: Color
    let onTap: (String) -> Void

    static let maxZoom: CGFloat = 400

    @State private var zoom: CGFloat = 1
    @State private var offset: CGPoint = .zero
    @State private var gestureStart: (zoom: CGFloat, offset: CGPoint)?
    @State private var dragStart: CGPoint?
    @State private var viewSize: CGSize = .zero
    @StateObject private var large = WorldMapLargePhotos()

    private func fit(_ size: CGSize) -> CGFloat {
        min(size.width / map.canvas.width, size.height / map.canvas.height)
    }

    var body: some View {
        GeometryReader { geo in
            let scale = fit(geo.size) * zoom
            Canvas { context, size in
                WorldMapRenderer.draw(in: context, size: size, scale: scale, offset: offset,
                                      map: map, covers: covers, large: large.images, ink: ink, accent: accent)
            }
            .contentShape(Rectangle())
            .gesture(
                SimultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let start = gestureStart ?? (zoom, offset)
                            if gestureStart == nil { gestureStart = start }
                            let newZoom = min(max(start.zoom * value.magnification, 1), Self.maxZoom)
                            zoomAround(value.startLocation, from: start, to: newZoom, size: geo.size)
                        }
                        .onEnded { _ in
                            gestureStart = nil
                            large.update(for: covers, fileNames: fileNames, scale: fit(geo.size) * zoom,
                                         offset: offset, size: geo.size, map: map)
                        },
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            guard gestureStart == nil else { return }
                            let start = dragStart ?? offset
                            if dragStart == nil { dragStart = start }
                            offset = clamped(CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height),
                                             scale: scale, size: geo.size)
                        }
                        .onEnded { _ in
                            dragStart = nil
                            large.update(for: covers, fileNames: fileNames, scale: fit(geo.size) * zoom,
                                         offset: offset, size: geo.size, map: map)
                        }
                )
            )
            // 2回たたくと、その場所を3倍に広げる。いちばん広げたあとは元に戻す
            .gesture(SpatialTapGesture(count: 2).onEnded { value in
                let target: CGFloat = zoom >= Self.maxZoom * 0.99 ? 1 : min(zoom * 3, Self.maxZoom)
                withAnimation(.easeInOut(duration: 0.25)) {
                    zoomAround(value.location, from: (zoom, offset), to: target, size: geo.size)
                }
                large.update(for: covers, fileNames: fileNames, scale: fit(geo.size) * target, offset: offset, size: geo.size, map: map)
            })
            .simultaneousGesture(SpatialTapGesture().onEnded { value in
                let point = CGPoint(x: (value.location.x - offset.x) / scale, y: (value.location.y - offset.y) / scale)
                if let code = WorldMapRenderer.country(at: point, map: map) { onTap(code) }
            })
            .onAppear {
                viewSize = geo.size
                offset = clamped(.zero, scale: fit(geo.size), size: geo.size)
            }
            .onChange(of: geo.size) { _, size in
                offset = clamped(offset, scale: fit(size) * zoom, size: size)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(WorldMapRenderer.accessibilityText(map: map, count: covers.count)))
    }

    /// 指を置いた場所が動かないように広げる
    private func zoomAround(_ anchor: CGPoint, from start: (zoom: CGFloat, offset: CGPoint), to newZoom: CGFloat, size: CGSize) {
        let fit = fit(size)
        let oldScale = fit * start.zoom, newScale = fit * newZoom
        let point = CGPoint(x: (anchor.x - start.offset.x) / oldScale, y: (anchor.y - start.offset.y) / oldScale)
        zoom = newZoom
        offset = clamped(CGPoint(x: anchor.x - point.x * newScale, y: anchor.y - point.y * newScale), scale: newScale, size: size)
    }

    /// 地図が画面から外れないように。地図が画面より小さい向きは真ん中に置く
    private func clamped(_ point: CGPoint, scale: CGFloat, size: CGSize) -> CGPoint {
        let width = map.canvas.width * scale, height = map.canvas.height * scale
        let x = width <= size.width ? (size.width - width) / 2 : min(0, max(size.width - width, point.x))
        let y = height <= size.height ? (size.height - height) / 2 : min(0, max(size.height - height, point.y))
        return CGPoint(x: x, y: y)
    }
}

/// 全画面で大きく見えている国の写真を、大きい画像で読み直す。
/// 全部の国を大きく持つと重いので、画面で 200pt を超えて見えている国だけ、最大12か国まで持つ
@MainActor
final class WorldMapLargePhotos: ObservableObject {
    @Published private(set) var images: [String: UIImage] = [:]
    private var loading: Set<String> = []

    func update(for covers: [String: UIImage], fileNames: [String], scale: CGFloat, offset: CGPoint, size: CGSize,
                map: PhotoMapShapes = .world) {
        let visible = CGRect(x: -offset.x / scale, y: -offset.y / scale, width: size.width / scale, height: size.height / scale)
        let wanted = map.shapes
            .filter { covers[$0.code] != nil && $0.bounds.intersects(visible)
                && max($0.bounds.width, $0.bounds.height) * scale > 200 }
            .map(\.code)
        let keep = Set(wanted.prefix(12))
        images = images.filter { keep.contains($0.key) }
        let groups = map.grouped(fileNames)
        for code in keep where images[code] == nil && !loading.contains(code) {
            guard let fileName = groups[code]?.first else { continue }
            loading.insert(code)
            Task.detached(priority: .userInitiated) {
                let image = JapanPhotoManager.shared.largeImage(fileName, maxPixel: 1600)
                await MainActor.run {
                    self.loading.remove(code)
                    if let image { self.images[code] = image }
                }
            }
        }
    }
}

/// 地図を全画面で、つまんで大きく広げて見る
struct WorldMapFullScreen: View {
    let albumId: String
    @ObservedObject var viewModel: WorldPhotoViewModel

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var selectedArea: PhotoMapArea?
    @State private var addingArea: PhotoMapArea?

    private var ground: Color {
        colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight
    }
    private var ink: Color { ThemePreset.readableText(on: ground) }
    private var accent: Color {
        ThemePreset.readableTintEitherWay(themeManager.currentTheme.primary, on: ground, minimum: 3.0)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ground.ignoresSafeArea()
            WorldMapZoomView(map: viewModel.map, covers: viewModel.covers, fileNames: viewModel.fileNames,
                             ink: ink, accent: accent) { code in
                let area = viewModel.map.area(code)
                if viewModel.covers[code] == nil { addingArea = area } else { selectedArea = area }
            }
            .ignoresSafeArea(edges: .bottom)
            .padding(.top, 54)
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(ink)
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("閉じる")
                Spacer()
                Text(viewModel.title).font(.headline).foregroundColor(ink)
                Spacer()
                Color.clear.frame(width: 38, height: 38)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .overlay(alignment: .bottom) {
            Text(viewModel.map.isWorld ? String(localized: "2本の指で広げると、小さな国の写真も見られます")
                 : String(localized: "2本の指で広げると、小さなところの写真も見られます"))
                .font(.caption)
                .foregroundColor(ink.opacity(0.6))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 24)
                .allowsHitTesting(false)
        }
        .fullScreenCover(item: $selectedArea) { area in
            PrefectureSlideView(albumId: albumId, area: area)
        }
        .sheet(item: $addingArea) { area in
            MultiPhotoPicker(selectionLimit: PhotoMapFiles.maxPhotosPerPrefecture) { images in
                let added = AlbumManager.shared.addPhotoMapPhotos(images, area: area, to: albumId)
                if added > 0 { ReviewRequestManager.shared.photoMapPhotosAdded(albumId: albumId) }
            }
        }
    }
}

// MARK: - 国を選ぶ

/// 国の名前で探して選ぶ。大陸ごとに並べ、写真を入れた国には印を付ける
struct CountryPickerView: View {
    let covered: Set<String>
    let onPick: (String) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private func codes(in continent: String) -> [String] {
        WorldMapData.countries
            .filter { $0.continent == continent }
            .map(\.code)
            .filter { query.isEmpty || PhotoMapArea.countryName($0).localizedCaseInsensitiveContains(query)
                || $0.localizedCaseInsensitiveContains(query) }
            .sorted { PhotoMapArea.countryName($0) < PhotoMapArea.countryName($1) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(WorldMapData.continents, id: \.key) { continent in
                    let codes = codes(in: continent.key)
                    if !codes.isEmpty {
                        Section(continent.name) {
                            ForEach(codes, id: \.self) { code in
                                Button { onPick(code) } label: {
                                    HStack {
                                        Text(PhotoMapArea.flag(code))
                                        Text(PhotoMapArea.countryName(code))
                                            .foregroundColor(.primary)
                                        Spacer()
                                        if covered.contains(code) {
                                            Image(systemName: "photo.fill")
                                                .foregroundColor(.secondary)
                                                .accessibilityLabel("写真あり")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: String(localized: "国や地域の名前"))
            .navigationTitle("国や地域を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }
}

// MARK: - ViewModel

/// 開いている世界のフォトマップの、国ごとの代表写真
final class WorldPhotoViewModel: ObservableObject {
    @Published private(set) var covers: [String: UIImage] = [:]
    @Published private(set) var title: String = AlbumType.world.title
    private(set) var fileNames: [String] = []
    /// 世界地図か、韓国・アメリカの地図か（4.2）
    let map: PhotoMapShapes

    private let albumId: String
    private var cancellable: AnyCancellable?

    init(albumId: String, map: PhotoMapShapes = .world) {
        self.albumId = albumId
        self.map = map
        cancellable = AlbumManager.shared.$albums
            .receive(on: DispatchQueue.main)
            .sink { [weak self] albums in
                guard let self else { return }
                self.apply(albums.first { $0.id == self.albumId })
            }
    }

    func photoCount(of code: String) -> Int {
        PhotoMapFiles.photos(of: map.area(code), in: fileNames).count
    }

    private func apply(_ album: Album?) {
        guard let album else { return }
        title = album.displayTitle
        guard album.photoFileNames != fileNames || covers.isEmpty else { return }
        fileNames = album.photoFileNames

        var result: [String: UIImage] = [:]
        for (code, files) in map.grouped(fileNames) {
            if let cover = files.first, let image = JapanPhotoManager.shared.thumbnail(cover) {
                result[code] = image
            }
        }
        covers = result
    }
}
