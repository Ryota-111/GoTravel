import Foundation
import SwiftUI

struct EnjoyWorldView: View {

    // MARK: - View State
    enum ViewState {
        case loading
        case empty
        case content([TravelPlan])
    }

    enum PlanListState {
        case loading
        case empty
        case content([Plan])
    }

    // MARK: - Properties
    @EnvironmentObject var travelPlanViewModel: TravelPlanViewModel
    @EnvironmentObject var plansViewModel: PlansViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @ObservedObject var tagManager = PlanTagManager.shared
    /// 旅行計画のカードから詳細へ広がる遷移
    @Namespace private var cardZoom
    @State private var selectedTab: TabType = .all
    @State private var selectedPlanFilter: PlanFilter = .all
    @State private var showManagePlanTags = false
    @StateObject private var taskManager = TaskManager.shared
    @State private var showAddTravelPlan = false
    /// iCloud が使えない・保存できていないとき、旅行計画の上に知らせる
    @ObservedObject private var iCloudMonitor = ICloudSyncMonitor.shared
    @State private var showsDataDiagnostics = false
    /// 端末に残した旅行計画の控え（`TravelPlanBackupStore`）。iCloud が外れたときに読むだけで見せる
    @State private var backup: TravelPlanBackupStore.Backup?
    @State private var showsBackup = false
    /// 本人が消していないのに旅行計画が 0 件になったときの知らせ（`SyncDiagnosticsLog.unexplainedDropToZero`）
    @State private var unexplainedDrop: (from: Int, date: Date)?
    /// 知らせを閉じた、0 件になった時刻（同じ知らせを二度出さない）
    @AppStorage("dismissedPlanDropAt") private var dismissedPlanDropAt: Double = 0
    @State private var showAddPlan = false
    /// 旅行が終わったあとの振り返りの案内（Travory Pro）
    @State private var recapDismissed = TripRecapPrompt.loadDismissed()
    @State private var recapPlan: TravelPlan?
    @State private var showJoinPlan = false
    @State private var planToDelete: TravelPlan?
    @State private var showDeleteConfirmation = false
    @State private var planEventToDelete: Plan?
    @State private var showPlanDeleteConfirmation = false
    /// 予定をまとめて削除するための選択（「予定リストを一括選択で削除したい」という要望）
    @State private var isSelectingPlans = false
    @State private var selectedPlanIDs: Set<String> = []
    @State private var showBulkPlanDeleteConfirmation = false
    @State private var showAuthError = false
    @State private var hasLoadedData = false
    @State private var navigateToTaskList = false
    @State private var navigateToProfile = false
    @Environment(\.colorScheme) var colorScheme
    @Namespace private var animation
    @State private var showTodayDate = true
    /// ホームの欄の順番と、出す・隠す（4.5）
    @AppStorage(HomeLayout.storageKey) private var homeLayout = HomeLayout()
    @State private var showsHomeLayout = false
    /// 行きたいイベント（4.5）
    @ObservedObject private var eventStore = EventWishStore.shared
    @State private var eventEditor: EventEditorTarget?
    @State private var eventToPlan: EventWish?
    @State private var eventToDelete: EventWish?

    /// 直すイベント（nil なら新しく足す）
    private struct EventEditorTarget: Identifiable {
        let id = UUID()
        let event: EventWish?
    }

    // MARK: - Computed Properties
    private var travelPlansState: ViewState {
        if travelPlanViewModel.isLoading {
            return .loading
        } else if travelPlanViewModel.travelPlans.isEmpty {
            return .empty
        } else {
            return .content(filteredTravelPlans)
        }
    }

    private var planListState: PlanListState {
        if plansViewModel.isLoading {
            return .loading
        } else if plansViewModel.plans.isEmpty {
            return .empty
        } else {
            return .content(filteredPlans)
        }
    }

    private var filteredPlans: [Plan] {
        switch selectedPlanFilter {
        case .all:
            return plansViewModel.plans
        case .tag(let tagId):
            return plansViewModel.plans.filter { $0.tagIDs.contains(tagId) }
        case .untagged:
            return plansViewModel.plans.filter { tagManager.tags(for: $0.tagIDs).isEmpty }
        }
    }

    /// タグの付いていない予定があるときだけ「未分類」を出す。
    /// 全部に付けている人の絞り込み行に、押しても何も出ない口を残さない
    private var hasUntaggedPlans: Bool {
        plansViewModel.plans.contains { tagManager.tags(for: $0.tagIDs).isEmpty }
    }

    private var currentFilteredPlans: [Plan] {
        filteredPlans.filter { plan in
            let calendar = Calendar.current
            let now = Date()
            let todayStart = calendar.startOfDay(for: now)
            let planStart = calendar.startOfDay(for: plan.startDate)
            let planEnd = calendar.startOfDay(for: plan.endDate)
            return planStart <= todayStart && planEnd >= todayStart
        }.sorted { $0.endDate < $1.endDate }
    }

    private var futureFilteredPlans: [Plan] {
        filteredPlans.filter { plan in
            let calendar = Calendar.current
            let now = Date()
            let todayStart = calendar.startOfDay(for: now)
            let planStart = calendar.startOfDay(for: plan.startDate)
            return planStart > todayStart
        }.sorted { $0.startDate < $1.startDate }
    }

    private var filteredTravelPlans: [TravelPlan] {
        let now = Date()
        let plans = travelPlanViewModel.travelPlans

        switch selectedTab {
        case .all:
            return plans.sorted { plan1, plan2 in
                sortPlansForAllTab(plan1: plan1, plan2: plan2, at: now)
            }
        case .ongoing:
            return plans
                .filter { isOngoing(plan: $0, at: now) }
                .sorted { $0.startDate < $1.startDate }
        case .upcoming:
            return plans
                .filter { isFuture(plan: $0, at: now) }
                .sorted { $0.startDate < $1.startDate }
        case .past:
            return plans
                .filter { isPast(plan: $0, at: now) }
                .sorted { $0.startDate > $1.startDate }
        }
    }

    private var hasOngoingPlans: Bool {
        let now = Date()
        return travelPlanViewModel.travelPlans.contains { isOngoing(plan: $0, at: now) }
    }

    private var todayDateString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = AppLanguage.dateFormat("yyyy/M/d", template: "yMd")
        formatter.locale = AppLanguage.locale
        return formatter.string(from: Date())
    }

    private var nextPlanSummary: String {
        let calendar = Calendar.current
        let now = Date()
        let todayStart = calendar.startOfDay(for: now)
        let upcoming = plansViewModel.plans
            .filter { plan in
                let planDayStart = calendar.startOfDay(for: plan.startDate)
                if planDayStart > todayStart { return true }
                if planDayStart == todayStart {
                    if let t = plan.time {
                        // 時刻部分だけ今日の日付に当てはめて比較
                        let todayAtPlanTime = calendar.date(
                            bySettingHour: calendar.component(.hour, from: t),
                            minute: calendar.component(.minute, from: t),
                            second: 0,
                            of: now
                        ) ?? t
                        return todayAtPlanTime > now
                    }
                    return true
                }
                return false
            }
            .sorted { lhs, rhs in
                let lDay = calendar.startOfDay(for: lhs.startDate)
                let rDay = calendar.startOfDay(for: rhs.startDate)
                if lDay != rDay { return lDay < rDay }
                // 同日の場合は時刻で比較
                let lTime = lhs.time.map { calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) } ?? 0
                let rTime = rhs.time.map { calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) } ?? 0
                return lTime < rTime
            }
        if let next = upcoming.first {
            let formatter = DateFormatter()
            formatter.locale = AppLanguage.locale
            if let t = next.time {
                let todayAtPlanTime = calendar.date(
                    bySettingHour: calendar.component(.hour, from: t),
                    minute: calendar.component(.minute, from: t),
                    second: 0,
                    of: next.startDate
                ) ?? t
                formatter.dateFormat = AppLanguage.dateFormat("M月d日 HH:mm", template: "MMMdHHmm")
                return "\(next.title) \(formatter.string(from: todayAtPlanTime))"
            } else {
                formatter.dateFormat = AppLanguage.dateFormat("M月d日", template: "MMMd")
                return "\(next.title) \(formatter.string(from: next.startDate))"
            }
        }
        return String(localized: "今後の予定はありません")
    }

    // MARK: - Body
    var body: some View {
        // カードから詳細へ広がる遷移は NavigationStack でしか働かない
        NavigationStack {
            VStack(alignment: .leading, spacing: 15) {
                titleSection
                    .readableWidth(WideLayout.galleryWidth)
                    .background(
                        Group {
                            NavigationLink(destination: TaskListView(), isActive: $navigateToTaskList) { EmptyView() }
                            NavigationLink(destination: ProfileView().environmentObject(travelPlanViewModel), isActive: $navigateToProfile) { EmptyView() }
                        }
                    )
                ScrollView(.vertical, showsIndicators: false) {
                    // ScrollView の中の暗黙の VStack と同じ並び（中央・既定の間隔）。
                    // iPad・Mac の広い画面でだけ幅を抑えるために包んでいる（iPhone では今までと同じ）
                    VStack {
                    if let problem = iCloudMonitor.problem {
                        ICloudStatusBanner(problem: problem)
                            .padding(.horizontal, 20)
                            .padding(.top, 6)
                    }
                    // 本人が消していないのに 0 件になったら、空の画面のままにせず知らせる
                    if isTravelPlansEmpty, let drop = unexplainedDrop,
                       drop.date.timeIntervalSince1970 != dismissedPlanDropAt {
                        planDropNotice(drop)
                            .padding(.horizontal, 20)
                            .padding(.top, 6)
                    }
                    // iCloud が外れている、または一覧が空のときだけ、前回の控えへの入口を出す
                    if backup != nil, iCloudMonitor.problem != nil || isTravelPlansEmpty {
                        backupButton
                            .padding(.horizontal, 20)
                            .padding(.top, 6)
                    }
                    // 旅行が終わったら、ダイジェストを作れることを1回だけ知らせる（作るのは無料）
                    if let plan = TripRecapPrompt.plan(in: travelPlanViewModel.travelPlans, dismissed: recapDismissed) {
                        TripRecapBanner(plan: plan, onOpen: {
                            recapPlan = plan
                        }, onDismiss: {
                            if let id = plan.id {
                                TripRecapPrompt.dismiss(planId: id)
                                withAnimation { recapDismissed.insert(id) }
                            }
                        })
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                    }
                    // 欄の順番と、出す・隠すは「ホームをカスタマイズ」で変えられる（4.5）
                    ForEach(homeLayout.visible) { homeSection($0) }
                    }
                    .readableWidth(WideLayout.galleryWidth)
                }
                .onAppear(perform: reloadBackup)
                .onChange(of: iCloudMonitor.problem) { _, _ in reloadBackup() }
                .onChange(of: isTravelPlansEmpty) { _, _ in reloadBackup() }
                .refreshable {
                    if let userId = authVM.userId {
                        await travelPlanViewModel.refreshSharedPlans(userId: userId)
                        // 友達と共有したカテゴリの予定（3.0）
                        await SharedCategoryService.shared.syncAll(userId: userId)
                    }
                }
            }
            .background(backgroundGradient)
            // 紙の粒子。濃さ 0 のテーマでは何も重ならない
            .paperGrain(themeManager.currentTheme.style.paperGrain)
            .navigationBarHidden(true)
            .sheet(isPresented: $showAddTravelPlan) {
                AddTravelPlanView { newPlan in
                    if let userId = authVM.userId {
                        travelPlanViewModel.add(newPlan, userId: userId)
                    }
                }
            }
            .sheet(item: $recapPlan) { plan in
                TripDigestView(plan: plan)
            }
            .sheet(isPresented: $showAddPlan) {
                AddPlanView(historyPlans: plansViewModel.plans) { newPlan in
                    if let userId = authVM.userId {
                        plansViewModel.add(newPlan, userId: userId)
                    } else {
                        showAuthError = true
                    }
                }
            }
            .sheet(isPresented: $showsHomeLayout) { HomeLayoutView() }
            .sheet(item: $eventEditor) { target in
                EventWishEditorView(editing: target.event, onSave: eventStore.save, onDelete: eventStore.delete)
            }
            // 行きたいイベントを予定にする。日を選ぶところから始める
            .sheet(item: $eventToPlan) { event in
                let draft = event.draftPlan()
                AddPlanView(historyPlans: plansViewModel.plans, initialDate: draft.startDate, draft: draft, startsAtDate: true) { newPlan in
                    if let userId = authVM.userId {
                        plansViewModel.add(newPlan, userId: userId)
                        eventStore.markPlanned(event.id, planId: newPlan.id)
                    } else {
                        showAuthError = true
                    }
                }
            }
            .alert("このイベントを削除しますか？", isPresented: Binding(get: { eventToDelete != nil }, set: { if !$0 { eventToDelete = nil } }),
                   presenting: eventToDelete) { event in
                Button("削除", role: .destructive) { withAnimation { eventStore.delete(event) } }
                Button("キャンセル", role: .cancel) {}
            } message: { event in
                Text("「\(event.title)」を削除します。")
            }
            .sheet(isPresented: $showJoinPlan) {
                JoinTravelPlanView()
                    .environmentObject(travelPlanViewModel)
            }
            .sheet(isPresented: $showManagePlanTags) {
                ManagePlanTagsView()
            }
            .onChange(of: tagManager.tags) { _, _ in
                // 絞り込みに使っていたタグが消えたら、何も出ない一覧のまま取り残される
                if case .tag(let id) = selectedPlanFilter,
                   !tagManager.tags.contains(where: { $0.id == id }) {
                    selectedPlanFilter = .all
                }
            }
            .alert("認証が必要です", isPresented: $showAuthError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("予定を保存するには、アプリを再起動してApple IDでサインインしてください。")
            }
            .alert("旅行計画を削除", isPresented: $showDeleteConfirmation, presenting: planToDelete) { plan in
                Button("削除", role: .destructive) {
                    if let userId = authVM.userId {
                        travelPlanViewModel.delete(plan, userId: userId)
                    }
                    planToDelete = nil
                }
                Button("キャンセル", role: .cancel) {
                    planToDelete = nil
                }
            } message: { plan in
                Text(plan.isShared
                     ? String(localized: "「\(plan.title)」を削除しますか？共有は終了します。\(TravelPlanViewModel.trashRetentionDays)日間は「最近削除した旅行計画」から戻せます。")
                     : String(localized: "「\(plan.title)」を削除しますか？\(TravelPlanViewModel.trashRetentionDays)日間は「最近削除した旅行計画」から戻せます。"))
            }
            .alert(String(localized: "\(selectedVisiblePlans.count)件の予定を削除しますか？"), isPresented: $showBulkPlanDeleteConfirmation) {
                Button("削除", role: .destructive) { deleteSelectedPlans() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("選んだ予定と、その通知を削除します。繰り返しの予定は、以降の回もまとめて削除されます。")
            }
            .alert("予定を削除", isPresented: $showPlanDeleteConfirmation, presenting: planEventToDelete) { plan in
                Button("削除", role: .destructive) {
                    if let userId = authVM.userId {
                        Task {
                            await plansViewModel.deletePlan(plan, userId: userId)
                        }
                    }
                    planEventToDelete = nil
                }
                Button("キャンセル", role: .cancel) {
                    planEventToDelete = nil
                }
            } message: { plan in
                Text("「\(plan.title)」を本当に削除しますか？")
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    withAnimation(.easeInOut(duration: 0.6)) {
                        showTodayDate.toggle()
                    }
                }
            }
            .onAppear {
                selectedTab = hasOngoingPlans ? .ongoing : .all
                if let userId = authVM.userId { eventStore.setup(userId: userId) }

                // 初回のみCore DataのFetchedResultsControllerをセットアップ
                if !hasLoadedData, let userId = authVM.userId {
                    // 1. CloudKitからCore Dataへのデータ移行（初回のみ）
                    Task {
                        do {
                            try await CloudKitMigrationService.shared.migrateAllData(userId: userId)
                        } catch {
                        }
                    }

                    // 2. Core DataのFetchedResultsControllerをセットアップ
                    travelPlanViewModel.setupFetchedResultsController(userId: userId)
                    plansViewModel.setupFetchedResultsController(userId: userId)
                    hasLoadedData = true
                    // 友達と共有したカテゴリの予定を最新にする（参加した予定が一覧に出るように。3.0）
                    Task { await SharedCategoryService.shared.syncAll(userId: userId) }
                } else if let userId = authVM.userId {
                    // 2回目以降の表示では共有プランの最新状態のみ同期
                    Task {
                        await travelPlanViewModel.refreshSharedPlans(userId: userId)
                        await SharedCategoryService.shared.syncAll(userId: userId)
                    }
                }
            }
        }
    }

    // MARK: - View Components
    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                ZStack(alignment: .leading) {
                    Text("Travory")
                        .opacity(showTodayDate ? 1 : 0)
                    Text("次の予定")
                        .opacity(showTodayDate ? 0 : 1)
                }
                .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)
                .padding(.leading, 40)
                .font(.caption.weight(.bold))
                .animation(.easeInOut(duration: 0.6), value: showTodayDate)

                Spacer(minLength: 8)

                customizeHomeButton
                    .padding(.trailing, 20)
                    .padding(.bottom, 8)
            }
            .padding(.top, 10)
            
            HStack {
                LinearGradient(
                    colors: [themeManager.currentTheme.secondary, themeManager.currentTheme.primary],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: 4, height: 40)
                    .cornerRadius(2)
                ZStack(alignment: .leading) {
                    Text(todayDateString)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .opacity(showTodayDate ? 1 : 0)
                    Text(nextPlanSummary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .opacity(showTodayDate ? 0 : 1)
                }
                .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)
                .font(.system(size: 40))
                .animation(.easeInOut(duration: 0.6), value: showTodayDate)

                Spacer()

                Button(action: { navigateToTaskList = true }) {
                    ZStack {
                        Circle()
                            .fill(Color(.systemGray6))
                            .frame(width: 44, height: 44)
                            .shadow(color: Color.black.opacity(0.1), radius: 3, x: 0, y: 2)

                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 20))
                                .foregroundColor(themeManager.currentTheme.xprimary)

                            if taskManager.pendingCount > 0 {
                                Text("\(min(taskManager.pendingCount, 99))")
                                    .scaledFont(9, weight: .bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .background(themeManager.currentTheme.error)
                                    .clipShape(Capsule())
                                    .offset(x: 10, y: -8)
                            }
                        }
                    }
                }
                .accessibilityLabel(taskManager.pendingCount > 0 ? String(localized: "タスクリスト、未完了\(taskManager.pendingCount)件") : String(localized: "タスクリスト"))

                Button(action: { navigateToProfile = true }) {
                    ZStack {
                        Circle()
                            .fill(Color(.systemGray6))
                            .frame(width: 44, height: 44)
                            .shadow(color: Color.black.opacity(0.1), radius: 3, x: 0, y: 2)

                        Image(systemName: "person.crop.circle.fill")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 35, height: 35)
                            .foregroundStyle(LinearGradient(colors: [.white, themeManager.currentTheme.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .padding(.trailing, 2)
                }
                .accessibilityLabel("プロフィール")
            }
            .padding(.horizontal, 20)
        }
        
    }
    
    /// 見出しの右に伸ばす罫と、その先の英字ラベル。
    /// 印刷物のテーマだけに出す。それ以外では何も描かない
    @ViewBuilder
    private func sectionRule(_ kicker: String) -> some View {
        if chipStyle.decor == .ticket {
            Rectangle()
                .fill(themeManager.currentTheme.cardBorder)
                .frame(height: 1)

            Text(kicker)
                .font(chipStyle.monoFont(size: 9))
                .tracking(2.16)     // 0.24em
                .foregroundColor(themeManager.currentTheme.tertiaryText)
        }
    }

    // MARK: - ホームの欄（4.5）

    @ViewBuilder
    private func homeSection(_ section: HomeSection) -> some View {
        switch section {
        case .travel:
            travelEventsTitleSection
            tabSelectionSection
            travelPlansSection
            recentlyDeletedLink
        case .events:
            eventsTitleSection
            eventsListSection
        case .plans:
            planEventsTitleSection
            planTabSelectionSection
            planEventsListSection
        }
    }

    private var eventsTitleSection: some View {
        HStack {
            Text("行きたいイベント")
                .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)
                .font(chipStyle.hasDisplayFont
                      ? chipStyle.displayFont(size: 23)
                      : .title.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            sectionRule("EVENTS")

            Spacer()

            sectionAddButton(label: String(localized: "行きたいイベントを追加")) { eventEditor = EventEditorTarget(event: nil) }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    private var eventsListSection: some View {
        Group {
            if eventStore.events.isEmpty {
                emptyAddCard(title: String(localized: "行きたいイベントを控える"),
                             subtitle: String(localized: "いつまでやっているかを控えておき、行く日が決まったら予定にできます")) {
                    eventEditor = EventEditorTarget(event: nil)
                }
            } else {
                EventWishListView(events: eventStore.events,
                                  onOpen: { eventEditor = EventEditorTarget(event: $0) },
                                  onMakePlan: { eventToPlan = $0 },
                                  onDelete: { eventToDelete = $0 })
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }

    /// 欄の並べ替えの入口。はじめは一番下に置いていたが気づきにくかったので、いつも見える上に置く
    private var customizeHomeButton: some View {
        Button { showsHomeLayout = true } label: {
            // 色は、すぐ下の丸いボタン（タスク・プロフィール）と同じ。テーマの色だと上の青い背景で読みにくい
            Label("ホームをカスタマイズ", systemImage: "slider.horizontal.3")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundColor(.primary)
                .padding(.vertical, 7)
                .padding(.horizontal, 12)
                .background(
                    Capsule().fill(Color(.systemGray6))
                        .shadow(color: Color.black.opacity(0.1), radius: 3, x: 0, y: 2)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var travelEventsTitleSection: some View {
        HStack {
            Text("旅行計画")
                .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)
                .font(chipStyle.hasDisplayFont
                      ? chipStyle.displayFont(size: 23)
                      : .title.weight(.semibold))
                // 罫が横幅を取りに行くので、見出しは縮ませない
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            sectionRule("TRIPS")

            Spacer()

            Button(action: { showJoinPlan = true }) {
                HStack(spacing: 4) {
                    Image(systemName: "person.badge.plus")
                        .font(.caption)
                    Text("共有に参加")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                // 見出しの罫が横幅を取りに行くので、ボタン側を縮ませない。
                // 付けないと「共有 / に参加」と2行に折れる
                .fixedSize(horizontal: true, vertical: false)
                // テーマ色をそのまま載せると、明るい色（オレンジなど）で
                // 読めなくなる。背景に対して差が出る濃さに調整して使う。
                //
                // 判定にグラデーションを渡してはいけない。`readableTint` は
                // 不透明度を見ないため、青の60%を「暗い背景」と誤って読み、
                // オレンジを明るくして薄い水色の上でさらに薄くしてしまう。
                // ここは実際には白に近い場所なので、白を基準に濃くする
                .foregroundColor(joinTintColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(themeManager.currentTheme.secondary.opacity(0.15))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(joinTintColor.opacity(0.5), lineWidth: 1)
                )
            }

            sectionAddButton(label: String(localized: "旅行計画を追加")) { showAddTravelPlan = true }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    /// 見出しの横に置く追加ボタン。
    /// 一覧の末尾にしか追加口が無いと、件数が増えるほどスクロールが必要になるため
    private func sectionAddButton(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(themeManager.currentTheme.light)
                .frame(width: 32, height: 32)
                .background(Circle().fill(themeManager.currentTheme.secondary))
        }
        .accessibilityLabel(Text(label))
    }

    /// 4つ並べると幅の狭い機種や文字サイズを上げた設定で入りきらず、
    /// 「今後の旅行」が2行に折り返してタブの高さが揃わなくなる。
    /// 折り返しを禁止して、入らない分は横スクロールで逃がす
    private var tabSelectionSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TabType.allCases) { tab in
                    tabButton(for: tab)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private var travelPlansSection: some View {
        Group {
            switch travelPlansState {
            case .loading:
                VStack(spacing: 15) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("旅行計画を読み込み中...")
                        .font(.subheadline)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                .frame(width: 200, height: 200)
                .background(themeManager.currentTheme.tertiary)
                // 旅行計画のカードと同じ角の丸み（テーマで変わる）
                .cornerRadius(themeManager.currentTheme.style.cardRadius)
                // 実際のカードと同じ理由で影は付けない（TravelPlanCard を参照）
                .padding(.horizontal, 20)
                // ScrollView直下は中央揃えになるため、実際のカードと同じ左端に寄せる
                .frame(maxWidth: .infinity, alignment: .leading)
            case .empty:
                emptyTravelPlansView
            case .content(let plans):
                travelPlansListView(plans: plans)
            }
        }
    }

    /// ゴミ箱に何か入っているときだけ、旅行計画の下に入口を出す。
    /// 消した直後に「戻したい」と思う場所はここなので、プロフィールの奥だけに置かない
    @ViewBuilder
    private var recentlyDeletedLink: some View {
        let count = travelPlanViewModel.recentlyDeleted.count
        if count > 0 {
            NavigationLink(destination: RecentlyDeletedTravelPlansView().environmentObject(travelPlanViewModel)) {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                        .font(.caption)
                    Text("最近削除した旅行計画（\(count)）")
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                }
                .foregroundColor(themeManager.currentTheme.secondaryText)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
    }

    private var planEventsTitleSection: some View {
        HStack {
            Text("予定計画")
                .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)
                .font(chipStyle.hasDisplayFont
                      ? chipStyle.displayFont(size: 23)
                      : .title.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            sectionRule("PLANS")

            Spacer()

            // 予定があるときだけ出す。選択中は追加を隠して、やることを1つにする
            if !selectablePlans.isEmpty || isSelectingPlans {
                Button(isSelectingPlans ? String(localized: "完了") : String(localized: "選択")) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isSelectingPlans.toggle()
                        selectedPlanIDs = []
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondary)
            }

            if !isSelectingPlans {
                sectionAddButton(label: String(localized: "予定を追加")) { showAddPlan = true }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    /// 予定の絞り込みはタグで行う。
    ///
    /// 以前は種別（おでかけ／日常／記念日）のタブだったが、種別は作るときに
    /// どの項目を聞くかの区別でしかない。仕事か遊びかで探したい人にとっては
    /// 絞り込みの軸にならないので、タグに置き換えた。
    /// 旅行計画のタブと同じ理由で横スクロールにする（`tabSelectionSection` を参照）
    private var planTabSelectionSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                planFilterButton(
                    for: .all,
                    label: String(localized: "すべて"),
                    fill: themeManager.currentTheme.secondary,
                    onFill: themeManager.currentTheme.light
                )

                ForEach(tagManager.tags) { tag in
                    planFilterButton(
                        for: .tag(tag.id),
                        label: tag.name,
                        // 塗りは白文字が読める濃さまで落とす
                        fill: ThemePreset.readableTint(tag.color, on: .white),
                        onFill: .white
                    )
                }

                if hasUntaggedPlans {
                    planFilterButton(
                        for: .untagged,
                        label: String(localized: "未分類"),
                        fill: themeManager.currentTheme.secondary,
                        onFill: themeManager.currentTheme.light
                    )
                }

                managePlanTagsButton
            }
            .padding(.horizontal, 20)
        }
    }

    /// 絞り込み行の末尾に置くタグ管理の口。
    /// 絞り込みたいと思った場所で、そのまま整理までできるようにする
    private var managePlanTagsButton: some View {
        Button(action: { showManagePlanTags = true }) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule().strokeBorder(themeManager.currentTheme.secondaryText.opacity(0.25), lineWidth: 1)
                )
        }
        .accessibilityLabel("タグを管理")
    }

    private var planEventsListSection: some View {
        VStack(spacing: 15) {
            switch planListState {
            case .loading:
                VStack(spacing: 15) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("予定を読み込み中...")
                        .font(.subheadline)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            case .empty:
                emptyPlanEventsView
            case .content(let plans):
                planEventsListView(plans: plans)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    // MARK: - Helper Views
    private func tabButton(for tab: TabType) -> some View {
        Button(action: {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.7)) {
                selectedTab = tab
            }
        }) {
            Text(tab.displayName)
                .font(.callout)
                .fontWeight(selectedTab == tab ? .semibold : .regular)
                .foregroundColor(
                    chipTextColor(isSelected: selectedTab == tab,
                                  onFill: themeManager.currentTheme.light)
                )
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, chipStyle.decor == .ticket ? 14 : 12)
                .padding(.vertical, 7)
                .frame(minHeight: chipStyle.decor == .ticket ? 44 : 0)
                .background {
                    chipChrome(isSelected: selectedTab == tab,
                               fill: themeManager.currentTheme.secondary,
                               geometryID: "TAB")
                }
        }
    }

    private func planFilterButton(for filter: PlanFilter, label: String, fill: Color, onFill: Color) -> some View {
        let isSelected = selectedPlanFilter == filter

        return Button(action: {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.7)) {
                selectedPlanFilter = filter
            }
        }) {
            Text(label)
                .font(.callout)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundColor(chipTextColor(isSelected: isSelected, onFill: onFill))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, chipStyle.decor == .ticket ? 14 : 12)
                .padding(.vertical, 7)
                .frame(minHeight: chipStyle.decor == .ticket ? 44 : 0)
                .background { chipChrome(isSelected: isSelected, fill: fill) }
        }
    }

    private var chipStyle: ThemeStyle { themeManager.currentTheme.style }

    private func chipTextColor(isSelected: Bool, onFill: Color) -> Color {
        guard chipStyle.decor == .ticket else {
            return isSelected ? onFill : themeManager.currentTheme.secondaryText
        }
        // 切符仕立てでは、選択中は紙を反転させて刷り込んだように見せる
        return isSelected
            ? themeManager.currentTheme.cardBackground2
            : themeManager.currentTheme.secondaryText
    }

    /// チップの外枠。丸のままか、角を落として版ズレの影を敷くか
    @ViewBuilder
    private func chipChrome(isSelected: Bool, fill: Color, geometryID: String = "PLAN_TAB") -> some View {
        let theme = themeManager.currentTheme

        switch chipStyle.decor {
        case .ticket:
            let radius = chipStyle.radiusSmall
            RoundedRectangle(cornerRadius: radius)
                .fill(isSelected ? theme.text : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(isSelected ? theme.text : theme.cardBorder, lineWidth: 1)
                )
                .offsetShadow(isSelected ? chipStyle.offsetShadow : 0,
                              color: theme.primary,
                              cornerRadius: radius)

        case .plain:
            if isSelected {
                Capsule()
                    .fill(fill)
                    .matchedGeometryEffect(id: geometryID, in: animation)
            }
        }
    }

    private var isTravelPlansEmpty: Bool {
        if case .empty = travelPlansState { return true }
        return false
    }

    /// 前回の控えを読むだけで開く
    private var backupButton: some View {
        Button {
            showsBackup = true
        } label: {
            Label("前回の控えを見る（日程・予約番号・持ち物）", systemImage: "doc.text.magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(addTravelTintColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: themeManager.currentTheme.style.radiusMedium)
                        .stroke(addTravelTintColor.opacity(0.5), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showsBackup) {
            if let backup {
                TravelPlanBackupView(backup: backup)
            }
        }
    }

    /// 「旅行計画が見えなくなりました」の知らせ。
    ///
    /// 2.9 までは空の一覧が出るだけで、慌ててアプリを消したりアカウントを消したりしかねなかった。
    /// 何件あったかと、まず何をすればいいか（診断・控え）を出す
    private func planDropNotice(_ drop: (from: Int, date: Date)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.icloud.fill")
                    .font(.title3)
                    .foregroundColor(addTravelTintColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("旅行計画が見えなくなりました（\(drop.from)件）")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(themeManager.currentTheme.adaptiveText(for: colorScheme))
                    Text("\(drop.date.formatted(.dateTime.month().day().hour().minute()))ごろから見えていません。iCloud とのつながりが変わると、一時的に見えなくなることがあります。アプリやアカウントは削除せず、まずデータの診断で、どこに残っているかを確かめてください。")
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                Button {
                    showsDataDiagnostics = true
                } label: {
                    Label("データの診断", systemImage: "stethoscope")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(addTravelTintColor)
                        .foregroundColor(.white)
                        .cornerRadius(AppRadius.medium)
                }
                .buttonStyle(.plain)
                Button("閉じる") {
                    withAnimation { dismissedPlanDropAt = drop.date.timeIntervalSince1970 }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)
                .padding(.horizontal, 8)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: themeManager.currentTheme.style.radiusMedium)
                .fill(addTravelTintColor.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: themeManager.currentTheme.style.radiusMedium)
                .stroke(addTravelTintColor.opacity(0.35), lineWidth: 1)
        )
    }

    /// 控えを読み直す。一覧が空になったときや、iCloud の状態が変わったときに呼ぶ
    private func reloadBackup() {
        unexplainedDrop = SyncDiagnosticsLog.unexplainedDropToZero(in: SyncDiagnosticsLog.entries())
        guard let userId = authVM.userId else { backup = nil; return }
        DispatchQueue.global(qos: .utility).async {
            let loaded = TravelPlanBackupStore.load(userId: userId)
            DispatchQueue.main.async { backup = loaded }
        }
    }

    private var emptyTravelPlansView: some View {
        VStack(alignment: .leading, spacing: 10) {
            emptyAddCard(
                title: String(localized: "旅行計画を作成"),
                subtitle: String(localized: "日程・費用・持ち物をまとめて残せます")
            ) {
                showAddTravelPlan = true
            }

            // 前に作った旅行計画が見えないとき、慌ててアプリを消してしまわないように、
            // データの診断で端末と iCloud のどちらに残っているかを確かめてもらう（`DataDiagnosticsView`）
            Button {
                showsDataDiagnostics = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "questionmark.circle")
                        .font(.caption)
                    Text("以前の旅行計画が見当たらないときは")
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                }
                .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showsDataDiagnostics) {
                DataDiagnosticsView()
                    .environmentObject(authVM)
            }
        }
        .padding(.horizontal, 20)
    }

    /// 1件も無いときの追加口。
    ///
    /// アプリを入れて最初に見る画面がこれなので、旅行計画・予定計画で
    /// 形が違うと別の機能に見える。両方ともこのカードに統一する。
    /// 点線なのは、1件作った後に出る追加口（`addTravelPlanButton` /
    /// `addPlanButton`）と同じ「これから増える場所」の見た目に揃えるため。
    /// 中身が透けると＋の抜きが背景を拾って濁るので、チップは丸と記号で組む
    private func emptyAddCard(title: String, subtitle: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(themeManager.currentTheme.secondary)
                        .frame(width: 56, height: 56)
                        .shadow(color: themeManager.currentTheme.secondary.opacity(0.35), radius: 6, x: 0, y: 3)

                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(themeManager.currentTheme.light)
                }

                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundColor(themeManager.currentTheme.adaptiveText(for: colorScheme))

                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundColor(themeManager.currentTheme.adaptiveText(for: colorScheme).opacity(0.6))
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
            .padding(.horizontal, 20)
            .background(
                // 背景のグラデーションは上が濃く下は白に近い。
                // 単色を敷くとどちらかで沈むため、下地の明るさに追従する材質にする
                RoundedRectangle(cornerRadius: themeManager.currentTheme.style.cardRadius)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: themeManager.currentTheme.style.cardRadius)
                    .strokeBorder(
                        addTravelTintColor.opacity(0.45),
                        style: StrokeStyle(lineWidth: 1.5, dash: [8, 6])
                    )
            )
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func travelPlansListView(plans: [TravelPlan]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 15) {
                ForEach(plans) { plan in
                    TravelPlanCard(
                        plan: plan,
                        onDelete: {
                            planToDelete = plan
                            showDeleteConfirmation = true
                        },
                        zoomNamespace: cardZoom
                    )
                    .environmentObject(travelPlanViewModel)
                    .edgeScrollTransition(axis: .horizontal)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.3).combined(with: .opacity),
                        removal: .opacity
                    ))
                }

                addTravelPlanButton
            }
            .padding(.horizontal, 20)
        }
        .animation(.spring(response: 0.7, dampingFraction: 0.6), value: plans.count)
    }

    /// 横並びの末尾に置く追加口。写真の入ったカードと張り合わないよう、
    /// 同じ角丸のまま点線の枠だけにして「これから埋める1枚」に見せる。
    /// 影は付けない（`TravelPlanCard` と同じ理由で、帯からはみ出した分が切り取られる）
    /// 角の丸みは旅行計画のカードと同じ（テーマで変わる）
    private var addTravelPlanButton: some View {
        Button(action: {
            showAddTravelPlan = true
        }) {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(addTravelTintColor.opacity(0.16))
                        .frame(width: 52, height: 52)
                    Circle()
                        .strokeBorder(addTravelTintColor.opacity(0.5), lineWidth: 1.5)
                        .frame(width: 52, height: 52)

                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(addTravelTintColor)
                }

                Text("旅行計画を追加")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundColor(addTravelTintColor)
            }
            .frame(width: 150, height: 200)
            .background(
                RoundedRectangle(cornerRadius: themeManager.currentTheme.style.cardRadius)
                    .fill(addTravelTintColor.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: themeManager.currentTheme.style.cardRadius)
                    .strokeBorder(
                        addTravelTintColor.opacity(0.45),
                        style: StrokeStyle(lineWidth: 1.5, dash: [8, 6])
                    )
            )
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private var addTravelTintColor: Color {
        tintOnBackground(themeManager.currentTheme.xprimary)
    }

    private var joinTintColor: Color {
        ThemePreset.readableTint(
            themeManager.currentTheme.secondary,
            on: colorScheme == .dark
                ? themeManager.currentTheme.backgroundDark
                : themeManager.currentTheme.backgroundLight
        )
    }

    /// 背景のグラデーションの上に直接置く色。
    /// テーマ色をそのまま使うと、デフォルトカラーでは青い背景に青が沈み、
    /// オレンジは明るすぎて読めない。カードの上に載る前提の
    /// `backgroundLight` ではなく、実際に敷かれているグラデーションで判定する
    private func tintOnBackground(_ color: Color) -> Color {
        ThemePreset.readableTint(
            color,
            on: colorScheme == .dark
                ? themeManager.currentTheme.gradientDark
                : themeManager.currentTheme.gradientLight
        )
    }

    private var emptyPlanEventsView: some View {
        emptyAddCard(title: String(localized: "まだ予定がありません")) {
            showAddPlan = true
        }
    }

    /// いま一覧に出ている予定（選択の対象）
    private var selectablePlans: [Plan] {
        currentFilteredPlans + futureFilteredPlans
    }

    /// 選んでいて、いま一覧に出ている予定。
    /// 選択中にタグで絞り込みを変えると、見えなくなった予定の選択が残るため、見えているものだけ数える
    private var selectedVisiblePlans: [Plan] {
        selectablePlans.filter { selectedPlanIDs.contains($0.id) }
    }

    /// 選択中だけ一覧の上に出す。全部選ぶ・まとめて消す
    private var bulkPlanActionBar: some View {
        let selectedCount = selectedVisiblePlans.count
        let allSelected = !selectablePlans.isEmpty && selectedCount == selectablePlans.count

        return HStack {
            Button(allSelected ? String(localized: "選択を解除") : String(localized: "すべて選択")) {
                selectedPlanIDs = allSelected ? [] : Set(selectablePlans.map(\.id))
            }
            .font(.subheadline)
            .foregroundColor(themeManager.currentTheme.secondary)

            Spacer()

            Button {
                showBulkPlanDeleteConfirmation = true
            } label: {
                Label(selectedCount == 0 ? String(localized: "削除") : String(localized: "\(selectedCount)件を削除"), systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(selectedCount == 0
                             ? themeManager.currentTheme.secondaryText.opacity(0.5)
                             : themeManager.currentTheme.error)
            .disabled(selectedCount == 0)
        }
        .padding(.vertical, 4)
    }

    private func deleteSelectedPlans() {
        let targets = selectedVisiblePlans
        Task {
            await plansViewModel.deletePlans(targets)
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.2)) {
                    selectedPlanIDs = []
                    isSelectingPlans = false
                }
            }
        }
    }

    private func planEventsListView(plans: [Plan]) -> some View {
        // 外側のScrollViewでスクロールするため、ここではVStackのみ
        // （縦ScrollViewのネストはスクロールが取り合いになり操作が不安定になる）
        VStack(spacing: 10) {
            if isSelectingPlans {
                bulkPlanActionBar
            }

            PlanEventSectionView(
                title: String(localized: "今日の予定"),
                plans: currentFilteredPlans,
                viewModel: plansViewModel,
                onDelete: { plan in
                    planEventToDelete = plan
                    showPlanDeleteConfirmation = true
                },
                selection: isSelectingPlans ? $selectedPlanIDs : nil
            )
            .animation(.spring(response: 0.7, dampingFraction: 0.6), value: currentFilteredPlans.count)

            PlanEventSectionView(
                title: String(localized: "今後の予定"),
                plans: futureFilteredPlans,
                viewModel: plansViewModel,
                onDelete: { plan in
                    planEventToDelete = plan
                    showPlanDeleteConfirmation = true
                },
                selection: isSelectingPlans ? $selectedPlanIDs : nil
            )
            .animation(.spring(response: 0.7, dampingFraction: 0.6), value: futureFilteredPlans.count)

            if !isSelectingPlans {
                addPlanButton
            }
        }
        .padding(.horizontal, 1)
        .animation(.spring(response: 0.7, dampingFraction: 0.6), value: plans.count)
    }

    /// 一覧の末尾に置く追加口。予定カードと同じ形・同じ左端のまま、
    /// 点線と薄い塗りで「まだ中身が無い次の1枚」に見せる。
    /// 面で塗りつぶすと iOS では無効状態の色に見えてしまうため
    /// 角の丸みは予定カードと同じ（テーマで変わる）。数字で決め打ちすると、
    /// 角の小さいテーマで、隣のカードと形が違って見える
    private var addPlanButton: some View {
        Button(action: {
            showAddPlan = true
        }) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppRadius.medium)
                        .fill(
                            LinearGradient(
                                colors: [addAccentColor, addAccentColor.opacity(0.65)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 34, height: 34)
                        .shadow(color: addAccentColor.opacity(0.3), radius: 4, x: 0, y: 2)

                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(themeManager.currentTheme.light)
                }

                Text("予定を追加")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundColor(addLabelColor)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: themeManager.currentTheme.style.rowRadius)
                    .fill(addAccentColor.opacity(colorScheme == .dark ? 0.12 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: themeManager.currentTheme.style.rowRadius)
                    .strokeBorder(
                        addAccentColor.opacity(0.35),
                        style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
                    )
            )
        }
        .buttonStyle(ScaleButtonStyle())
    }

    /// 予定カード（`PlanEventCardView`）の主役色と揃える。
    /// accent2 はテーマごとに白にも黒にもなり、薄く敷くと消えるテーマがある
    private var addAccentColor: Color {
        themeManager.currentTheme.xprimary
    }

    private var addLabelColor: Color {
        colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
    }


    private var backgroundGradient: some View {
        LinearGradient(
            gradient: Gradient(colors: colorScheme == .dark ? [themeManager.currentTheme.gradientDark, themeManager.currentTheme.dark] : [themeManager.currentTheme.gradientLight, themeManager.currentTheme.light]),
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    // MARK: - Helper Methods
    private func sortPlansForAllTab(plan1: TravelPlan, plan2: TravelPlan, at date: Date) -> Bool {
        let plan1Ongoing = isOngoing(plan: plan1, at: date)
        let plan2Ongoing = isOngoing(plan: plan2, at: date)
        let plan1Future = isFuture(plan: plan1, at: date)
        let plan2Future = isFuture(plan: plan2, at: date)

        if plan1Ongoing && !plan2Ongoing {
            return true
        } else if !plan1Ongoing && plan2Ongoing {
            return false
        } else if plan1Future && !plan2Future {
            return true
        } else if !plan1Future && plan2Future {
            return false
        } else if plan1Future && plan2Future {
            return plan1.startDate < plan2.startDate
        } else {
            return plan1.startDate > plan2.startDate
        }
    }

    private func isOngoing(plan: TravelPlan, at date: Date) -> Bool {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let planStart = calendar.startOfDay(for: plan.startDate)
        let planEnd = calendar.startOfDay(for: plan.endDate)
        return startOfDay >= planStart && startOfDay <= planEnd
    }

    private func isFuture(plan: TravelPlan, at date: Date) -> Bool {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let planStart = calendar.startOfDay(for: plan.startDate)
        return planStart > startOfDay
    }

    private func isPast(plan: TravelPlan, at date: Date) -> Bool {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let planEnd = calendar.startOfDay(for: plan.endDate)
        return planEnd < startOfDay
    }
}

// MARK: - Tab Type
extension EnjoyWorldView {
    enum TabType: String, CaseIterable, Identifiable {
        case all = "すべて"
        case ongoing = "進行中"
        case upcoming = "今後の旅行"
        case past = "過去の旅行"

        var id: String { rawValue }

        var displayName: String { rawValue.localizedForDisplay }
    }

    /// 予定一覧の絞り込み。タグ1つか、全部か、タグの付いていないものか。
    /// 複数のタグを同時に選べるようにすると AND か OR かの説明が要るので、単一選択にしている
    enum PlanFilter: Hashable {
        case all
        case tag(String)
        case untagged
    }
}

// MARK: - Preview
#Preview {
    let authVM = AuthViewModel()
    let travelPlanVM = TravelPlanViewModel()
    let plansVM = PlansViewModel()

    return EnjoyWorldView()
        .environmentObject(authVM)
        .environmentObject(travelPlanVM)
        .environmentObject(plansVM)
}
