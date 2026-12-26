import SwiftUI
import MapKit

struct MainTabView: View {
    @State private var selectedTab: Int = MainTabView.initialTab

    /// 最初に開くタブ。ふだんは「計画」。
    /// 開発用のビルドだけ、起動引数 `-TravoryInitialTab 2` で別のタブから始められる（シミュレーターで画面を撮るため）
    private static var initialTab: Int {
        #if DEBUG
        return min(max(UserDefaults.standard.integer(forKey: "TravoryInitialTab"), 0), 3)
        #else
        return 0
        #endif
    }
    @State private var showICloudAlert = false
    @State private var hasCheckedICloud = false
    @State private var whatsNew: WhatsNew?
    /// 全画面の「こんなことができます」（3.8〜）
    @State private var whatsNewShowcase: WhatsNew?
    /// 共有メニューから送られた予約確認メールや画像（`SharedImportInbox`）
    @State private var sharedImports: SharedImportsPresentation?
    /// 一度見せたもの。「あとで」で閉じたあと、アプリに戻るたびに出し直さない
    /// （新しく送られたものがあるときだけ出す。次に起動したときは、残っていればまた出す）
    @State private var shownSharedImports: Set<URL> = []
    /// 共有メニューから「行きたい場所として送る」で届いたもの（3.5）
    @State private var sharedPlaces: SharedImportsPresentation?
    /// 共有メニューから「旅程として送る」で届いたもの（4.0）
    @State private var sharedItineraries: SharedImportsPresentation?
    @StateObject private var plansViewModel = PlansViewModel()
    @StateObject private var travelPlanViewModel = TravelPlanViewModel()
    @ObservedObject private var icsInbox = ICSImportInbox.shared
    @ObservedObject private var quickAddInbox = QuickAddInbox.shared
    /// 招待のリンクから開かれたとき（3.8）
    @ObservedObject private var joinInbox = JoinInviteInbox.shared
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.scenePhase) var scenePhase

    private var tabBarBackground: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.backgroundDark
            : themeManager.currentTheme.backgroundLight
    }

    /// タブ本体。body に全部並べると型チェックが通らなくなるため分けている
    private var tabs: some View {
        TabView(selection: $selectedTab) {
            EnjoyWorldView()
                .tabItem{ Label("計画", systemImage: "list.clipboard") }
                .tag(0)
            CalendarView()
                .tabItem { Label("カレンダー", systemImage: "calendar") }
                .tag(1)
            PlacesListView()
                .tabItem { Label("場所保存", systemImage: "mappin.and.ellipse") }
                .tag(2)
            AlbumHomeView()
                .tabItem { Label("思い出", systemImage: "photo.stack") }
                .tag(3)
        }
        .environmentObject(plansViewModel)
        .environmentObject(travelPlanViewModel)
        .accentColor(themeManager.currentTheme.secondary)
        .toolbarBackground(tabBarBackground, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }

    var body: some View {
        tabs
        // 思い出・場所保存の＋のメニューを開いているあいだ、下のタブも暗くする（3.8）
        .overlay { FloatingMenuTabBarDim() }
        .onChange(of: selectedTab) { oldValue, newValue in
            if oldValue != newValue {
                let impact = UIImpactFeedbackGenerator(style: .light)
                impact.impactOccurred()
                updateWidgetSnapshot()
            }
        }
        .task {
            // カテゴリーとタグはどのタブからも参照されるためここで用意する。
            // タグ側は初回に、文字列だった頃のタグを実体へ移す処理も走る
            if let userId = authVM.userId {
                PlaceCategoryManager.shared.setup(userId: userId)
                PlanTagManager.shared.setup(userId: userId)
                // 予定のカテゴリ（カレンダー）。3.0
                PlanCategoryManager.shared.setup(userId: userId)
                // やることリストはホームのバッジからも数を出すので、ここで用意する。
                // 初回は UserDefaults に残っているぶんを Core Data へ移す
                TaskManager.shared.setup(userId: userId)
                // 持ち物・お土産・やりたいことの「よく使う」候補。
                // 旅行ごとではなくユーザーに紐づく
                PackingPresetManager.shared.setup(userId: userId)
                // 行きたいイベント（4.5）。ほかの端末で足した分のお知らせも、ここで入れる
                EventWishStore.shared.setup(userId: userId)

                // 写真の預け直し。
                // `ProStore` は起動直後に所有状態を確かめるが、そのときまだ
                // サインインが復元されておらず userId が無いことがある。
                // そこで一度取りこぼすと次の購入まで追いつく機会が来ないので、
                // ユーザーが確定したここでもう一度声をかける（済んでいれば何もしない）
                PhotoSyncService.shared.backfill()
            }

            // 2.9 に上げた人かを、お知らせで記録が変わる前に覚えておく（`TabSwipePrompt`）
            TabSwipePrompt.prepareOnLaunch()
            // iCloud が使えない・保存できていないときにホームで知らせる
            ICloudSyncMonitor.shared.start()

            // ホームはエントリー画面の裏で先に組み立てるので、知らせるものはエントリー画面が終わってから（4.4）
            await LaunchIntroGate.shared.waitUntilFinished()

            if !hasCheckedICloud {
                hasCheckedICloud = true
                await checkICloudStatus()
            }

            // アップデート後の初回起動で新機能を知らせる。
            // iCloudアラートと重ならないよう、確認を終えてから出す
            // （動作確認中はiCloud未サインインでも出さないと確認できないため通す）
            #if DEBUG
            let canShowWhatsNew = WhatsNewManager.alwaysShowForTesting || !showICloudAlert
            #else
            let canShowWhatsNew = !showICloudAlert
            #endif

            if canShowWhatsNew, WhatsNewManager.shouldShow {
                if let content = WhatsNew.current, content.showcase {
                    whatsNewShowcase = content
                } else {
                    whatsNew = WhatsNew.current
                }
                WhatsNewManager.markAsShown()
            } else {
                checkSharedImports()
            }
        }
        // ウィジェット用のデータを書き出す。
        // TravelPlan は Equatable ではないため配列を直接監視できないので、
        // 起動時・タブ切り替え時・バックグラウンドへ移る時に更新する
        .onAppear { updateWidgetSnapshot() }
        // 旅のダイジェストのお知らせ（3.8）を、前からある旅行にも入れる（1回だけ）
        .onChange(of: travelPlanViewModel.travelPlans.count) { _, _ in
            NotificationService.shared.rescheduleTravelPlansIfNeeded(travelPlanViewModel.travelPlans)
            // 旅行が終わった次の日なら、評価を頼む（3.8。旅行ごとに1回）。エントリー画面が終わってから（4.4）
            Task {
                await LaunchIntroGate.shared.waitUntilFinished()
                ReviewRequestManager.shared.checkDayAfterTrip(plans: travelPlanViewModel.travelPlans)
            }
        }
        // 通知が許可されたら、それまでに作った分も入れる（4.4.1）
        .onReceive(NotificationCenter.default.publisher(for: NotificationPermissionPrompt.granted)) { _ in
            NotificationService.shared.scheduleAll(travelPlans: travelPlanViewModel.travelPlans,
                                                   plans: plansViewModel.plans, tasks: TaskManager.shared.tasks)
            EventWishStore.shared.rescheduleNotifications()
        }
        // .ics を「Travory で開く」で受け取ったら、カレンダーのタブで確かめる
        .onChange(of: icsInbox.file?.id) { _, id in
            if id != nil { selectedTab = 1 }
        }
        .onAppear { if icsInbox.file != nil { selectedTab = 1 } }
        // 「予定を入れる」のコントロールから開いたら、カレンダーのタブで作る（4.4）
        .onChange(of: quickAddInbox.isPending) { _, pending in
            if pending { selectedTab = 1 }
        }
        .onAppear { if quickAddInbox.isPending { selectedTab = 1 } }
        .onChange(of: scenePhase) { _, phase in
            // 前面に戻ったときも作り直す。旅行中のライブアクティビティは、アプリが前面にあるときしか
            // 新しく出せず、次の予定へ進めるのもアプリが動いているときだけなので
            updateWidgetSnapshot()

            // 前に保存できなかった分（空き容量が無かったなど）があれば、保存し直す（4.4.1）
            if phase == .active { CoreDataManager.shared.retryPendingSave() }

            // アプリに戻ってきたときに、同行者の編集を取り込む。
            // ホームの onAppear はバックグラウンドから戻っても呼ばれないため、
            // ここが無いと、引っぱって更新するまで最初の内容のまま見え続けていた
            if phase == .active, let userId = authVM.userId {
                Task { await travelPlanViewModel.refreshSharedPlans(userId: userId) }
            }
            // 共有メニューから予約を送ったあと、アプリに戻ってきたとき。
            // 起動したばかりでエントリー画面の裏にいるときは出さない（起動のときの確かめは .task がする。4.4）
            if phase == .active, LaunchIntroGate.shared.isFinished { checkSharedImports() }
            // 旅行が終わった次の日に、アプリを前に出したとき（評価を頼む。旅行ごとに1回）
            if phase == .active, LaunchIntroGate.shared.isFinished {
                ReviewRequestManager.shared.checkDayAfterTrip(plans: travelPlanViewModel.travelPlans)
            }
            // 設定アプリで iCloud を直して戻ってきたとき、帯を消す
            if phase == .active { ICloudSyncMonitor.shared.refresh() }
        }
        .alert("iCloudが必要です", isPresented: $showICloudAlert) {
            Button("設定を開く", role: .none) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("このアプリはデータを保存するためにiCloudを使用します。iCloudにサインインしてください。\n\n設定 > [あなたの名前] > iCloud")
        }
        // 新機能のお知らせと重ならないよう、閉じてから受け取り箱を見る
        .sheet(item: $whatsNew, onDismiss: checkSharedImports) { content in
            WhatsNewView(content: content)
        }
        .fullScreenCover(item: $whatsNewShowcase, onDismiss: checkSharedImports) { content in
            WhatsNewShowcaseView(content: content, onTryMemories: { selectedTab = 3 })
        }
        // 予約の受け取り箱を閉じてから、場所の受け取り箱を見る（シートは1枚ずつ）
        .sheet(item: $sharedImports, onDismiss: checkSharedImports) { presentation in
            SharedImportInboxView(items: presentation.items)
                .environmentObject(travelPlanViewModel)
                .environmentObject(authVM)
        }
        .sheet(item: $sharedPlaces, onDismiss: checkSharedImports) { presentation in
            SharedPlaceInboxView(items: presentation.items)
                .environmentObject(authVM)
        }
        .sheet(item: $sharedItineraries, onDismiss: checkSharedImports) { presentation in
            SharedItineraryInboxView(items: presentation.items)
                .environmentObject(travelPlanViewModel)
                .environmentObject(authVM)
        }
        // 招待のリンクから開かれたら、コードを入れた参加の画面を出す（3.8）
        .sheet(item: $joinInbox.pending) { pending in
            JoinTravelPlanView(initialCode: pending.code)
                .environmentObject(travelPlanViewModel)
                .environmentObject(authVM)
        }
    }

    /// 共有メニューから送られたものがあれば、どの旅行に入れるか聞く
    private func checkSharedImports() {
        guard whatsNew == nil, sharedImports == nil, sharedPlaces == nil, sharedItineraries == nil,
              authVM.userId != nil else { return }
        let items = SharedImportInbox.pendingItems()
        if items.contains(where: { !shownSharedImports.contains($0.url) }) {
            shownSharedImports.formUnion(items.map(\.url))
            sharedImports = SharedImportsPresentation(items: items)
            return
        }
        // 行きたい場所として送られたもの（3.5）
        let places = SharedImportInbox.pendingItems(in: SharedImportInbox.placeFolderName)
        if places.contains(where: { !shownSharedImports.contains($0.url) }) {
            shownSharedImports.formUnion(places.map(\.url))
            sharedPlaces = SharedImportsPresentation(items: places)
            return
        }
        // 旅程として送られたもの（4.0）
        let itineraries = SharedImportInbox.pendingItems(in: SharedImportInbox.itineraryFolderName)
        if itineraries.contains(where: { !shownSharedImports.contains($0.url) }) {
            shownSharedImports.formUnion(itineraries.map(\.url))
            sharedItineraries = SharedImportsPresentation(items: itineraries)
        }
    }

    private func updateWidgetSnapshot() {
        WidgetSnapshotBuilder.update(
            travelPlans: travelPlanViewModel.travelPlans,
            plans: plansViewModel.plans
        )
    }

    private func checkICloudStatus() async {
        // データを残さないデモ（`-TravoryEmptyDataMode`）では iCloud を使わないので知らせない
        if CoreDataManager.isEmptyDataMode { return }
        let isAvailable = await CloudKitService.shared.isICloudAvailable()
        if !isAvailable {
            showICloudAlert = true
        }
    }
}

/// 受け取り箱の画面を出すときの中身。sheet(item:) で出すために包む
private struct SharedImportsPresentation: Identifiable {
    let id = UUID()
    let items: [SharedImportInbox.Item]
}
