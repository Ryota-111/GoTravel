import Foundation
import SwiftUI
import MapKit
import PhotosUI

struct PlaceDetailView: View {
    @State private var place: VisitedPlace

    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var travelVM: TravelPlanViewModel
    /// 「旅行に追加」のあとに出す一言（3.1）
    @State private var addedToTripMessage: String?
    @StateObject private var placesVM = PlacesViewModel()
    @ObservedObject var themeManager = ThemeManager.shared
    @State private var showStreetView = false
    @State private var showMap = true
    @State private var lookAroundScene: MKLookAroundScene?
    @State private var isEditMode = false
    @State private var showImagePicker = false
    @State private var selectedImage: UIImage?
    @State private var displayImage: UIImage?
    @State private var isSaving = false
    @State private var showAlert = false
    @State private var alertMessage = ""
    /// ネット検索の結果を出すシート。アプリの中で開いて、戻ってこられるようにする
    @State private var webSearchURL: URL?
    /// 経路案内の行き先（4.0）。設定で選んだ地図アプリで開く
    @State private var routeDestination: MapDestination?

    // 編集用の一時変数
    @State private var editedTitle: String = ""
    @State private var editedNotes: String = ""
    @State private var editedLinkURL: String = ""
    @State private var editedCategoryId: String = "other"
    @State private var editedVisitedAt: Date = Date()
    /// 訪問日を入れるか。外すと「いつか行きたい」場所として日付なしで残す（3.1、ご要望から）
    @State private var editedHasVisitDate = false

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dismiss) var dismiss

    init(place: VisitedPlace) {
        _place = State(initialValue: place)
    }
    
    var textColor : Color {
        colorScheme == .dark ?  themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
    }
    
    var xtextColor : Color {
        colorScheme == .dark ?  themeManager.currentTheme.dark : themeManager.currentTheme.light

    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                if isEditMode {
                    editModeView
                } else {
                    viewModeView
                }
            }
        }
        .background(
            themeManager.currentTheme.backgroundGradient(for: colorScheme)
                .ignoresSafeArea()
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if isEditMode {
                    HStack(spacing: 12) {
                        Button("キャンセル") {
                            cancelEdit()
                        }
                        .foregroundColor(themeManager.currentTheme.secondaryText)

                        Button(action: saveChanges) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle())
                            } else {
                                Text("保存")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(isSaving || editedTitle.isEmpty)
                        .foregroundColor(editedTitle.isEmpty ? themeManager.currentTheme.secondaryText : textColor)
                    }
                } else {
                    Button(action: {
                        enterEditMode()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                            Text("編集")
                        }
                        .foregroundColor(textColor)
                    }
                }
            }
        }
        .task {
            await loadLookAroundScene()
            loadLocalImage()
        }
        .sheet(isPresented: $showImagePicker) {
            ImagePicker(image: $selectedImage)
        }
        .sheet(item: $webSearchURL) { url in
            SafariView(url: url)
        }
        .mapNavigation($routeDestination)
        .alert("エラー", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
        .onChange(of: selectedImage) { oldValue, newValue in
            if newValue != nil {
                displayImage = newValue
            }
        }
    }

    // MARK: - View Mode
    private var viewModeView: some View {
        VStack(spacing: 0) {
            // 写真の有無でヘッダーを出し分ける
            if displayImage == nil {
                noPhotoHeaderView
            } else {
                headerImageView
            }

            // Content Card
            VStack(alignment: .leading, spacing: 0) {
                // 写真なしヘッダーにはカテゴリーバッジが入っているので重複させない
                if displayImage != nil {
                    categoryTag
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                } else {
                    Color.clear.frame(height: 8)
                }

                // 場所の名前でそのまま調べに行ける口。
                // 営業時間や口コミは持っていないので、ここから先はネットに任せる
                webSearchButton
                    .padding(.horizontal, 24)
                    .padding(.top, 12)

                // Google マップでその場所のページを見る・経路案内（4.0）。
                // 「保存場所の地図を Google マップにしてほしい」とご要望をいただいた。
                // アプリの中の地図は Apple のままにして、口コミや営業時間は Google マップで見られるようにする
                if hasCoordinate {
                    mapAppButtons
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                }

                // 旅行の「行きたい場所」に足す（3.1）。これからの旅行の地図に ☆ で出る
                addToTripButton
                    .padding(.horizontal, 24)
                    .padding(.top, 8)

                // Gradient Separator
                gradientSeparator

                // Notes Section
                notesSection
                    .padding(.horizontal, 24)

                // Gradient Separator
                gradientSeparator

                // Map Section (always visible)
                mapSection
                    .padding(.horizontal, 24)

                // Gradient Separator
                gradientSeparator

                // Street View Section
                streetViewSection
                    .padding(.horizontal, 24)

                // Gradient Separator
                gradientSeparator

                // Visit Date
                visitDateSection
                    .padding(.horizontal, 24)

                    .padding(.bottom, 24)
            }
            // iPad・Mac の広い画面では読みやすい幅にそろえる（iPhone では何もしない）
            .readableWidth()
        }
    }

    // MARK: - Edit Mode View
    private var editModeView: some View {
        VStack(spacing: 0) {
            // Header Image with Edit Button
            editHeaderImageView

            // Edit Form
            VStack(spacing: 20) {
                // Title Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("場所の名前")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(textColor)

                    TextField("例：東京タワー", text: $editedTitle)
                        .font(.body)
                        .padding(12)
                        .foregroundColor(textColor)
                        .background(colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight)
                        .cornerRadius(AppRadius.medium)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.medium)
                                .stroke(colorScheme == .dark ? themeManager.currentTheme.backgroundDark.opacity(0.5) : themeManager.currentTheme.backgroundLight.opacity(0.5), lineWidth: 1)
                        )
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.large)
                        .fill(colorScheme == .dark ? themeManager.currentTheme.secondaryBackgroundDark : themeManager.currentTheme.secondaryBackgroundLight)
                        .shadow(color: themeManager.currentTheme.dark.opacity(0.05), radius: 8, x: 0, y: 2)
                )

                // Category Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("カテゴリ")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(textColor)

                    Menu {
                        ForEach(PlaceCategoryManager.shared.categories) { category in
                            Button(action: {
                                editedCategoryId = category.id
                            }) {
                                HStack {
                                    Image(systemName: category.icon)
                                    Text(category.name)
                                    if editedCategoryId == category.id {
                                        Spacer()
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: PlaceCategoryManager.shared.category(for: editedCategoryId).icon)
                                .foregroundColor(textColor)
                            Text(PlaceCategoryManager.shared.category(for: editedCategoryId).name)
                                .foregroundColor(textColor)
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.caption)
                                .foregroundColor(themeManager.currentTheme.secondaryText)
                        }
                        .font(.body)
                        .padding(12)
                        .background(colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight)
                        .cornerRadius(AppRadius.medium)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.medium)
                                .stroke(colorScheme == .dark ? themeManager.currentTheme.backgroundDark.opacity(0.5) : themeManager.currentTheme.backgroundLight.opacity(0.5), lineWidth: 1)
                        )
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.large)
                        .fill(colorScheme == .dark ? themeManager.currentTheme.secondaryBackgroundDark : themeManager.currentTheme.secondaryBackgroundLight)
                        .shadow(color: themeManager.currentTheme.dark.opacity(0.05), radius: 8, x: 0, y: 2)
                )

                // Visit Date Card
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $editedHasVisitDate.animation(.spring(response: 0.3, dampingFraction: 0.8))) {
                        Text("訪問日")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(textColor)
                    }
                    .tint(themeManager.currentTheme.xprimary)

                    if !editedHasVisitDate {
                        Text("日付を入れないと、「いつか行きたい」場所として残ります。")
                            .font(.caption)
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }

                    if editedHasVisitDate {
                    DatePicker("", selection: $editedVisitedAt, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(textColor)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .padding(8)
                        .background(colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight)
                        .cornerRadius(AppRadius.medium)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadius.medium)
                                .stroke(colorScheme == .dark ? themeManager.currentTheme.backgroundDark.opacity(0.5) : themeManager.currentTheme.backgroundLight.opacity(0.5), lineWidth: 1)
                        )
                        .environment(\.colorScheme, isBackgroundDark() ? .dark : .light)
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.large)
                        .fill(colorScheme == .dark ? themeManager.currentTheme.secondaryBackgroundDark : themeManager.currentTheme.secondaryBackgroundLight)
                        .shadow(color: themeManager.currentTheme.dark.opacity(0.05), radius: 8, x: 0, y: 2)
                )

                // Link Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("リンク（任意）")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(textColor)

                    HStack(spacing: 10) {
                        Image(systemName: "link")
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                        TextField("公式サイトや予約ページなど", text: $editedLinkURL)
                            .font(.body)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .padding(14)
                    .background(colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight)
                    .cornerRadius(AppRadius.medium)
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.large)
                        .fill(themeManager.currentTheme.cardBackground2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.large)
                        .stroke(themeManager.currentTheme.xprimary.opacity(0.3), lineWidth: 1)
                )

                // Notes Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("メモ")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(textColor)

                    ZStack(alignment: .topLeading) {
                        if editedNotes.isEmpty {
                            Text("この場所についてのメモを記入...")
                                .foregroundColor(themeManager.currentTheme.secondaryText)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 20)
                        }

                        TextEditor(text: $editedNotes)
                            .font(.body)
                            .frame(minHeight: 120)
                            .padding(8)
                            .scrollContentBackground(.hidden)
                            .background(colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight)
                            .cornerRadius(AppRadius.medium)
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .stroke(colorScheme == .dark ? themeManager.currentTheme.backgroundDark.opacity(0.5) : themeManager.currentTheme.backgroundLight.opacity(0.5), lineWidth: 1)
                            )
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.large)
                        .fill(colorScheme == .dark ? themeManager.currentTheme.secondaryBackgroundDark : themeManager.currentTheme.secondaryBackgroundLight)
                        .shadow(color: themeManager.currentTheme.dark.opacity(0.05), radius: 8, x: 0, y: 2)
                )

                // Action Buttons
                HStack(spacing: 12) {
                    Button(action: cancelEdit) {
                        Text("キャンセル")
                            .font(.headline)
                            .foregroundColor(textColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .fill(colorScheme == .dark ? themeManager.currentTheme.secondaryBackgroundDark : themeManager.currentTheme.secondaryBackgroundLight)
                            )
                    }

                    Button(action: saveChanges) {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Text("保存")
                                    .font(.headline)
                                    .fontWeight(.semibold)
                            }
                        }
                        .foregroundColor(textColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.medium)
                                .fill(editedTitle.isEmpty ? themeManager.currentTheme.secondaryText : themeManager.currentTheme.info)
                                .shadow(color: themeManager.currentTheme.info.opacity(0.3), radius: 8, x: 0, y: 4)
                        )
                    }
                    .disabled(isSaving || editedTitle.isEmpty)
                }
                .padding(.top, 10)
            }
            .padding(24)
            // iPad・Mac の広い画面では、入力欄を読みやすい幅にそろえる（iPhone では何もしない）
            .readableWidth(WideLayout.formWidth)
        }
    }

    // MARK: - Header Image (View Mode)
    // MARK: - Header (写真なし)
    /// 写真がない場合は暗いスクリムをかけた擬似的な写真枠ではなく、
    /// テーマ色ベースの明るいヘッダーにして写真追加への導線を置く
    private var noPhotoHeaderView: some View {
        let category = PlaceCategoryManager.shared.category(for: place.categoryId)
        let mainColor = themeManager.currentTheme.xprimary
        let baseColor: Color = colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : themeManager.currentTheme.backgroundLight

        return ZStack(alignment: .bottomTrailing) {
            LinearGradient(
                colors: [mainColor.opacity(colorScheme == .dark ? 0.35 : 0.22), baseColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 背景の飾りとしてカテゴリーアイコンを大きく薄く置く
            Image(systemName: category.icon)
                .font(.system(size: 150))
                .foregroundColor(mainColor.opacity(0.10))
                .offset(x: 40, y: 30)
                .clipped()

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    // カテゴリーの色は一覧・地図と揃える
                    ZStack {
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .fill(
                                LinearGradient(
                                    colors: [category.color, category.color.opacity(0.65)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 40, height: 40)
                            .shadow(color: category.color.opacity(0.35), radius: 5, x: 0, y: 3)
                        Image(systemName: category.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(ThemePreset.readableText(on: category.color))
                    }

                    Text(category.name)
                        .font(.caption.weight(.bold))
                        .foregroundColor(category.color)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(category.color.opacity(0.14), in: Capsule())
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(place.title)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundColor(textColor)
                        .lineLimit(2)

                    if let address = place.address {
                        HStack(spacing: 6) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.subheadline)
                            Text(address)
                                .font(.subheadline)
                                .lineLimit(2)
                        }
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                }

                // 未購入のときだけ出る
                DeviceOnlyPhotoNote()

                Button(action: {
                    enterEditMode()
                    showImagePicker = true
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "camera.fill")
                            .font(.caption)
                        Text("写真を追加")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(mainColor, in: Capsule())
                    .shadow(color: mainColor.opacity(0.35), radius: 6, x: 0, y: 3)
                }
                .buttonStyle(PlainButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            // 下の中身と同じ幅にそろえる（iPhone では何もしない）
            .readableWidth()
        }
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var headerImageView: some View {
        ZStack(alignment: .bottomLeading) {
            // Background Image
            if let image = displayImage {
                // 高さだけを付けると、横長の写真で幅が画面より大きくなり画面が押し広げられる。枠に重ねて切る
                Color.clear
                    .frame(maxHeight: .infinity)
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
            } else {
                Rectangle()
                    .fill(
                        LinearGradient(
                            gradient: Gradient(colors: [
                                themeManager.currentTheme.accent1.opacity(0.6),
                                themeManager.currentTheme.accent1.opacity(0.3)
                            ]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(maxHeight: .infinity)
                    .overlay(
                        Image(systemName: PlaceCategoryManager.shared.category(for: place.categoryId).icon)
                            .font(.system(size: 80))
                            .foregroundColor(themeManager.currentTheme.accent2.opacity(0.5))
                    )
            }

            // Gradient Overlay for better text readability
            LinearGradient(
                gradient: Gradient(colors: [
                    Color.black.opacity(0),
                    Color.black.opacity(0.7)
                ]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 150)
            .frame(maxHeight: .infinity, alignment: .bottom)

            // Title and Address Overlay
            VStack(alignment: .leading, spacing: 8) {
                Text(place.title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: Color.black.opacity(0.3), radius: 4, x: 0, y: 2)

                if let address = place.address {
                    HStack(spacing: 6) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.subheadline)

                        Text(address)
                            .font(.subheadline)
                            .lineLimit(2)
                    }
                    .foregroundColor(.white.opacity(0.9))
                    .shadow(color: Color.black.opacity(0.3), radius: 4, x: 0, y: 2)
                }
            }
            .padding(24)
            // 文字は下の中身と同じ幅にそろえる（写真は窓いっぱい。iPhone では何もしない）
            .readableWidth(alignment: .bottomLeading)
        }
        // iPad・Mac の広い画面では、幅に合わせて高くする（iPhone は 250pt のまま）
        .adaptiveHeroHeight(250)
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .stroke(
                    LinearGradient(
                        gradient: Gradient(colors: colorScheme == .dark ? [themeManager.currentTheme.accent2.opacity(0.5), themeManager.currentTheme.accent2.opacity(0.2)] : [themeManager.currentTheme.accent1.opacity(0.5), themeManager.currentTheme.accent1.opacity(0.2)]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
            )
        )
    }

    // MARK: - Header Image (Edit Mode)
    private var editHeaderImageView: some View {
        ZStack {
            if let image = displayImage {
                // 高さだけを付けると、横長の写真で幅が画面より大きくなり画面が押し広げられる。枠に重ねて切る
                Color.clear
                    .frame(height: 200)
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
            } else {
                Rectangle()
                    .fill(
                        LinearGradient(
                            gradient: Gradient(colors: [
                                themeManager.currentTheme.accent1.opacity(0.6),
                                themeManager.currentTheme.accent1.opacity(0.3)
                            ]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: 200)
                    .overlay(
                        Image(systemName: PlaceCategoryManager.shared.category(for: editedCategoryId).icon)
                            .font(.system(size: 80))
                            .foregroundColor(.white.opacity(0.3))
                    )
            }

            // Change Photo Button
            Button(action: {
                showImagePicker = true
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                        .font(.body)
                    Text("写真を変更")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.6))
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.3), lineWidth: 1)
                        )
                )
                .shadow(color: Color.black.opacity(0.3), radius: 8, x: 0, y: 4)
            }
        }
        .cornerRadius(AppRadius.large)
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
    }

    // MARK: - ネットで検索

    /// 場所の名前をそのまま検索にかける。
    ///
    /// 保存してあるのは名前・座標・メモだけで、営業時間も口コミも持っていない。
    /// 「ここ何時までだっけ」を調べるのに、名前をコピーして
    /// ブラウザに貼り直す手間が要っていた。
    ///
    /// 検索語は**名前だけ**にしてある。住所を足すと絞り込みすぎて、
    /// 引っ越した店や施設が見つからなくなる
    /// まだ終わっていない旅行（近い順）。行きたい場所を足す先
    private var upcomingTrips: [TravelPlan] {
        let today = Calendar.current.startOfDay(for: Date())
        return travelVM.travelPlans
            .filter { $0.endDate >= today }
            .sorted { $0.startDate < $1.startDate }
    }

    private var addToTripButton: some View {
        let tint = ThemePreset.readableTint(themeManager.currentTheme.actionFill,
                                            on: themeManager.currentTheme.backgroundLight)
        return VStack(alignment: .leading, spacing: 6) {
            Menu {
                if upcomingTrips.isEmpty {
                    Text("これからの旅行がありません")
                }
                ForEach(upcomingTrips) { trip in
                    Button {
                        toggleWish(in: trip)
                    } label: {
                        let title = "\(trip.title)（\(Self.tripDateText(trip.startDate))〜）"
                        if trip.hasWishPlace(from: place) {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "star")
                        .font(.subheadline.weight(.semibold))
                    Text("旅行の行きたい場所に追加")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.bold))
                }
                .foregroundColor(tint)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: themeManager.currentTheme.radius(.medium),
                                     style: .continuous)
                        .fill(themeManager.currentTheme.actionFill.opacity(0.10))
                )
            }
            if let addedToTripMessage {
                Text(addedToTripMessage)
                    .font(.caption)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
        }
    }

    /// その旅行の行きたい場所に足す。もう足してあれば外す
    private func toggleWish(in trip: TravelPlan) {
        guard let userId = authVM.userId else { return }
        var updated = trip
        if updated.hasWishPlace(from: place) {
            updated.wishPlaces.removeAll { $0.sourcePlaceId == place.id }
            addedToTripMessage = String(localized: "「\(trip.title)」の行きたい場所から外しました")
        } else {
            updated.addWishPlaces([place], addedBy: userId)
            addedToTripMessage = String(localized: "「\(trip.title)」の行きたい場所に追加しました。旅行の地図タブに ☆ で出ます")
        }
        travelVM.update(updated, userId: userId)
    }

    private static func tripDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M/d", template: "Md")
        return formatter.string(from: date)
    }

    /// 座標がある場所か（手で作った場所などは 0,0 のことがある）
    private var hasCoordinate: Bool { place.latitude != 0 || place.longitude != 0 }

    private var mapDestination: MapDestination {
        MapDestination(name: place.title, coordinate: place.coordinate)
    }

    /// Google マップで見る・経路案内（4.0）
    private var mapAppButtons: some View {
        let tint = ThemePreset.readableTint(themeManager.currentTheme.actionFill,
                                            on: themeManager.currentTheme.backgroundLight)
        return HStack(spacing: 8) {
            // NAVER Map にしている人には NAVER Map で（4.4）。ほかは今までどおり Google マップ
            let usesNaver = MapNavigator.preference == .naver
            Button {
                if let url = MapNavigator.placeURL(for: mapDestination, in: usesNaver ? .naver : .google) {
                    UIApplication.shared.open(url)
                }
            } label: {
                mapAppLabel(usesNaver ? String(localized: "NAVER Map で見る") : String(localized: "Google マップで見る"),
                            systemImage: "mappin.and.ellipse", tint: tint)
            }
            Button {
                routeDestination = mapDestination
            } label: {
                mapAppLabel(String(localized: "経路案内"), systemImage: "arrow.triangle.turn.up.right.diamond", tint: tint)
            }
        }
        .buttonStyle(.plain)
    }

    private func mapAppLabel(_ title: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(tint)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: themeManager.currentTheme.radius(.medium), style: .continuous)
                .stroke(tint.opacity(0.35), lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private var webSearchButton: some View {
        Button {
            webSearchURL = Self.searchURL(for: place.title)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline.weight(.semibold))

                Text("「\(place.title)」を検索")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.bold))
            }
            .foregroundColor(ThemePreset.readableTint(
                themeManager.currentTheme.actionFill,
                on: themeManager.currentTheme.backgroundLight
            ))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: themeManager.currentTheme.radius(.medium),
                                 style: .continuous)
                    .fill(themeManager.currentTheme.actionFill.opacity(0.10))
            )
        }
        .buttonStyle(.plain)
        // 名前が空の場所は検索しても意味がないので出さない
        .opacity(place.title.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : 1)
        .disabled(place.title.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    /// 検索エンジンに渡すURL。記号や日本語が入るので必ずエスケープする
    private static func searchURL(for query: String) -> URL? {
        let encoded = query.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics
        ) ?? ""
        return URL(string: "https://www.google.com/search?q=\(encoded)")
    }

    // MARK: - Gradient Separator
    private var gradientSeparator: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color.clear,
                        textColor.opacity(0.6),
                        Color.clear
                    ]),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1)
            .padding(.vertical, 20)
    }

    // MARK: - Category Tag
    private var categoryTag: some View {
        HStack(spacing: 8) {
            Image(systemName: PlaceCategoryManager.shared.category(for: place.categoryId).icon)
                .font(.caption)
            Text(PlaceCategoryManager.shared.category(for: place.categoryId).name)
                .font(.subheadline.weight(.semibold))
        }
        .foregroundColor(xtextColor)
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(textColor)
        )
        .shadow(color: textColor.opacity(0.3), radius: 4, x: 0, y: 2)
    }

    // MARK: - Notes Section
    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "note.text")
                    .font(.headline)
                    .foregroundColor(textColor)
                Text("メモ")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(textColor)
            }

            if let notes = place.notes, !notes.isEmpty {
                Text(notes)
                    .font(.body)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("メモがありません")
                    .font(.body)
                    .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.5))
                    .italic()
            }

            if let link = place.linkURL, !link.isEmpty {
                LinkChip(rawURL: link, tint: themeManager.currentTheme.xprimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }


    // MARK: - Street View Section
    private var streetViewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "eye.circle.fill")
                    .font(.headline)
                    .foregroundColor(textColor)
                Text("ストリートビュー")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(textColor)
            }

            if let scene = lookAroundScene {
                LookAroundPreview(
                    initialScene: scene,
                    allowsNavigation: true,
                    showsRoadLabels: true,
                    pointsOfInterest: .all,
                    badgePosition: .topLeading
                )
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 6) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.caption)
                        Text(place.title)
                            .font(.caption.weight(.medium))
                    }
                    .foregroundColor(colorScheme == .dark ? .white : .black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(12)
                }
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("Street Viewを読み込み中...")
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 200)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.large)
                        .fill(Color(.tertiarySystemBackground))
                )
            }
        }
    }

    // MARK: - Map Section
    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "map.circle.fill")
                    .font(.headline)
                    .foregroundColor(textColor)
                Text("マップ")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(textColor)
            }

            Map(position: .constant(.region(MKCoordinateRegion(
                center: place.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            )))) {
                Marker(place.title, coordinate: place.coordinate)
                    .tint(themeManager.currentTheme.accent1)
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.large))
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.caption)
                    Text(place.title)
                        .font(.caption.weight(.medium))
                }
                .foregroundColor(colorScheme == .dark ? .white : .black)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .padding(12)
            }
        }
    }

    // MARK: - Visit Date Section
    private var visitDateSection: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.circle.fill")
                .font(.headline)
                .foregroundColor(textColor)

            VStack(alignment: .leading, spacing: 4) {
                Text("訪問日")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(textColor)

                if let visitedAt = place.visitedAt {
                    Text(visitedAt.japaneseYearMonthDay())
                        .font(.subheadline)
                        .foregroundColor(textColor)
                } else {
                    Text("いつか行きたい")
                        .font(.subheadline)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
            }

            Spacer()
        }
    }

    // MARK: - Edit Mode Functions
    private func enterEditMode() {
        editedTitle = place.title
        editedNotes = place.notes ?? ""
        editedLinkURL = place.linkURL ?? ""
        editedCategoryId = place.categoryId
        editedVisitedAt = place.visitedAt ?? Date()
        editedHasVisitDate = place.visitedAt != nil
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            isEditMode = true
        }
    }

    private func cancelEdit() {
        selectedImage = nil
        displayImage = loadImageFromLocal()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            isEditMode = false
        }
    }

    private func saveChanges() {
        guard !editedTitle.isEmpty else { return }

        isSaving = true

        // 画像を保存（選択されている場合）
        if let image = selectedImage {
            // 即座にUIを更新
            displayImage = image

            saveImageLocally(image) { result in
                switch result {
                case .success(let fileName):
                    updatePlaceData(with: fileName)
                case .failure(let error):
                    handleSaveError(error)
                }
            }
        } else {
            updatePlaceData(with: place.localPhotoFileName)
        }
    }

    private func updatePlaceData(with localFileName: String?) {
        var updatedPlace = place
        updatedPlace.title = editedTitle
        updatedPlace.notes = editedNotes.isEmpty ? nil : editedNotes
        updatedPlace.linkURL = editedLinkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : editedLinkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        updatedPlace.categoryId = editedCategoryId
        updatedPlace.visitedAt = editedHasVisitDate ? editedVisitedAt : nil
        updatedPlace.localPhotoFileName = localFileName


        // 即座にUIを更新
        place = updatedPlace
        selectedImage = nil
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            isEditMode = false
        }

        // Core Dataに保存
        Task { @MainActor in
            guard let userId = authVM.userId else {
                isSaving = false
                return
            }

            placesVM.update(updatedPlace, userId: userId, image: nil)
            isSaving = false
        }
    }

    private func handleSaveError(_ error: Error) {
        DispatchQueue.main.async {
            isSaving = false
            alertMessage = String(localized: "保存に失敗しました: \(error.localizedDescription)")
            showAlert = true
        }
    }

    // MARK: - Image Storage Functions
    private func saveImageLocally(_ image: UIImage, completion: @escaping (Result<String, Error>) -> Void) {
        guard let imageData = image.storedPhotoData() else {
            completion(.failure(NSError(domain: "PlaceDetailView", code: -1, userInfo: [NSLocalizedDescriptionKey: String(localized: "画像データの変換に失敗しました")])))
            return
        }

        let fileName = "place_\(place.id ?? UUID().uuidString).jpg"

        do {
            try FileManager.saveImageDataToDocuments(data: imageData, named: fileName)
            completion(.success(fileName))
        } catch {
            completion(.failure(error))
        }
    }

    private func loadLocalImage() {
        displayImage = loadImageFromLocal()
    }

    private func loadImageFromLocal() -> UIImage? {

        guard let fileName = place.localPhotoFileName else {
            return nil
        }

        if let image = FileManager.documentsImage(named: fileName) {
            return image
        } else {
            return nil
        }
    }

    // MARK: - Helper Functions
    private func loadLookAroundScene() async {
        guard place.latitude != 0 || place.longitude != 0 else { return }
        lookAroundScene = nil
        do {
            let request = MKLookAroundSceneRequest(coordinate: place.coordinate)
            lookAroundScene = try await request.scene
        } catch {
        }
    }

    private func isBackgroundDark() -> Bool {
        let bgColor = colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight
        // UIColorに変換して輝度を計算
        let uiColor = UIColor(bgColor)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)

        // 輝度を計算 (0.0 = 黒, 1.0 = 白)
        let luminance = 0.299 * red + 0.587 * green + 0.114 * blue

        // 輝度が0.5未満なら暗い背景
        return luminance < 0.5
    }
}

#Preview {
    NavigationStack {
        PlaceDetailView(
            place: VisitedPlace(
                title: "Munich",
                notes: "Beautiful city center with amazing architecture and history.", latitude: 48.1351, longitude: 11.5820, visitedAt: Date(), address: "Marienplatz 1, 80331 München", categoryId: "hotel"
            )
        )
    }
    .environmentObject(TravelPlanViewModel())
}
