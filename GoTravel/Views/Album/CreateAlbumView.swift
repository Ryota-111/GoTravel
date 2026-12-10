import Foundation
import SwiftUI

struct CreateAlbumView: View {
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var albumManager = AlbumManager.shared
    @ObservedObject private var proStore = ProStore.shared
    /// 2つ目以降のフォトマップを作ろうとしたとき（Pro でない場合）に出す
    @State private var showProSheet = false
    @ObservedObject var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) var colorScheme

    @State private var creationMode: CreationMode = .manual
    @State private var albumTitle = ""
    @State private var selectedType: AlbumType = .travel
    @State private var selectedTravelPlan: TravelPlan?
    /// 旅行計画の表紙の写真（小さく縮めたもの）。写真の無い計画は入らない（3.8）
    @State private var planCovers: [String: UIImage] = [:]

    let travelPlans: [TravelPlan]
    /// 国の地図は、どの言語の人も日本・韓国・アメリカのどれでも作れる。その人の国の地図を先に並べる
    /// （日本語の人は日本地図、韓国語の人は韓国地図、アメリカの人はアメリカ地図が先頭。世界地図は最後。4.2）
    let albumTypes: [AlbumType] = AlbumType.creatableTypes

    /// 2つ目以降のフォトマップは Travory Pro。1つ目（既定）は誰でも持っている
    private var isPhotoMapLocked: Bool {
        !proStore.isPurchased && albumManager.albums.contains { $0.isJapanPhotoMap }
    }

    /// 世界各国フォトマップも、1つ目は無料で、2つ目からは Travory Pro（4.2）
    private var isWorldMapLocked: Bool {
        !proStore.isPurchased && albumManager.albums.contains { $0.isWorldPhotoMap }
    }

    private func isLocked(_ type: AlbumType) -> Bool {
        if type == .japan { return isPhotoMapLocked }
        if type == .world { return isWorldMapLocked }
        // 韓国・アメリカの地図も、1つ目は無料で、2つ目からは Travory Pro（4.2）
        return type.regionMap != nil && !proStore.isPurchased && albumManager.albums.contains { $0.type == type }
    }

    enum CreationMode {
        case manual
        case fromTravelPlan
    }

    // MARK: - Theme
    private var accentColor: Color {
        colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
    }

    private var cardBg: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : themeManager.currentTheme.secondaryBackgroundLight
    }

    private var fieldBg: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.backgroundDark
            : themeManager.currentTheme.backgroundLight
    }

    private var bgGradient: some View {
        let colors: [Color]
        switch themeManager.currentTheme.type {
        case .whiteBlack:
            colors = [Color(white: 0.97), Color(white: 0.91)]
        default:
            colors = colorScheme == .dark
                ? [themeManager.currentTheme.backgroundDark, themeManager.currentTheme.secondaryBackgroundDark]
                : [themeManager.currentTheme.backgroundLight, themeManager.currentTheme.secondaryBackgroundLight]
        }
        return LinearGradient(gradient: Gradient(colors: colors), startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
    }

    private var canCreate: Bool {
        creationMode == .manual
            ? !albumTitle.trimmingCharacters(in: .whitespaces).isEmpty
            : selectedTravelPlan != nil
    }

    // cardColorが未設定、または白すぎる色のプランにIDから決定論的な色を割り当てる
    private func resolvedPlanColor(_ plan: TravelPlan) -> Color {
        Album.resolvedPlanColor(for: plan)
    }

    // MARK: - Body
    var body: some View {
        // iPad・Mac の広い画面では、入力欄を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
    }

    @ViewBuilder private var editorBody: some View {
        ZStack {
            bgGradient

            VStack(spacing: 0) {
                headerView

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        modeSection

                        if creationMode == .manual {
                            titleSection
                            typeSection
                        } else {
                            travelPlanSection
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }

                createButton
            }
        }
        .navigationBarBackButtonHidden(true)
        .sheet(isPresented: $showProSheet) {
            ProSheet(highlighted: nil)
        }
    }

    // MARK: - Header
    private var headerView: some View {
        HStack {
            Button(action: { presentationMode.wrappedValue.dismiss() }) {
                Image(systemName: "xmark")
                    .foregroundColor(accentColor)
                    .imageScale(.medium)
                    .padding(8)
                    .background(accentColor.opacity(0.1))
                    .clipShape(Circle())
            }

            Spacer()

            Text("新規アルバム")
                .font(.headline)
                .foregroundColor(accentColor)

            Spacer()

            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(themeManager.currentTheme.xprimary.opacity(0.12))
    }

    // MARK: - Mode Section
    private var modeSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel(String(localized: "作成方法"), icon: "square.grid.2x2")
                HStack(spacing: 12) {
                    modeCard(
                        title: String(localized: "新しく作成"),
                        subtitle: String(localized: "タイトルと種類を設定"),
                        icon: "square.and.pencil",
                        mode: .manual
                    )
                    modeCard(
                        title: String(localized: "旅行計画から"),
                        subtitle: String(localized: "既存の計画を使う"),
                        icon: "airplane.departure",
                        mode: .fromTravelPlan
                    )
                }
            }
        }
    }

    private func modeCard(title: String, subtitle: String, icon: String, mode: CreationMode) -> some View {
        let isSelected = creationMode == mode
        return Button(action: {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                creationMode = mode
            }
        }) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isSelected
                              ? themeManager.currentTheme.xprimary
                              : themeManager.currentTheme.xprimary.opacity(0.1))
                        .frame(width: 52, height: 52)
                    Image(systemName: icon)
                        .font(.system(size: 22))
                        .foregroundColor(isSelected ? .white : accentColor.opacity(0.6))
                }
                VStack(spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(isSelected ? accentColor : accentColor.opacity(0.55))
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(isSelected
                          ? themeManager.currentTheme.xprimary.opacity(0.1)
                          : accentColor.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.large)
                            .stroke(isSelected
                                    ? themeManager.currentTheme.xprimary
                                    : accentColor.opacity(0.15),
                                    lineWidth: 1.5)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Title Section
    private var titleSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(String(localized: "アルバム名"), icon: "pencil")
                TextField("例：夏の北海道旅行", text: $albumTitle)
                    .font(.body)
                    .foregroundColor(accentColor)
                    .padding(14)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(
                                albumTitle.isEmpty
                                    ? themeManager.currentTheme.error.opacity(0.35)
                                    : themeManager.currentTheme.xprimary.opacity(0.3),
                                lineWidth: 1.5
                            )
                    )
            }
        }
    }

    // MARK: - Type Section
    /// ふつうのアルバムと地図（フォトマップ）を分けて並べる（4.2）
    private var typeSection: some View {
        VStack(spacing: 14) {
            typeGroup(String(localized: "アルバムの種類"), icon: "tag.fill",
                      types: albumTypes.filter { !$0.isPhotoMap })
            typeGroup(String(localized: "地図"), icon: "map.fill",
                      types: albumTypes.filter(\.isPhotoMap),
                      note: String(localized: "行ったところに写真を入れると、地図の形に写真が出ます。"))
        }
    }

    private func typeGroup(_ title: String, icon: String, types: [AlbumType], note: String? = nil) -> some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel(title, icon: icon)
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                    ForEach(types, id: \.self) { type in
                        typeCard(type)
                    }
                }
            }
        }
    }

    /// 種類の絵。地図は、写真の入っていない地図の形そのものを出す（4.2）
    @ViewBuilder
    private func typeIcon(_ type: AlbumType, isSelected: Bool) -> some View {
        let color = type.defaultCoverColor
        if type.isPhotoMap {
            let ink = isSelected ? Color.white : color
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(color.opacity(isSelected ? 0.9 : 0.08))
                    .shadow(color: isSelected ? color.opacity(0.4) : .clear, radius: 6, x: 0, y: 3)
                Group {
                    if type == .japan {
                        PhotoMapCanvas(covers: [:], ink: ink, emptyOpacity: 0.75, onTap: { _ in })
                    } else {
                        WorldMapCanvas(map: type.regionMap ?? .world, covers: [:], ink: ink, accent: ink,
                                       landOpacity: 0.75, drawsBorders: false, onTap: { _ in })
                    }
                }
                .padding(5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .frame(width: 72, height: 54)
        } else {
            ZStack {
                Circle()
                    .fill(color.opacity(isSelected ? 0.9 : 0.18))
                    .frame(width: 50, height: 50)
                    .shadow(color: isSelected ? color.opacity(0.4) : .clear,
                            radius: 6, x: 0, y: 3)
                Image(systemName: type.icon)
                    .font(.system(size: 20))
                    .foregroundColor(isSelected ? .white : color)
            }
        }
    }

    private func typeCard(_ type: AlbumType) -> some View {
        let isSelected = selectedType == type
        let isLocked = isLocked(type)
        return Button(action: {
            if isLocked {
                showProSheet = true
                return
            }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedType = type
            }
        }) {
            VStack(spacing: 8) {
                typeIcon(type, isSelected: isSelected)
                    .scaleEffect(isSelected ? 1.08 : 1.0)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)

                Text(type.title)
                    .font(.caption.weight(.medium))
                    .foregroundColor(isSelected ? type.defaultCoverColor : accentColor.opacity(0.6))
                    .lineLimit(1)
                    .overlay(alignment: .topTrailing) {
                        if isLocked {
                            Text("Pro")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundColor(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange))
                                .offset(x: 14, y: -26)
                        }
                    }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(isSelected ? type.defaultCoverColor.opacity(0.08) : accentColor.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(isSelected ? type.defaultCoverColor : Color.clear, lineWidth: 1.5)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Travel Plan Section
    private var travelPlanSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel(String(localized: "旅行計画を選択"), icon: "airplane.departure")

                if travelPlans.isEmpty {
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(themeManager.currentTheme.xprimary.opacity(0.1))
                                .frame(width: 64, height: 64)
                            Image(systemName: "airplane.departure")
                                .font(.system(size: 28))
                                .foregroundColor(themeManager.currentTheme.xprimary.opacity(0.4))
                        }
                        Text("旅行計画がありません")
                            .font(.subheadline)
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                        Text("先に旅行計画を作成してください")
                            .font(.caption)
                            .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    VStack(spacing: 10) {
                        ForEach(travelPlans) { plan in
                            planCard(plan)
                        }
                    }
                    .task { loadPlanCovers() }
                }
            }
        }
    }

    private func planCard(_ plan: TravelPlan) -> some View {
        let isSelected = selectedTravelPlan?.id == plan.id
        let planColor = resolvedPlanColor(plan)
        return Button(action: {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedTravelPlan = plan
            }
        }) {
            HStack(spacing: 14) {
                // 表紙の写真があれば写真を、無ければ今までどおり計画の色の丸にする（3.8）
                if let id = plan.id, let cover = planCovers[id] {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 46, height: 46)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                        .shadow(color: planColor.opacity(0.35), radius: 4, x: 0, y: 2)
                } else {
                    ZStack {
                        Circle()
                            .fill(planColor.opacity(0.85))
                            .frame(width: 46, height: 46)
                            .shadow(color: planColor.opacity(0.35), radius: 4, x: 0, y: 2)
                        Image(systemName: "airplane.departure")
                            .font(.system(size: 17))
                            .foregroundColor(.white)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(plan.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(accentColor)
                        .lineLimit(1)
                    Text(plan.destination)
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(planColor)
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(isSelected ? planColor.opacity(0.08) : fieldBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(isSelected ? planColor : accentColor.opacity(0.1), lineWidth: 1.5)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }

    /// 表紙の写真を小さく縮めて覚える。一覧の描き直しのたびに大きな写真を読まないように
    private func loadPlanCovers() {
        for plan in travelPlans {
            guard let id = plan.id, planCovers[id] == nil,
                  let image = TravelBookletRenderer.coverImage(for: plan) else { continue }
            planCovers[id] = image.downscaled(maxPixel: 140)
        }
    }

    // MARK: - Create Button
    private var createButton: some View {
        Button(action: createAlbum) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                Text("アルバムを作成")
            }
            .font(.headline.weight(.bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(canCreate
                          ? themeManager.currentTheme.xprimary
                          : themeManager.currentTheme.secondaryText)
                    .shadow(color: themeManager.currentTheme.xprimary.opacity(canCreate ? 0.4 : 0),
                            radius: 8, x: 0, y: 4)
            )
            .animation(.easeInOut(duration: 0.2), value: canCreate)
        }
        .disabled(!canCreate)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 32)
        .background(.ultraThinMaterial)
    }

    // MARK: - Helper Views
    @ViewBuilder
    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(cardBg)
                    .shadow(color: themeManager.currentTheme.effectiveShadow, radius: 6, x: 0, y: 2)
            )
    }

    private func sectionLabel(_ text: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.xprimary)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(accentColor)
        }
    }

    // MARK: - Action
    private func createAlbum() {
        if creationMode == .manual {
            // 念のため、作る直前にも確かめる（選んだあとに別の端末で作られた場合など）
            if isLocked(selectedType) {
                showProSheet = true
                return
            }
            albumManager.createAlbum(title: albumTitle, type: selectedType)
        } else if let travelPlan = selectedTravelPlan {
            albumManager.createTravelPlanAlbum(from: travelPlan)
        }
        dismiss()
    }
}
