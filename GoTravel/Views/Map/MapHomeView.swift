import Foundation
import SwiftUI
import MapKit
import Combine

extension CLLocationCoordinate2D {
    static let tokyoStation = CLLocationCoordinate2D(latitude: 35.6812, longitude: 139.7671)
}

// MARK: - Location Manager
class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    /// 一度だけ現在地を取りたい場面（「現在地から探す」など）で使う
    @Published var currentLocation: CLLocationCoordinate2D?
    @Published var didFailToLocate = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        authorizationStatus = manager.authorizationStatus
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    /// 現在地を1回だけ取得する。許可がまだなら先に許可を求める
    func requestCurrentLocation() {
        didFailToLocate = false

        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            didFailToLocate = true
        default:
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus

        // 許可した直後に取得を続ける。拒否ならその場で諦める
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .restricted, .denied:
            didFailToLocate = true
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        currentLocation = locations.last?.coordinate
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        didFailToLocate = true
    }
}

struct MapHomeView: View {
    /// 経路案内の行き先。開くアプリはプロフィールの設定に従う（`mapNavigation`）
    @State private var navigationTarget: MapDestination?
    @EnvironmentObject var auth: AuthViewModel
    /// 旅行中・これからの旅行の行き先のあたりも探すため（3.4）
    @EnvironmentObject var travelPlanViewModel: TravelPlanViewModel
    @StateObject private var vm = PlacesViewModel()
    @StateObject private var locationManager = LocationManager()
    @ObservedObject var themeManager = ThemeManager.shared

    @State private var inputText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var location: CLLocationCoordinate2D = .tokyoStation
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 36.2048, longitude: 138.2529),
        span: MKCoordinateSpan(latitudeDelta: 10, longitudeDelta: 10)
    ))
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var selectedResult: MKMapItem?
    /// 地図の上で押したもの（検索結果のピン、または地図に初めから出ている施設）
    @State private var mapSelection: MapSelection<MKMapItem>?
    @State private var showingSaveSheet: Bool = false
    @State private var isSearching = false
    @State private var hasLoadedPlaces = false

    /// 長押しで場所を追加する導線。場所保存タブの地図と同じ処理を使う
    @StateObject private var placePicker = MapPlacePicker()

    var body: some View {
        MapReader { proxy in
            mapBody(proxy: proxy)
                .sheet(isPresented: $placePicker.isPresentingSheet, onDismiss: { placePicker.clearPin() }) {
                    if let coordinate = placePicker.coordinate {
                        SavePlaceView(vm: {
                            let saveVM = SavePlaceViewModel(coord: coordinate, placesVM: vm)
                            saveVM.title = placePicker.title
                            return saveVM
                        }())
                        .environmentObject(auth)
                    }
                }
        }
    }

    private func mapBody(proxy: MapProxy) -> some View {
        Map(position: $position, selection: $mapSelection) {
            // 現在地の青い点。
            //
            // **中身を渡してはいけない。** 渡すと標準の青い点がそれに
            // 置き換わる。以前はここで `EmptyView()` を返していたため、
            // 現在地が画面上に何も描かれていなかった
            // （座標を横流しするためだけに使われていた）。
            // 座標は `locationManager` から受け取るようにした
            UserAnnotation()

            // 検索結果マーカー（赤）
            ForEach(searchResults, id: \.self) { result in
                Marker(item: result)
                    .tint(themeManager.currentTheme.error)
                    .tag(MapSelection(result))
            }

            // 長押しで立てたピン
            droppedPinContent(at: placePicker.coordinate, color: themeManager.currentTheme.success)

            // 保存済み場所マーカー（赤+カテゴリーアイコン）
            ForEach(vm.places) { place in
                Annotation(place.title, coordinate: place.coordinate) {
                    ZStack {
                        Circle()
                            .fill(themeManager.currentTheme.error.opacity(0.9))
                            .frame(width: 36, height: 36)
                            .shadow(color: themeManager.currentTheme.error.opacity(0.5), radius: 4, x: 0, y: 2)
                        Image(systemName: PlaceCategoryManager.shared.category(for: place.categoryId).icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .longPressToDropPin(proxy: proxy, picker: placePicker)
        .safeAreaInset(edge: .top) {
            searchBarView
        }
        .safeAreaInset(edge: .bottom) {
            if let selectedResult {
                selectedResultDetailView(selectedResult)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if searchResults.isEmpty {
                LongPressHintLabel()
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: selectedResult != nil)
        // 地図の施設（羽田空港など）を押したら、検索結果を押したのと同じ案内（経路・保存）を出す
        .onChange(of: mapSelection) { _, selection in
            if let value = selection?.value {
                selectedResult = value
            } else if let feature = selection?.feature {
                Task { selectedResult = await MapFeatureLookup.mapItem(for: feature) }
            } else {
                selectedResult = nil
            }
        }
        .onChange(of: selectedResult) { _, result in
            if result == nil { mapSelection = nil }
        }
        .onMapCameraChange { context in
            visibleRegion = context.region
        }
        .sheet(isPresented: $showingSaveSheet, onDismiss: {
            selectedResult = nil
        }) {
            if let result = selectedResult {
                SavePlaceView(vm: {
                    let saveVM = SavePlaceViewModel(coord: result.placemark.coordinate, placesVM: vm)
                    saveVM.title = result.name ?? ""
                    saveVM.address = AddressLookup.format(result.placemark.postalAddress)
                    return saveVM
                }())
                .environmentObject(auth)
            }
        }
        .navigationTitle("マップ")
        // 「この付近を検索」の基準に使う。地図を動かしていなければ現在地から探す
        .onChange(of: locationManager.currentLocation?.latitude) { _, _ in
            if let coordinate = locationManager.currentLocation {
                location = coordinate
            }
        }
        .onAppear {
            // 許可を求めるだけでなく、取得までやる。
            // `requestPermission()` は許可済みの再訪で何も起こさないため、
            // 2回目以降に現在地が入らなかった
            locationManager.requestCurrentLocation()
            if !hasLoadedPlaces, let userId = auth.userId {
                vm.setupFetchedResultsController(userId: userId)
                hasLoadedPlaces = true
            }
        }
    }

    // MARK: - Search Bar
    private var searchBarView: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isSearching ? "xmark.circle.fill" : "magnifyingglass")
                    .foregroundColor(isSearching ? themeManager.currentTheme.secondaryText : themeManager.currentTheme.secondaryText)
                    .onTapGesture {
                        if isSearching {
                            inputText = ""
                            searchResults = []
                            isSearching = false
                        }
                    }

                TextField("場所を検索（例：東京タワー）", text: $inputText)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .onSubmit { performSearch() }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color(.systemBackground))
            .cornerRadius(AppRadius.large)
            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)

            if !inputText.isEmpty {
                Button(action: performSearch) {
                    Text("検索")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(themeManager.currentTheme.xprimary)
                        .cornerRadius(AppRadius.large)
                        .shadow(color: themeManager.currentTheme.xprimary.opacity(0.3), radius: 6, x: 0, y: 2)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: inputText.isEmpty)
    }

    // MARK: - Selected Result Detail Panel
    private func selectedResultDetailView(_ result: MKMapItem) -> some View {
        VStack(spacing: 0) {
            // ドラッグハンドル
            Capsule()
                .fill(Color.secondary.opacity(0.3))
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 14)

            VStack(alignment: .leading, spacing: 12) {
                // 場所名・閉じるボタン
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(result.name ?? String(localized: "名称なし"))
                            .font(.title3.weight(.bold))
                            .foregroundColor(.primary)
                            .lineLimit(2)

                        if let category = result.pointOfInterestCategory?.rawValue {
                            Text(category.replacingOccurrences(of: "MKPOICategory", with: ""))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button(action: { withAnimation { selectedResult = nil } }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(Color(.systemGray3))
                    }
                }

                // 住所
                if let address = result.placemark.title {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(themeManager.currentTheme.error)
                            .font(.body)
                        Text(address)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                // 電話・Web（コンパクト表示）
                HStack(spacing: 10) {
                    if let phoneNumber = result.phoneNumber {
                        Button {
                            if let url = URL(string: "tel:\(phoneNumber.replacingOccurrences(of: " ", with: ""))") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("電話", systemImage: "phone.fill")
                                .font(.caption.weight(.medium))
                                .foregroundColor(themeManager.currentTheme.success)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(themeManager.currentTheme.success.opacity(0.1))
                                .cornerRadius(20)
                        }
                    }

                    if let url = result.url {
                        Button { UIApplication.shared.open(url) } label: {
                            Label("Web", systemImage: "safari.fill")
                                .font(.caption.weight(.medium))
                                .foregroundColor(themeManager.currentTheme.xprimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(themeManager.currentTheme.xprimary.opacity(0.1))
                                .cornerRadius(20)
                        }
                    }

                    Spacer()
                }

                // アクションボタン
                HStack(spacing: 10) {
                    Button {
                        navigationTarget = MapDestination(result)
                    } label: {
                        Label("経路", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(themeManager.currentTheme.xprimary.opacity(0.1))
                            .foregroundStyle(themeManager.currentTheme.xprimary)
                            .cornerRadius(AppRadius.large)
                    }
                    .mapNavigation($navigationTarget)

                    Button {
                        showingSaveSheet = true
                    } label: {
                        Label("この場所を保存", systemImage: "bookmark.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(themeManager.currentTheme.xprimary)
                            .foregroundStyle(.white)
                            .cornerRadius(AppRadius.large)
                            .shadow(color: themeManager.currentTheme.xprimary.opacity(0.3), radius: 6, x: 0, y: 3)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(.background)
                .shadow(color: .black.opacity(0.12), radius: 20, x: 0, y: -4)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Search
    private func performSearch() {
        guard !inputText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isSearching = true
        Task {
            searchResults = await searchLocations(searchText: inputText)
            if let firstResult = searchResults.first {
                withAnimation {
                    position = .region(MKCoordinateRegion(
                        center: firstResult.placemark.coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                    ))
                }
            }
            inputText = ""
        }
    }

    private func searchLocations(searchText: String) async -> [MKMapItem] {
        // 施設だけに絞ると住所で検索できない（resultTypes は PlaceSearchHints で施設と住所の両方）。
        //
        // 表示中の範囲だけを対象にすると、地図を動かさない限り遠方の場所が一切ヒットしない
        // （東京を表示中に「通天閣」で0件になる）ので、中心だけ引き継いで範囲は広く取る。
        // それでも日本を映したまま韓国の住所を探すと、見つからないか日本の別の場所が出ていたので、
        // 言葉から分かる国・町と、旅行の行き先のあたりでも探す（3.4。`PlaceSearchHints`）
        let center = visibleRegion?.center ?? location
        let regions = PlaceSearchHints.regions(for: searchText, trips: travelPlanViewModel.travelPlans, around: center)
        return await PlaceSearchHints.search(searchText, in: regions)
    }
}

// MARK: - Info Chip Component
struct InfoChip: View {
    let icon: String
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption)
            Text(text)
                .font(.caption)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color)
        .cornerRadius(AppRadius.medium)
    }
}

extension CLLocationCoordinate2D: @retroactive Equatable {
    public static func == (lhs: CLLocationCoordinate2D, rhs: CLLocationCoordinate2D) -> Bool {
        return lhs.latitude == rhs.latitude && lhs.longitude == rhs.longitude
    }
}
