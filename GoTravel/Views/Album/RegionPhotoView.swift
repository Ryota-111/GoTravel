import SwiftUI

/// 韓国の地図（道・広域市）・アメリカの地図（州）のフォトマップ（4.2）。
///
/// 日本地図と同じ使い方：地図を主役に出し、写真を入れた道・州は代表の写真をその形に切り抜く。
/// 押すと写真をスライドで見返し、写真の無いところは写真を選ぶ。
/// 韓国語の人・アメリカの人には、日本地図の代わりにこちらを出す。描き方は世界地図と同じものを使う
struct RegionPhotoView: View {
    let albumId: String
    let map: PhotoMapShapes
    @StateObject private var viewModel: WorldPhotoViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @State private var selectedArea: PhotoMapArea?
    @State private var addingArea: PhotoMapArea?
    @State private var showsFullMap = false
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dismiss) var dismiss

    init(albumId: String, map: PhotoMapShapes) {
        self.albumId = albumId
        self.map = map
        _viewModel = StateObject(wrappedValue: WorldPhotoViewModel(albumId: albumId, map: map))
    }

    // MARK: 色（日本地図・世界地図と同じ決め方）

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
                    regionGrid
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
        .fullScreenCover(isPresented: $showsFullMap) {
            WorldMapFullScreen(albumId: albumId, viewModel: viewModel)
        }
    }

    private func open(_ code: String) {
        if viewModel.covers[code] == nil {
            addingArea = map.area(code)
        } else {
            selectedArea = map.area(code)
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

    // MARK: - 数字（5 / 17）

    private var countSection: some View {
        let count = viewModel.covers.count
        let total = map.shapes.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(count)")
                    .font(.system(size: 56, weight: .thin).width(.condensed))
                    .monospacedDigit()
                    .foregroundColor(ink)
                Text("/ \(total)")
                    .font(.system(size: 20, weight: .light))
                    .foregroundColor(faint)
                Spacer()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(rule)
                    Capsule().fill(accent)
                        .frame(width: max(geo.size.width * CGFloat(count) / CGFloat(max(total, 1)), count > 0 ? 3 : 0))
                }
            }
            .frame(height: 3)
            Text("写真を入れたところ")
                .font(.system(size: 10, weight: .semibold).width(.expanded))
                .foregroundColor(accent)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: - 地図

    private var mapSection: some View {
        WorldMapCanvas(map: map, covers: viewModel.covers, ink: ink, accent: accent, onTap: open)
            .aspectRatio(map.canvas.width / map.canvas.height, contentMode: .fit)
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

    // MARK: - 一覧（写真を入れたところを先に、あとは名前の順）

    private var regionGrid: some View {
        let codes = map.codesByName
        let ordered = codes.filter { viewModel.covers[$0] != nil } + codes.filter { viewModel.covers[$0] == nil }
        return VStack(alignment: .leading, spacing: 12) {
            Rectangle().fill(rule).frame(height: 1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                ForEach(ordered, id: \.self) { code in
                    CountryTile(code: code, photo: viewModel.covers[code],
                                photoCount: viewModel.photoCount(of: code), ink: ink, title: map.name(of: code))
                        .onTapGesture { open(code) }
                }
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}
