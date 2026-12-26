import SwiftUI
import MapKit

// MARK: - 予定を足す画面・直す画面の共通の部品（4.4.1）
//
// 2つの画面（`AddScheduleItemView`・`EditScheduleItemView`）は同じ見た目で、同じ部品をそれぞれに書いていた。
// 片方だけ直して食い違うことがあったので、同じところをここにまとめる

/// 色の決め方
struct ScheduleEditorStyle {
    let theme: ThemePreset
    let colorScheme: ColorScheme

    /// 旅行の画面の色（白黒のテーマでは黒）
    var tint: Color { theme.type == .whiteBlack ? .black : theme.primary }
    var text: Color { colorScheme == .dark ? theme.accent2 : theme.accent1 }
    var secondaryText: Color { theme.secondaryText }
    var fieldBackground: Color { colorScheme == .dark ? theme.backgroundDark : theme.backgroundLight }

    var background: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [theme.backgroundDark, theme.secondaryBackgroundDark]
                : [theme.backgroundLight, theme.secondaryBackgroundLight],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

/// 上の帯（×・題名・何日目か）
struct ScheduleEditorHeader: View {
    let title: String
    let dayNumber: Int
    let date: Date
    let style: ScheduleEditorStyle
    let onClose: () -> Void

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        formatter.locale = AppLanguage.locale
        return formatter.string(from: date)
    }

    var body: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .foregroundColor(style.text)
                    .imageScale(.medium)
                    .padding(8)
                    .background(style.text.opacity(0.1))
                    .clipShape(Circle())
            }
            .accessibilityLabel("閉じる")

            Spacer()

            VStack(spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(style.text)
                Text("Day \(dayNumber) · \(dateText)")
                    .font(.caption)
                    .foregroundColor(style.secondaryText)
            }

            Spacer()

            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(style.tint.opacity(0.15))
    }
}

/// 1区切り。
///
/// 以前はセクションごとに影付きのカードを敷いていたが、中の入力欄も箱を持つため
/// 箱が二重になっていた。面を塗るのはやめて薄い区切り線だけにする。
/// 予定計画の編集画面（`PlanDetailView.editSection`）と同じ組み
struct ScheduleEditorCard<Content: View>: View {
    let style: ScheduleEditorStyle
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)

            Rectangle()
                .fill(style.secondaryText.opacity(0.15))
                .frame(height: 1)
        }
    }
}

struct ScheduleEditorLabel: View {
    let text: String
    let icon: String
    let style: ScheduleEditorStyle

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundColor(style.tint)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(style.text)
        }
    }
}

/// 下の大きなボタン（追加・保存）
struct ScheduleEditorConfirmButton: View {
    let title: String
    let icon: String
    let isEnabled: Bool
    let style: ScheduleEditorStyle
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.headline.weight(.bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(isEnabled ? style.tint : style.secondaryText)
                    .shadow(color: style.tint.opacity(isEnabled ? 0.4 : 0), radius: 8, x: 0, y: 4)
            )
            .animation(.easeInOut(duration: 0.2), value: isEnabled)
        }
        .disabled(!isEnabled)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 32)
        .background(.ultraThinMaterial)
    }
}

/// 予定の名前
struct ScheduleTitleSection: View {
    @Binding var title: String
    let isMove: Bool
    /// 移動で名前を空けたときに付く名前（「梅田 → 京都」）
    let defaultMoveTitle: String
    let style: ScheduleEditorStyle
    /// タイトルを一度でも書き換えたか。開いたときから赤くすると間違えたように見えるので、
    /// 一度入れてから消したときだけ赤くする（3.8）
    @State private var isTouched = false

    var body: some View {
        ScheduleEditorCard(style: style) {
            VStack(alignment: .leading, spacing: 10) {
                ScheduleEditorLabel(text: isMove ? String(localized: "名前（任意）") : String(localized: "タイトル"),
                                    icon: "text.alignleft", style: style)
                TextField(isMove ? String(localized: "例：\(defaultMoveTitle)") : String(localized: "例：浅草寺観光、ランチ"), text: $title)
                    .font(.body)
                    .foregroundColor(style.text)
                    .padding(14)
                    .background(style.fieldBackground)
                    .cornerRadius(AppRadius.medium)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(isTouched && title.isEmpty && !isMove ? style.theme.error.opacity(0.4) : style.tint.opacity(0.3),
                                    lineWidth: 1.5)
                    )
                    .onChange(of: title) { _, _ in isTouched = true }
            }
        }
    }
}

/// メモとリンク
struct ScheduleNotesAndLinkFields: View {
    @Binding var notes: String
    @Binding var linkURL: String
    let style: ScheduleEditorStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "note.text")
                    .foregroundColor(style.tint.opacity(0.7))
                    .frame(width: 24)
                Text("メモ")
                    .font(.subheadline)
                    .foregroundColor(style.text)
            }
            ZStack(alignment: .topLeading) {
                if notes.isEmpty {
                    Text("メモを入力…")
                        .foregroundColor(style.secondaryText.opacity(0.5))
                        .font(.body)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                }
                TextEditor(text: $notes)
                    .resetFormMargins()
                    .font(.body)
                    .frame(minHeight: 80)
                    .foregroundColor(style.text)
                    .scrollContentBackground(.hidden)
            }
            .padding(12)
            .background(style.fieldBackground)
            .cornerRadius(AppRadius.medium)
        }

        Divider()

        HStack(spacing: 12) {
            Image(systemName: "link")
                .foregroundColor(style.tint.opacity(0.7))
                .frame(width: 24)
            TextField("https://example.com", text: $linkURL)
                .keyboardType(.URL)
                .autocapitalization(.none)
                .foregroundColor(style.text)
        }
        .padding(14)
        .background(style.fieldBackground)
        .cornerRadius(AppRadius.medium)
    }
}

// MARK: - 場所

/// 予定に付ける場所。名前だけ（地図で選んでいない）のこともある
struct ScheduleEditorPlace: Equatable {
    var name: String?
    var latitude: Double?
    var longitude: Double?
    /// 保存する住所。緯度・経度から作り直した場所の「住所」は端末の地域の国名になることがあるので、
    /// 選んだときのものだけを持つ（`ScheduleItem.address` の注意）
    var address: String?

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(name: String?, coordinate: CLLocationCoordinate2D?, address: String?) {
        self.name = name
        latitude = coordinate?.latitude
        longitude = coordinate?.longitude
        self.address = address
    }

    /// 予定に入っている場所。無ければ nil
    init?(item: ScheduleItem) {
        let name = item.location.flatMap { $0.isEmpty ? nil : $0 }
        let hasCoordinate = item.latitude != nil && item.longitude != nil
        guard name != nil || hasCoordinate else { return nil }
        self.name = name
        latitude = hasCoordinate ? item.latitude : nil
        longitude = hasCoordinate ? item.longitude : nil
        address = hasCoordinate ? item.address : nil
    }
}

/// 場所の欄と、選び方（検索履歴・保存した場所・地図）の画面
struct ScheduleLocationSection: View {
    @Binding var place: ScheduleEditorPlace?
    let searchRegion: MKCoordinateRegion
    let style: ScheduleEditorStyle

    @EnvironmentObject private var authVM: AuthViewModel
    @StateObject private var locationHistory = LocationHistoryManager.shared
    @State private var showsMethods = false
    @State private var showsMap = false
    @State private var showsHistory = false
    @State private var showsSavedPlaces = false

    var body: some View {
        ScheduleEditorCard(style: style) {
            VStack(alignment: .leading, spacing: 10) {
                ScheduleEditorLabel(text: String(localized: "場所（任意）"), icon: "mappin.circle.fill", style: style)
                if let place {
                    selectedRow(place)
                } else {
                    searchButton
                }
            }
        }
        .sheet(isPresented: $showsMethods) {
            methodSheet
                .presentationDetents([.height(300)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsHistory) { historyPicker }
        .sheet(isPresented: $showsSavedPlaces) {
            SavedPlacePickerView(accentColor: style.tint, onSelect: apply)
                .environmentObject(authVM)
        }
        // 地図で探す。地図に出ている施設を押しても、長押しでピンを立てても選べる（`MapPlaceSearchView`）
        .fullScreenCover(isPresented: $showsMap) {
            MapPlaceSearchView(title: String(localized: "地図から検索"), startRegion: searchRegion, accent: style.tint) { picked in
                place = ScheduleEditorPlace(name: picked.name, coordinate: picked.coordinate, address: picked.address)
            }
        }
    }

    private func selectedRow(_ selected: ScheduleEditorPlace) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.circle.fill")
                .foregroundColor(style.tint)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(selected.name ?? String(localized: "場所"))
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(style.text)
                if let address = selected.address {
                    Text(address)
                        .font(.caption)
                        .foregroundColor(style.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button(action: { place = nil }) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(style.secondaryText)
            }
            .accessibilityLabel("場所を外す")
        }
        .padding(14)
        .background(style.fieldBackground)
        .cornerRadius(AppRadius.medium)
    }

    private var searchButton: some View {
        Button(action: { showsMethods = true }) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(style.tint.opacity(0.7))
                    .frame(width: 24)
                Text("場所を検索")
                    .font(.subheadline)
                    .foregroundColor(style.secondaryText)
                Spacer()
                if !locationHistory.history.isEmpty {
                    Text("\(locationHistory.history.count)件の履歴")
                        .font(.caption2)
                        .foregroundColor(style.tint.opacity(0.7))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(style.tint.opacity(0.08))
                        .clipShape(Capsule())
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(style.secondaryText.opacity(0.5))
            }
            .padding(14)
            .background(style.fieldBackground)
            .cornerRadius(AppRadius.medium)
            .overlay(RoundedRectangle(cornerRadius: AppRadius.medium).stroke(style.tint.opacity(0.2), lineWidth: 1))
        }
    }

    // MARK: 選び方

    private var methodSheet: some View {
        VStack(spacing: 0) {
            Text("場所の選択方法")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(style.secondaryText)
                .padding(.top, 8)
                .padding(.bottom, 16)

            VStack(spacing: 10) {
                methodButton(icon: "clock.arrow.circlepath", title: String(localized: "検索履歴から"),
                             subtitle: locationHistory.history.isEmpty
                                ? String(localized: "履歴はまだありません")
                                : String(localized: "最近選んだ\(locationHistory.history.count)件の場所"),
                             isDisabled: locationHistory.history.isEmpty) { showsHistory = true }
                methodButton(icon: "mappin.and.ellipse", title: String(localized: "保存した場所から"),
                             subtitle: String(localized: "「場所保存」に貯めた場所を使う")) { showsSavedPlaces = true }
                methodButton(icon: "map.fill", title: String(localized: "地図から検索"),
                             subtitle: String(localized: "キーワードで場所を検索して選択")) { showsMap = true }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 20)
        .background(style.colorScheme == .dark ? style.theme.secondaryBackgroundDark : style.theme.backgroundLight)
    }

    private func methodButton(icon: String, title: String, subtitle: String, isDisabled: Bool = false,
                              open: @escaping () -> Void) -> some View {
        Button {
            showsMethods = false
            // シートの上にシートを重ねないよう、閉じ終わってから開く
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: open)
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppRadius.medium)
                        .fill(style.tint.opacity(isDisabled ? 0.06 : 0.12))
                        .frame(width: 46, height: 46)
                    Image(systemName: icon)
                        .font(.system(size: 20))
                        .foregroundColor(isDisabled ? style.secondaryText : style.tint)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(isDisabled ? style.secondaryText : style.text)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(style.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(style.secondaryText.opacity(0.4))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(style.colorScheme == .dark ? style.theme.secondaryBackgroundDark : style.theme.secondaryBackgroundLight)
                    .shadow(color: style.theme.effectiveShadow, radius: 4, x: 0, y: 2)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1)
    }

    // MARK: 検索履歴

    private var historyPicker: some View {
        NavigationStack {
            ZStack {
                style.fieldBackground.ignoresSafeArea()

                if locationHistory.history.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 44))
                            .foregroundColor(style.secondaryText.opacity(0.4))
                        Text("検索履歴がありません")
                            .font(.subheadline)
                            .foregroundColor(style.secondaryText)
                    }
                } else {
                    List {
                        ForEach(locationHistory.history) { entry in
                            Button {
                                place = ScheduleEditorPlace(
                                    name: entry.name,
                                    coordinate: CLLocationCoordinate2D(latitude: entry.latitude, longitude: entry.longitude),
                                    address: entry.address)
                                showsHistory = false
                            } label: {
                                historyRow(entry)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .onDelete { indexSet in
                            indexSet.map { locationHistory.history[$0] }.forEach(locationHistory.delete)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("検索履歴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("閉じる") { showsHistory = false }
                        .foregroundColor(style.tint)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !locationHistory.history.isEmpty {
                        Button("履歴を削除") { locationHistory.clear() }
                            .foregroundColor(style.theme.error)
                    }
                }
            }
        }
    }

    private func historyRow(_ entry: LocationHistoryManager.LocationHistoryItem) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(style.tint.opacity(0.12))
                    .frame(width: 38, height: 38)
                Image(systemName: "mappin.circle.fill")
                    .foregroundColor(style.tint)
                    .font(.system(size: 18))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(style.text)
                if let address = entry.address {
                    Text(address)
                        .font(.caption)
                        .foregroundColor(style.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
    }

    /// 保存済みの場所を使う。次から検索履歴にも出るよう、履歴にも記録する
    private func apply(_ saved: VisitedPlace) {
        place = ScheduleEditorPlace(name: saved.title, coordinate: saved.coordinate, address: saved.address)
        locationHistory.add(name: saved.title, address: saved.address,
                            latitude: saved.coordinate.latitude, longitude: saved.coordinate.longitude)
    }
}
