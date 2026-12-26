import Foundation
import SwiftUI
import WeatherKit
import MapKit

// EnjoyWorldView -> TravelPlanの詳細画面
struct TravelPlanDetailView: View {

    /// 写真の高さ。スクロール量の判定でも同じ値を使う
    /// 写真の高さ。3.1 で大きくした（写真を主役に、下の面が写真に少し重なる形）
    static let headerHeight: CGFloat = 300
    /// 写真の下に重ねる、角の丸い面の高さ（この分、写真の文字を上げる）
    static let headerSheetLip: CGFloat = 26

    /// タブバーの高さ。全タブで同じ高さ・同じ位置になるよう固定する
    static let tabBarHeight: CGFloat = 46

    /// ピンを押して予定へ送るときの寄せ先。
    ///
    /// `.center` だと、貼り付いている地図とDayタブの高さを考えないため、
    /// 1つ目の予定がその裏に少しだけ隠れてしまう。
    /// anchor は「行のその割合の点」を「枠のその割合の位置」に合わせる指定なので、
    /// 貼り付いている帯の下端より少し下を指す割合を渡す
    var focusedItemAnchor: UnitPoint {
        guard scrollViewportHeight > 0 else { return .center }
        let pinnedBottom = topSafeAreaInset + Self.tabBarHeight + pinnedHeaderFrame.height
        let ratio = (pinnedBottom + 40) / scrollViewportHeight
        // 帯が画面の大半を占める小さい端末では、下に寄せすぎないようにする
        return UnitPoint(x: 0.5, y: min(max(ratio, 0.5), 0.85))
    }

    /// 写真が上に隠れているかどうか。
    /// 隠れているあいだだけ、戻るボタンをタブバーに出しステータスバーを覆う
    var isChromeCompact: Bool { isHeaderCollapsed }

    /// ステータスバーの高さ。覆いを高さゼロで置くと何も描画されないため、
    /// 実際の値を取って明示的に埋める
    var topSafeAreaInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .keyWindow?.safeAreaInsets.top ?? 0
    }

    /// 写真の下で切り替える画面。増やすときはここに1つ足す
    enum DetailTab: String, CaseIterable, Identifiable {
        case schedule = "日程"
        case map = "地図"
        // 持ち物・お土産・やりたいことをまとめて出すので「リスト」にした
        case packing = "リスト"
        case reservation = "予約確認"
        case budget = "費用"

        var id: String { rawValue }
    }

    // MARK: - View State
    enum ViewState {
        case loading
        case loaded(TravelPlan)
    }

    // MARK: - Properties
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.horizontalSizeClass) var horizontalSizeClass

    /// iPad・Mac の広い画面か（iPhone では横向きでも false）
    var isWideLayout: Bool {
        WideLayout.isPadOrMac && horizontalSizeClass == .regular
    }

    /// 画面の幅。広い画面で写真の高さを決めるのに使う
    @State var screenWidth: CGFloat = 0

    /// 実際に使う写真の高さ。
    /// iPad・Mac の広い画面では、写真は窓いっぱいの幅のまま、幅に合わせて高くする（横 2.6：縦 1 くらい、300〜480pt）。
    /// 窓いっぱいの幅に 300pt の高さのままだと、細長く切り抜かれて写真がひどく拡大されて見えていた。
    /// （写真を中身と同じ幅の箱に入れる形も試したが、左右に背景が見えて表紙らしくなかった）
    /// iPhone では今までどおり `headerHeight`（300pt）
    var headerHeight: CGFloat {
        guard isWideLayout, screenWidth > 0 else { return Self.headerHeight }
        return min(max(screenWidth / 2.6, Self.headerHeight), 480)
    }
    @EnvironmentObject var viewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @State var selectedDay: Int = 1
    /// 旅行中に開いたとき、今日の日を選んだか（1回だけ。そのあと押して選んだ日は動かさない）
    @State var didSelectToday = false
    @State var selectedTab: DetailTab = .schedule
    /// 「リスト」タブの中で見ているもの（持ち物／お土産／やりたいこと）
    @State var selectedListKind: PackingItem.Kind = .packing
    /// リストのタブで、メモ帳を開いているか（持ち物などのリストの代わりに出す）
    @State var showsTripMemo = false
    /// 地図タブで、地図と行程表のどちらから選んでも共有する項目
    @State var focusedItemID: String?
    /// 地図タブの「行きたい場所」で選んだもの。上の地図がその場所へ寄る（3.1）
    @State var focusedWishID: String?
    /// 「予定に入れる」を押した行きたい場所
    @State var wishToSchedule: WishPlace?
    /// 1回のドラッグで何度もタブが飛ばないようにする目印
    @State var hasSwitchedTabInDrag = false
    /// 地図タブで貼り付いている帯（地図 + Day タブ）が画面のどこにあるか。
    ///
    /// 地図は縦横に動かせるし Day タブは横スクロールなので、
    /// この中で始まったドラッグはタブ切り替えの対象から外す。
    /// **地図だけでなく Day タブまで含めること。**
    /// 地図だけにすると、Day を横スクロールするたびにタブが変わってしまう
    @State var pinnedHeaderFrame: CGRect = .zero
    /// 横にスクロールする部品の位置。ここで始めた横のドラッグではタブを変えない
    @State var swipeExclusionZones = SwipeExclusionZones()
    /// 横にスライドして隣のタブへ移るか（アプリ設定で切り替える）。
    /// 便利だと使っている人がいる一方、日程を横になぞって地図へ移ってしまうのが
    /// ストレスだという声も続いたので、選べるようにした。最初はオン（今までどおり）
    @AppStorage(TravelPlanDetailView.tabSwipeKey) var switchesTabBySwipe = true
    static let tabSwipeKey = "TravelPlanTabSwipeEnabled"
    /// 2.9 に上げた人に1度だけ、横スライドでタブを移るかを聞く（`TabSwipePrompt`）
    @State var showsTabSwipePrompt = false

    /// ScrollView の見えている高さ。scrollTo の anchor は割合指定なので必要
    @State var scrollViewportHeight: CGFloat = 0
    /// 写真が上に隠れたかどうか。
    /// 隠れた後はスクロール中の内容がステータスバーの領域に見えてしまうので、
    /// そこを覆うかどうかの判定に使う
    @State var isHeaderCollapsed = false
    /// 下にスクロールした量（写真をゆっくり上げるのに使う）。
    /// **この画面の body では読まないこと。** 読むとスクロールのたびに画面全体（日程の一覧など）を
    /// 作り直し、予定の多い旅行でスクロールが引っかかった。読むのは写真の部分（`ParallaxHeader`）だけ
    @State var headerScroll = HeaderScrollOffset()
    @State var showAddScheduleItem = false
    @State var showBasicInfoEditor = false
    @State var showDuplicateSheet = false
    /// 日程のスポットをまとめて場所保存に入れる確認（3.9）
    @State var showsSaveSpotsDialog = false
    /// 旅のしおり（PDF）。Pro でなければ Pro の案内を出す
    @State var showsBooklet = false
    @State var showsProForBooklet = false
    /// 旅の振り返り（Travory Pro）
    @State var showsRecap = false
    @ObservedObject var proStore = ProStore.shared
    @State var showExportOptions = false
    @State var exportFormat: ExportOptionsView.Format = .image
    /// 選択シートが閉じるまで書き出したものを持っておく置き場
    @State var pendingExportItems: [Any]?
    /// 画面の下に短く出す知らせ
    @State var toastMessage: String?
    @State var showBudgetSummary = false
    @State var showShareView = false
    @State var showScheduleMap = false
    @State var showExperienceSearch = false
    /// 行き先から決まるアソビューのページ。決まらないときは都道府県一覧へ送る
    @State var asoviewURL: URL?
    @State var asoviewAreaName: String?
    @State var showExperienceWeb = false
    @State var exportItems: [Any]?
    @State var animateContent = false
    @State var navigationTarget: MapDestination?
    /// 目的地の時間帯。予定に「現地」「日本」を添えるのに使う
    @State var destinationTimeZone: TimeZone?
    /// 「現地時間にそろえますか」の案内を「このままにする」で閉じた計画
    @AppStorage("dismissedLocalTimeBanners") var dismissedLocalTimeBanners: String = ""
    /// 日の時間帯・予定の時間帯をまとめて変える画面
    @State var showsTimeZoneSheet = false
    /// カレンダーに入れる画面（3.0）
    @State var showsCalendarExport = false
    @State var editingItem: ScheduleItem?
    /// 予定を押して開く、iOS の場所カード（写真・営業時間など。3.3）
    @State var placeCardItem: MKMapItem?
    /// 場所カードに渡す施設を探している予定（探している間、「詳細」に読み込み中の印を出す）
    @State var resolvingPlaceItemID: String?

    // Weather Properties
    /// 日程の各日ぶんの天気。取れなかった日は入らないので、日番号とは対応しない
    @State var planWeatherDays: [WeatherService.DayWeather] = []
    @State var isLoadingPlanWeather = false
    /// 座標が空の計画で、目的地から座標を引き直している最中
    @State var isResolvingDestination = false
    /// 一番上に出すものが多いとき、たたまずに全部出すか
    @State var showsAllDayPins = false
    /// タイムスケジュールの予定をまとめて削除するための選択
    @State var isSelectingItems = false
    @State var selectedItemIDs: Set<String> = []
    @State var showBulkItemDeleteConfirmation = false
    /// 行程と日程の並び替え（3.2）
    @State var showsReorder = false
    /// 共有した旅行で、誰の時間軸を見ているか。nil なら全員
    @State var memberFilter: String?
    /// 出せなかった理由。文言とアイコンは種類ごとに変える
    @State var planWeatherNote: WeatherNote?
    @State var weatherAttribution: WeatherService.WeatherAttribution?
    /// 予報を取ってきた時刻（「11:10 に更新」と出す）
    @State var weatherFetchedAt: Date?
    /// アプリに戻ってきたときに、古くなった天気を取り直すため
    @Environment(\.scenePhase) var scenePhase

    /// 天気が出せないときに1行で出す説明
    struct WeatherNote {
        let text: String
        let icon: String
    }

    let planId: String

    // MARK: - Initialization
    init(plan: TravelPlan) {
        self.planId = plan.id ?? ""
    }

    // MARK: - Computed Properties
    var viewState: ViewState {
        if let plan = currentPlan {
            return .loaded(plan)
        } else {
            return .loading
        }
    }

    var currentPlan: TravelPlan? {
        viewModel.travelPlans.first(where: { $0.id == planId })
    }

    var saveSpotsDialogTitle: String {
        String(localized: "日程のスポット\(currentPlan?.scheduleSpots.count ?? 0)か所を場所保存に入れます")
    }

    var tripDuration: Int {
        guard let plan = currentPlan else { return 1 }
        let days = Calendar.current.dayDifference(from: plan.startDate, to: plan.endDate)
        return days + 1
    }

    var backgroundGradient: some View {
        themeManager.currentTheme.backgroundGradient(for: colorScheme)
            .ignoresSafeArea()
    }

    var accentColor: Color {
        colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
    }

    var scheduleAccentColor: Color {
        switch themeManager.currentTheme.type {
        case .whiteBlack: return Color.black
        default: return themeManager.currentTheme.primary
        }
    }

    // MARK: - Body
    var body: some View {
        Group {
            switch viewState {
            case .loading:
                ProgressView()
            case .loaded(let plan):
                contentView(plan: plan)
                    // 広い画面で写真の高さを幅に合わせるため、画面の幅を測る（iPhone では使わない）
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
            }
        }
        .navigationBarHidden(true)
        .background(SwipeBackEnabler())
    }

    // MARK: - View Components
    func contentView(plan: TravelPlan) -> some View {
        ZStack(alignment: .top) {
            backgroundGradient

            // 写真は下の画面の奥に置く。スクロールすると、下の画面が角の丸い面ごと写真の上にかぶさっていく
            // （写真はゆっくり上がる）。3.1：写真が主役の詳細画面の形
            planHeaderSection(plan: plan)
                .modifier(ParallaxHeader(scroll: headerScroll))
                .opacity(isHeaderCollapsed ? 0 : 1)

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 写真の見える分だけあける（ここを引いてもスクロールする）
                        Color.clear
                            .frame(height: headerHeight - Self.headerSheetLip)
                            .contentShape(Rectangle())

                        VStack(spacing: 0) {
                        // 共有の同期で困ったとき（失敗・解除）だけ出す。
                        // 平常の様子と手動の更新は、共有ボタンから開く画面にある
                        SharedPlanSyncBar(plan: plan)
                            .environmentObject(viewModel)
                            .environmentObject(authVM)
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                            .padding(.bottom, 2)
                            .readableWidth()

                        // タブバーを上に貼り付けたいので Section の見出しに置く
                        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                            Section {
                                Group {
                                    switch selectedTab {
                                    case .schedule: scheduleTab(plan: plan)
                                    case .packing: packingTab(plan: plan)
                                    case .reservation: reservationTab(plan: plan)
                                    case .budget: budgetTab(plan: plan)
                                    case .map: mapTab(plan: plan)
                                    }
                                }
                                // iPad・Mac の広い画面では読みやすい幅にそろえる（iPhone では何もしない）
                                .readableWidth()
                                .frame(maxWidth: .infinity)
                            } header: {
                                VStack(spacing: 0) {
                                    detailTabBar
                                    // 地図タブでは地図も一緒に貼り付ける。
                                    // 行程を追いながら位置を確認できるようにするため
                                    if selectedTab == .map {
                                        mapPinnedHeader(plan: plan)
                                    }
                                }
                                // 地図も同じ幅にそろえる。窓いっぱいの横長だと、ピンを全部入れるために
                                // 必要以上に広い範囲（中国の内陸まで）を映していた
                                .readableWidth()
                                .background(tabBarBackground)
                            }
                        }
                        }
                        .padding(.top, 6)
                        // 中身（とくに四角い背景を持つタブのバー）が丸い角からはみ出して、角が欠けて見えていた。
                        // 面と同じ形で切り抜く（貼り付いたタブのバーは、角が画面の外に出るので四角いまま）
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Self.headerSheetLip,
                                                          topTrailingRadius: Self.headerSheetLip, style: .continuous))
                        // 写真にかぶさる面。角を丸くして、写真の上に重なって見えるようにする
                        .background(alignment: .top) {
                            UnevenRoundedRectangle(topLeadingRadius: Self.headerSheetLip,
                                                   topTrailingRadius: Self.headerSheetLip, style: .continuous)
                                .fill(themeManager.currentTheme.backgroundGradient(for: colorScheme))
                                .shadow(color: .black.opacity(0.12), radius: 10, y: -2)
                        }
                    }
                }
                // スクロール量を直接受け取る。GeometryReader と PreferenceKey で
                // 測る方法は、写真が画面外で破棄されると値が途切れて当てにならない。
                // ScrollView 自体に付けないと拾えないので、この位置から動かさないこと
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, scrolled in
                    headerScroll.y = scrolled
                    // 写真の残りが 72pt を切ったら貼り付いた表示に切り替える
                    let collapsed = scrolled > headerHeight - 72
                    guard collapsed != isHeaderCollapsed else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { isHeaderCollapsed = collapsed }
                }
                // スワイプは ScrollView に付ける。内側の要素に付けると
                // ScrollView に取り込まれて、ほとんど反応しなくなる
                // オフのときは、このジェスチャだけ止める（中のスクロールや地図の操作はそのまま）
                .simultaneousGesture(tabSwipeGesture, including: switchesTabBySwipe ? .all : .subviews)
                // 引っぱって更新。共有中なら相手の変更を取り込む（天気は1時間以内なら取り直さない）
                .refreshable { await pullToRefresh() }
                // anchor は割合で指定するので、枠の高さが要る
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.containerSize.height
                } action: { _, height in
                    scrollViewportHeight = height
                }
                // 地図でピンを押されたら、その行まで送る
                .onChange(of: focusedItemID) { _, itemID in
                    guard selectedTab == .map, let itemID else { return }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        scrollProxy.scrollTo(itemID, anchor: focusedItemAnchor)
                    }
                }
            }
        }
        // 写真のボタンは、写真が見えているあいだだけ手前に出す（隠れたらタブバーに戻るボタンが出る）
        .overlay(alignment: .top) {
            if !isChromeCompact {
                headerButtons(plan: plan)
                    .transition(.opacity)
            }
        }
        // 貼り付いた帯の上（ステータスバーの領域）を、スクロール中の内容が
        // 通り抜けて見えてしまう。帯の中から ignoresSafeArea しても
        // 安全領域まで届かないため、画面の一番上に覆いを置く
        .overlay(alignment: .bottom) {
            if let toastMessage {
                Text(toastMessage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(ThemePreset.readableText(on: scheduleAccentColor))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(scheduleAccentColor))
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                    .padding(.bottom, 40)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if isChromeCompact {
                tabBarBackground
                    .frame(height: topSafeAreaInset)
                    .ignoresSafeArea(edges: .top)
            }
        }
        .onChange(of: selectedTab) { _, tab in
            if tab != .map { pinnedHeaderFrame = .zero }
        }
        // 日数を減らしたとき、選んでいた Day が無くなることがある。
        //
        // `selectedDay` は日タブを押したときしか変わらないので、
        // 4日間の旅行で Day 4 を見ている状態で日程を2日に縮めると、
        // タブは Day 1・2 しか出ないのに中身は Day 4 のまま残っていた。
        // どのタブも選択されていないのに、消したはずの日の予定が並ぶ。
        //
        // 範囲外の日程は消さずに持っている（期間を戻せば復活させるため）ので、
        // 見えている日に寄せ直すのはここの仕事になる
        .onChange(of: tripDuration) { _, days in
            if selectedDay > days { selectedDay = max(days, 1) }
        }
        // 行きたい場所から「予定に入れる」。見ている日に、その場所を入れた状態で開く
        .fullScreenCover(item: $wishToSchedule) { wish in
            AddScheduleItemView(plan: plan, dayNumber: selectedDay, prefillPlace: wish)
                .environmentObject(viewModel)
                .environmentObject(authVM)
        }
        .fullScreenCover(isPresented: $showAddScheduleItem) {
            AddScheduleItemView(plan: plan, dayNumber: selectedDay)
                .environmentObject(viewModel)
                .environmentObject(authVM)
        }
        .sheet(isPresented: $showsReorder) {
            ScheduleReorderView(plan: plan, dayNumber: selectedDay, memberFilter: memberFilter) { updated in
                guard let userId = authVM.userId else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    viewModel.update(updated, userId: userId)
                }
            }
        }
        .fullScreenCover(isPresented: $showScheduleMap) {
            TravelPlanMapView(
                plan: plan,
                initialDay: selectedDay,
                memberFilter: memberFilter,
                participantLabels: mapParticipantLabels(plan: plan)
            )
        }
        .sheet(isPresented: Binding(
            get: { exportItems != nil },
            set: { if !$0 { exportItems = nil } }
        )) {
            if let exportItems {
                ShareSheet(items: exportItems) { activityType, completed in
                    guard completed else { return }
                    // 「写真に保存」と「コピー」は共有シートが黙って閉じるだけで
                    // うまくいったのか分からない。ここだけ結果を知らせる。
                    // 他のアプリへ送った場合は送り先が反応を返すので何も出さない
                    switch activityType {
                    case .saveToCameraRoll:
                        showToast(String(localized: "写真に保存しました"))
                    case .copyToPasteboard:
                        showToast(String(localized: "コピーしました"))
                    default:
                        break
                    }
                }
            }
        }
        .mapItemDetailSheet(item: $placeCardItem)
        .fullScreenCover(item: $editingItem) { item in
            // 予定が入っている日で開く。前の日から続く予定（3.3）は、選んでいる日とは違う日に入っている
            if let daySchedule = plan.daySchedules.first(where: { day in day.scheduleItems.contains { $0.id == item.id } })
                ?? plan.daySchedules.first(where: { $0.dayNumber == selectedDay }) {
                EditScheduleItemView(plan: plan, daySchedule: daySchedule, item: item)
                    .environmentObject(viewModel)
                    .environmentObject(authVM)
            }
        }
        .sheet(isPresented: $showsCalendarExport) {
            if let plan = currentPlan {
                CalendarExportSheet(target: .travel(plan), tint: scheduleAccentColor) { message in
                    showToast(message)
                }
            }
        }
        .sheet(isPresented: $showsTimeZoneSheet) {
            if let plan = currentPlan {
                TimeZoneSettingsSheet(
                    plan: plan,
                    day: selectedDay,
                    tripDuration: tripDuration,
                    destination: destinationTimeZone,
                    tint: scheduleAccentColor
                ) { updated, message in
                    guard let userId = authVM.userId else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewModel.update(updated, userId: userId)
                    }
                    showToast(message)
                }
            }
        }
        .sheet(isPresented: $showExperienceWeb) {
            if let asoviewURL {
                SafariView(url: asoviewURL)
            }
        }
        .task(id: "\(plan.destination)_\(plan.latitude ?? 0)_\(plan.longitude ?? 0)") {
            guard AffiliateLink.isAsoviewAvailable else { return }
            let area = await AsoviewArea.resolvedArea(
                latitude: plan.latitude,
                longitude: plan.longitude,
                fallbackText: plan.destination
            )
            asoviewAreaName = area?.name
            asoviewURL = area.flatMap { AffiliateLink.asoviewURL(slug: $0.slug) }
        }
        .sheet(isPresented: $showExperienceSearch) {
            NavigationStack {
                ExperienceSearchView()
            }
        }
        .sheet(isPresented: $showBasicInfoEditor) {
            EditTravelPlanBasicInfoView(plan: plan)
                .environmentObject(viewModel)
        }
        // 選択シートが閉じきってから共有シートを出す。
        // 閉じる前に exportItems を入れると、2枚目のシートが無視されて
        // 何も起きないことがある
        .sheet(isPresented: $showExportOptions, onDismiss: {
            guard let items = pendingExportItems else { return }
            pendingExportItems = nil
            exportItems = items
        }) {
            ExportOptionsView(plan: plan, format: exportFormat, accentColor: scheduleAccentColor) { items in
                pendingExportItems = items
            }
        }
        .sheet(isPresented: $showsRecap) {
            TripDigestView(plan: plan)
        }
        .sheet(isPresented: $showsBooklet) {
            TravelBookletView(plan: plan)
                .environmentObject(authVM)
        }
        .sheet(isPresented: $showsProForBooklet) {
            NavigationStack {
                ProView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("閉じる") { showsProForBooklet = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showDuplicateSheet) {
            DuplicateTravelPlanView(plan: plan)
                .environmentObject(viewModel)
                .environmentObject(authVM)
        }
        .sheet(isPresented: $showBudgetSummary) {
            if let currentPlan = currentPlan {
                BudgetSummaryView(plan: currentPlan)
                    .environmentObject(viewModel)
                    .environmentObject(authVM)
            }
        }
        .mapNavigation($navigationTarget)
        .sheet(isPresented: $showShareView) {
            if let currentPlan = currentPlan {
                ShareTravelPlanView(plan: currentPlan) { shareCode in
                    guard let planId = currentPlan.id, let userId = authVM.userId else {
                        throw APIClientError.authenticationError
                    }
                    try await viewModel.updateShareCode(planId: planId, shareCode: shareCode, userId: userId)
                }
                .environmentObject(viewModel)
            }
        }
        .task(id: currentPlan?.id) {
            await refreshSharedPlanIfNeeded()
            await fillMissingDestinationCoordinate()
            if let plan = currentPlan {
                destinationTimeZone = await DestinationTimeZoneService.shared.timeZone(for: plan)
            }
        }
        // 目的地や日程を編集したら天気を取り直す。
        // 以前は最初に表示したときにしか取らず、編集で目的地を直しても
        // 画面を開き直すまで天気が出なかった
        .onChange(of: weatherRequestKey) { _, _ in
            fetchPlanWeather()
        }
        // アプリに戻ってきたとき。1時間以上たっていれば取り直す（たっていなければ、覚えた予報を使うだけ）
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { fetchPlanWeather() }
        }
        .confirmationDialog(saveSpotsDialogTitle, isPresented: $showsSaveSpotsDialog, titleVisibility: .visible) {
            if let plan = currentPlan {
                Button("行った場所として入れる") { saveSpots(plan.scheduleSpots, as: .visited, plan: plan) }
                Button("行きたい場所として入れる") { saveSpots(plan.scheduleSpots, as: .wish, plan: plan) }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("同じ場所がもう場所保存にあるときは、二重には入れません。")
        }
        .onAppear {
            withAnimation {
                animateContent = true
            }
            fetchPlanWeather()

            // 旅行中は今日の日（Day 2 など）から見せる。毎回 Day 1 から押し直さなくていいように。
            // 日付は旅行先の今日で読む（海外にいるときも、現地の今日の日になる）
            if !didSelectToday {
                didSelectToday = true
                if let today = (currentPlan ?? plan).dayNumber(forDate: Date()) {
                    selectedDay = today
                }
            }

            // 画面が出きってから聞く（開いた直後に出すと、何の話か分かりにくい）
            if TabSwipePrompt.shouldAsk() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    showsTabSwipePrompt = true
                }
            }
        }
        .alert("横にスライドしてタブを切り替えますか？", isPresented: $showsTabSwipePrompt) {
            Button("切り替える（今までどおり）") {
                switchesTabBySwipe = true
                TabSwipePrompt.markAsked()
            }
            Button("切り替えない") {
                switchesTabBySwipe = false
                TabSwipePrompt.markAsked()
            }
        } message: {
            Text("旅行計画の画面で、日程や持ち物を横にスライドすると、隣のタブ（地図など）へ移ります。切り替えない場合は、上のタブを押して移ります。\n\nあとからプロフィールの「アプリ設定」→「操作」でも変えられます。")
        }
    }

    func emptyScheduleMessage(plan: TravelPlan) -> some View {
        Button(action: { showAddScheduleItem = true }) {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(scheduleAccentColor.opacity(0.08))
                        .frame(width: 64, height: 64)
                    Image(systemName: "plus.circle")
                        .font(.system(size: 28))
                        .foregroundColor(scheduleAccentColor.opacity(0.5))
                }
                Text("予定を追加する")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(scheduleAccentColor.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.large)
                            .stroke(scheduleAccentColor.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Native Swipe Back Enabler
// navigationBarHidden(true) で無効化された interactivePopGestureRecognizer を再有効化する
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ vc: UIViewController, context: Context) {
        DispatchQueue.main.async {
            vc.navigationController?.interactivePopGestureRecognizer?.isEnabled = true
            vc.navigationController?.interactivePopGestureRecognizer?.delegate = nil
        }
    }
}

/// タブ切り替えのスワイプから外す範囲。
///
/// 縦のスクロールのたびに位置が変わるので、`@State` の値で持つと画面全体を
/// そのたびに描き直してしまう。参照型に入れて、書き換えても描き直さないようにする
final class SwipeExclusionZones {
    var frames: [String: CGRect] = [:]

    func contains(_ point: CGPoint) -> Bool {
        frames.values.contains { $0.contains(point) }
    }
}

/// 旅行計画の詳細で、下にスクロールした量。写真の部分だけが読む（`TravelPlanDetailView.headerScroll`）
@Observable
final class HeaderScrollOffset {
    var y: CGFloat = 0
}

/// 写真を、スクロールの4割の速さでゆっくり上げる。スクロールした量はここでだけ読む
struct ParallaxHeader: ViewModifier {
    let scroll: HeaderScrollOffset

    func body(content: Content) -> some View {
        content.offset(y: -max(scroll.y, 0) * 0.4)
    }
}
