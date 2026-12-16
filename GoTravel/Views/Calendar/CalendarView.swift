import Foundation
import SwiftUI

// MARK: - Calendar Timeline Item Model
struct CalendarTimelineItem: Identifiable {
    /// 行の目印。**予定の種類と予定の id から決まる、変わらない値にする。**
    ///
    /// 以前は `UUID()` で、一覧を作り直すたびに別の行になっていた。旅行計画を開いた直後に
    /// 計画が保存し直される（目的地の座標を引き直す・共有を最新にする）と、裏のカレンダーの
    /// 一覧が作り直され、開いた行が消えたとみなされて詳細画面が勝手に閉じていた
    var id: String {
        let typeKey: String
        switch type {
        case .dailyPlan: typeKey = "daily"
        case .outingPlan: typeKey = "outing"
        case .anniversary: typeKey = "anniversary"
        case .travel: typeKey = "travel"
        case .external: typeKey = "external"
        }
        return "\(typeKey):\(relatedPlan?.id ?? relatedTravelPlan?.id ?? externalEvent?.id ?? title)"
    }
    let time: Date
    let title: String
    let subtitle: String?
    let type: CalendarItemType
    let relatedPlan: Plan?
    let relatedTravelPlan: TravelPlan?

    /// 本当に時刻を持っているか。
    ///
    /// おでかけ・記念日・旅行は日付だけの予定で、`time` には並べ替えのために
    /// その日の 0:00 を入れている。**これを時刻として扱ってはいけない。**
    /// 「過ぎた予定」の判定に混ぜると、日付が変わった瞬間に
    /// 0:00 の予定として過去扱いになり、当日なのに薄く表示されてしまう
    var hasTime: Bool = false
    /// iPhone のカレンダーの予定（`.external` のときだけ）。見るだけで、開く画面は無い
    var externalEvent: ExternalCalendarEvent? = nil
}

enum CalendarItemType {
    case dailyPlan
    case outingPlan
    case anniversary
    case travel
    /// iPhone のカレンダーの予定（3.0。`CalendarExportService.externalEvents`）
    case external
}

struct CalendarView: View {
    @EnvironmentObject var viewModel: PlansViewModel
    @EnvironmentObject var travelViewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @ObservedObject var tagManager = PlanTagManager.shared
    @State private var selectedDate = Date()
    /// 長押しされた日。履歴から作る一覧を出すために持つ。
    /// `Date` は Identifiable ではないので、シートに渡すために包む
    @State private var historyTarget: HistoryTarget?

    private struct HistoryTarget: Identifiable {
        let id = UUID()
        let date: Date
    }
    @State private var currentMonth = Date()
    /// iPhone のカレンダーの予定（見ている月の分）。出す設定のときだけ入る
    @State private var externalEvents: [ExternalCalendarEvent] = []
    /// どのカテゴリ（カレンダー）を見ているか（3.0）。閉じても覚えておく
    @AppStorage("calendarCategorySelection") private var categorySelectionKey = "all"
    /// 選んでいるタグ。選んでいる間は、そのタグの予定だけを出す（どれかが付いていれば出す）
    @State private var selectedTagIDs: Set<String> = []
    @State private var editingCategory: PlanCategory?
    @State private var showsNewCategory = false
    @State private var showsTagFilter = false
    /// 共有カレンダーを作る（共有をはじめからオンにしたカテゴリの作成）
    @State private var showsNewSharedCategory = false
    @State private var showsJoin = false
    /// 「カレンダーを共有できます」の案内を閉じたか（1回だけ出す）
    @AppStorage("calendarShareTipDismissed") private var shareTipDismissed = false
    /// 月の見せ方（3.5）。点（今まで）か、マスに予定の名前が並ぶタイルか。閉じても覚えておく
    @AppStorage("calendarDisplayStyle") private var displayStyleRaw = CalendarDisplayStyle.dots.rawValue
    /// Travory の予定（予定と旅行計画）を出すか。カレンダーの上の出どころのボタンで切り替える
    @AppStorage("calendarShowsTravory") private var showsTravory = true
    /// カレンダーの一覧（題名を押すと出る）と、閉じたあとに行うこと
    @State private var showsCategoryList = false
    @State private var pendingCategoryAction: PlanCategoryListSheet.Action?
    /// .ics の読み込み（3.0）。メニューから選ぶか、「Travory で開く」で届く
    @State private var showsICSImporter = false
    @ObservedObject private var icsInbox = ICSImportInbox.shared
    @ObservedObject private var quickAddInbox = QuickAddInbox.shared
    @ObservedObject private var categoryManager = PlanCategoryManager.shared
    @ObservedObject private var calendarService = CalendarExportService.shared
    /// すぐ作る画面（4.4）。カレンダーの＋はまずこちらを開き、詳しく入れたいときだけ `addDetail` へ続ける。
    /// 開く日・時刻を一緒に持たせて開く。別の状態に入れてから開くと、画面が前の値のまま作られることがあった
    @State private var quickAdd: AddPlanRequest?
    /// 1行で入れる画面（4.4。アクションボタン・コントロールセンターの「予定を入れる」から）
    @State private var showsOneLine = false
    /// 今までの作る画面
    @State private var addDetail: AddPlanRequest?
    /// すぐ作る画面を閉じ終わってから、詳しく入れる画面を開くための預かり
    @State private var pendingDetail: AddPlanRequest?
    /// 時間割で動かした予定（4.4）。少しのあいだ「元に戻す」を出す
    @State private var movedPlan: MovedPlan?

    struct MovedPlan: Equatable {
        let id = UUID()
        let before: Plan
        let message: String

        static func == (lhs: MovedPlan, rhs: MovedPlan) -> Bool { lhs.id == rhs.id }
    }
    /// 時間割の空いた時間を押して作るときの日時（4.4）。ほかの＋から作るときは nil
    /// 予定を探す（4.4）
    @State private var showsSearch = false
    /// どの国の祝日を出すか（4.4）。空は「まだ選んでいない」で、端末の地域から決める
    @AppStorage(HolidayRegion.storageKey) private var holidayRegionRaw = ""
    @State private var dragOffset: CGFloat = 0
    @State private var isTimelineExpanded = false
    /// カレンダーの下の端。下の予定のシートを、その下に収める（6段の月で最後の段が隠れないように。3.8）
    @State private var calendarBottom: CGFloat = 0
    /// 予定の名前の表示の、日のマス1つの幅。祝日の名前が日付の横に入るかを決める（4.4）
    @State private var tileCellWidth: CGFloat = 0
    @State private var hasLoadedData = false
    @State private var showAuthError = false
    @Environment(\.colorScheme) var colorScheme
    @Namespace private var animation

    private let calendar: Calendar = {
        var cal = Calendar.current
        cal.firstWeekday = 2  // 2 = 月曜日始まり (1 = 日曜日, 2 = 月曜日)
        return cal
    }()
    /// 月曜はじまりの曜日。日本語は「月 火 水…」、英語は「Mon Tue Wed…」
    private let daysOfWeek: [String] = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLanguage.locale
        let symbols = calendar.shortStandaloneWeekdaySymbols
        return Array(symbols[1...]) + [symbols[0]]
    }()

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                LinearGradient(
                    // 下端は純黒（dark）ではなくテーマの地の色に落とす。
                    // 下部シートと同じ色だと境目が消えるので、シート側は一段上げた面を使う
                    gradient: Gradient(colors: colorScheme == .dark ? [themeManager.currentTheme.gradientDark, themeManager.currentTheme.backgroundDark] : [themeManager.currentTheme.gradientLight, themeManager.currentTheme.light]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                // Calendar content
                VStack(spacing: 0) {
                    monthNavigationHeader

                    // 予定の出どころ（Travory・iCloud・Google…）。押して出す・出さない
                    sourceChips

                    // カレンダーを共有できることを、1回だけ知らせる（3.0）
                    if showsShareTip {
                        shareTip
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                    }

                    // タグで絞っているときだけ、何で絞っているかを小さく出す（3.0）
                    if !selectedTagIDs.isEmpty {
                        tagFilterSummary
                            .padding(.bottom, 10)
                    }

                    if displayStyle.isMonth {
                        monthCalendarGrid
                            .padding(.horizontal, 16)
                            .background(GeometryReader { proxy in
                                Color.clear
                                    .onAppear { calendarBottom = proxy.frame(in: .named("calendarRoot")).maxY }
                                    .onChange(of: proxy.frame(in: .named("calendarRoot")).maxY) { _, value in
                                        calendarBottom = value
                                    }
                            })
                            .padding(.bottom, 20)

                        Spacer()
                    } else {
                        scheduleView
                            .padding(.horizontal, 8)
                            .overlay(alignment: .bottom) { movedPlanBanner }
                    }
                }
                // iPad・Mac の広い画面では読みやすい幅にそろえる。窓いっぱいだと、
                // 共有の案内のボタンが横長の棒になり、日付のマスも間延びしていた（iPhone では何もしない）
                .readableWidth()
                .blur(radius: isTimelineExpanded && displayStyle.isMonth ? 4 : 0)
                .opacity(isTimelineExpanded && displayStyle.isMonth ? 0.6 : 1.0)

                // Dimming overlay when sheet is expanded
                if isTimelineExpanded && displayStyle.isMonth {
                    Color.black.opacity(0.2)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                isTimelineExpanded = false
                            }
                        }
                }
                // Bottom timeline card。週・1日の時間割では、予定は時間割に出ているので出さない（4.4）
                if displayStyle.isMonth {
                    BottomTimelineCard(
                        selectedDate: selectedDate,
                        timelineItems: dailyTimeline,
                        isExpanded: $isTimelineExpanded,
                        onAddPlan: { quickAdd = AddPlanRequest(date: selectedDate) },
                        collapsedFraction: 0.4,
                        calendarBottom: calendarBottom,
                        holidayName: holidayName(on: selectedDate)
                    )
                    .environmentObject(viewModel)
                    .environmentObject(travelViewModel)
                    // 下の予定のシートも、上のカレンダーと同じ幅にそろえる
                    .readableWidth(alignment: .bottom)
                    .ignoresSafeArea(.keyboard, edges: .bottom)
                }
            }
            .coordinateSpace(name: "calendarRoot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            selectedDate = Date()
                            currentMonth = Date()
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar.circle.fill")
                            Text("今日")
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(themeManager.currentTheme.secondary)
                    }
                }

                // 題名はカテゴリ（カレンダー）の切り替え（3.0）。押すとカテゴリを選べる
                ToolbarItem(placement: .principal) {
                    categoryMenu
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        displayStyleMenu

                        // 予定を探す（4.4）
                        Button {
                            showsSearch = true
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.title3)
                                .foregroundColor(themeManager.currentTheme.secondary)
                        }
                        .accessibilityLabel("予定を探す")

                        // タグで絞り込む。選んでいる間は塗りつぶしのアイコンにする
                        Button {
                            showsTagFilter = true
                        } label: {
                            Image(systemName: selectedTagIDs.isEmpty
                                  ? "line.3.horizontal.decrease.circle"
                                  : "line.3.horizontal.decrease.circle.fill")
                                .font(.title3)
                                .foregroundColor(themeManager.currentTheme.secondary)
                        }
                        .accessibilityLabel("タグで絞り込む")

                        Button(action: {
                            quickAdd = AddPlanRequest(date: selectedDate)
                        }) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundColor(themeManager.currentTheme.secondary)
                        }
                        .accessibilityLabel("予定を追加")
                    }
                }
            }
            .sheet(isPresented: $showsCategoryList, onDismiss: runPendingCategoryAction) {
                PlanCategoryListSheet(selection: categorySelection,
                                      onSelect: { categorySelectionBinding.wrappedValue = $0 },
                                      onAction: { pendingCategoryAction = $0 })
                    .environmentObject(authVM)
                    .environmentObject(viewModel)
                    .environmentObject(travelViewModel)
            }
            .sheet(isPresented: $showsTagFilter) {
                PlanTagFilterSheet(tags: filterTags, selectedIDs: $selectedTagIDs,
                                   categoryName: categorySelectionName)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showsNewSharedCategory) {
                PlanCategoryEditorView(editing: nil, sharesOnCreate: true) { created in
                    categorySelectionKey = PlanCategorySelection.category(created.id).storageKey
                }
            }
            .sheet(isPresented: $showsJoin) {
                JoinTravelPlanView()
                    .environmentObject(travelViewModel)
            }
            .sheet(item: $editingCategory) { category in
                PlanCategoryEditorView(editing: category)
            }
            .sheet(isPresented: $showsNewCategory) {
                PlanCategoryEditorView(editing: nil) { created in
                    categorySelectionKey = PlanCategorySelection.category(created.id).storageKey
                }
            }
            .sheet(item: $historyTarget) { target in
                PlanHistoryPickerView(date: target.date) { plan in
                    createFromHistory(plan, on: target.date)
                }
                .environmentObject(viewModel)
            }
            .sheet(isPresented: $showsSearch) {
                CalendarSearchView(plans: viewModel.plans, travelPlans: travelViewModel.travelPlans,
                                   onSelect: jump(to:))
            }
            .sheet(item: $quickAdd, onDismiss: {
                // 「詳しく入れる」を押したときは、閉じ終わってから今までの作る画面を開く
                if let pendingDetail {
                    self.pendingDetail = nil
                    addDetail = pendingDetail
                }
            }) { request in
                QuickAddPlanSheet(date: request.date, initialTime: request.time, initialEndTime: request.endTime,
                                  categoryId: categorySelection.categoryIdForNewPlan,
                                  historyPlans: viewModel.plans,
                                  onSave: addPlan,
                                  onMoreDetails: { draft in
                                      pendingDetail = AddPlanRequest(date: draft.startDate, time: draft.time, draft: draft)
                                      quickAdd = nil
                                  })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $addDetail) { request in
                // 選んでいる日で始める。今日の日付で始まると、
                // 8月30日を見ていても8月30日の予定は作れない
                // 見ているカテゴリに入れ始める（「すべて」を見ているときは自分用）
                // すぐ作る画面で入れた内容があれば、それを引き継ぐ（4.4）
                AddPlanView(historyPlans: viewModel.plans, initialDate: request.date,
                            initialTime: request.time,
                            initialCategoryId: categorySelection.categoryIdForNewPlan,
                            draft: request.draft, onSave: addPlan)
            }
            .fileImporter(isPresented: $showsICSImporter, allowedContentTypes: ICSImportFile.contentTypes) { result in
                guard case .success(let url) = result else { return }
                icsInbox.open(url)
            }
            .sheet(item: $icsInbox.file) { file in
                // 見ているカテゴリに入れ始める（「すべて」を見ているときは自分用）
                ICSImportView(file: file, initialCategoryId: categorySelection.categoryIdForNewPlan)
                    .environmentObject(viewModel)
                    .environmentObject(authVM)
            }
            .sheet(isPresented: $showsOneLine) {
                OneLinePlanSheet(categoryId: categorySelection.categoryIdForNewPlan, onSave: addPlan)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            // コントロールセンターやアクションボタンから。1行で入れる画面を出す
            .onChange(of: quickAddInbox.isPending) { _, pending in
                if pending { openQuickAddFromOutside() }
            }
            .onAppear { if quickAddInbox.isPending { openQuickAddFromOutside() } }
            .alert("ファイルを読めませんでした", isPresented: $icsInbox.failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(".ics ファイルか確かめて、もう一度お試しください。")
            }
            .alert("認証が必要です", isPresented: $showAuthError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("予定を保存するには、アプリを再起動してApple IDでサインインしてください。")
            }
            .onAppear(perform: reloadExternalEvents)
            .onChange(of: currentMonth) { _, _ in reloadExternalEvents() }
            .onChange(of: calendarService.eventsRevision) { _, _ in reloadExternalEvents() }
            .onChange(of: calendarService.showsExternalEvents) { _, _ in reloadExternalEvents() }
            .onChange(of: calendarService.hiddenCalendarIds) { _, _ in reloadExternalEvents() }
            .task {
                // Core DataのFetchedResultsControllerをセットアップ（初回のみ）
                if !hasLoadedData, let userId = authVM.userId {
                    hasLoadedData = true
                    viewModel.setupFetchedResultsController(userId: userId)
                    travelViewModel.setupFetchedResultsController(userId: userId)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - カテゴリとタグ（3.0）

    /// 覚えているカテゴリがこの端末に無い（消した・まだ同期で届いていない・別の環境で作った）ときは「すべて」で見る。
    /// 無いカテゴリで絞ると、題名は「自分用」なのに予定が1つも出なくなる。
    /// 覚えている値は書き換えない（同期で届けば、そのカテゴリに戻る）
    private var categorySelection: PlanCategorySelection {
        let stored = PlanCategorySelection(storageKey: categorySelectionKey)
        if case .category(let id) = stored, categoryManager.category(for: id) == nil {
            return .all
        }
        return stored
    }

    private var categorySelectionBinding: Binding<PlanCategorySelection> {
        Binding(
            get: { categorySelection },
            set: { newValue in
                withAnimation(.easeInOut(duration: 0.2)) {
                    categorySelectionKey = newValue.storageKey
                    // カテゴリを変えたら、タグの絞り込みは外す（タグはカテゴリごとに違う）
                    selectedTagIDs = []
                }
            }
        )
    }

    /// 題名に出すカテゴリの名前
    private var categorySelectionName: String {
        switch categorySelection {
        case .all: return String(localized: "すべて")
        case .personal: return PlanCategory.personalName
        case .category(let id): return categoryManager.name(for: id)
        }
    }

    /// 題名のカテゴリの切り替え。押すとカレンダーの一覧（`PlanCategoryListSheet`）が出て、
    /// 切り替え・編集・共有・iPhone のカレンダー・読み込みはそこから行う
    private var categoryMenu: some View {
        let textColor = colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
        return Button {
            showsCategoryList = true
        } label: {
            HStack(spacing: 5) {
                if case .category(let id) = categorySelection, let category = categoryManager.category(for: id) {
                    Circle().fill(category.color).frame(width: 9, height: 9)
                    if category.isShared {
                        Image(systemName: "person.2.fill").font(.system(size: 11))
                    }
                }
                Text(categorySelectionName)
                    .font(.headline)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundColor(textColor)
        }
        .accessibilityLabel("カテゴリ：\(categorySelectionName)")
    }

    /// 一覧で選んだ動作を、一覧を閉じてから行う（シートの上にシートを重ねない）
    private func runPendingCategoryAction() {
        guard let action = pendingCategoryAction else { return }
        pendingCategoryAction = nil
        switch action {
        case .newCategory: showsNewCategory = true
        case .newSharedCategory: showsNewSharedCategory = true
        case .join: showsJoin = true
        case .importICS: showsICSImporter = true
        }
    }

    /// 共有したカテゴリが1つも無く、案内を閉じていなければ出す
    private var showsShareTip: Bool {
        !shareTipDismissed && !categoryManager.categories.contains(where: \.isShared)
    }

    private var shareTip: some View {
        let theme = themeManager.currentTheme
        // 地はテーマ色のグラデーションに、案内の面（secondary を 8%）を重ねた色。文字の色はそこから決める
        let ground = ThemePreset.composite(theme.secondary, over: theme.calendarScreenTop(for: colorScheme), opacity: 0.08)
        let textColor = ThemePreset.readableText(on: ground)
        let accent = theme.secondaryLabel(on: theme.calendarScreenTop(for: colorScheme), opacity: 0.08)
        let subText = ThemePreset.readableTint(theme.secondaryText, on: ground)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person.2.fill")
                    .font(.title3)
                    .foregroundColor(accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("カレンダーを家族や友達と共有できます")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(textColor)
                    Text("「家族」「友達」のようにカレンダーを分けて、予定を一緒に見て書けます。")
                        .font(.caption)
                        .foregroundColor(subText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation { shareTipDismissed = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundColor(subText)
                }
                .accessibilityLabel("閉じる")
            }
            HStack(spacing: 10) {
                Button {
                    showsNewSharedCategory = true
                } label: {
                    Text("共有カレンダーを作る")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(accent))
                        .foregroundColor(ThemePreset.readableText(on: accent))
                }
                Button {
                    showsJoin = true
                } label: {
                    Text("コードで参加")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().stroke(accent.opacity(0.5), lineWidth: 1))
                        .foregroundColor(accent)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: AppRadius.large).fill(themeManager.currentTheme.secondary.opacity(0.08)))
    }

    /// タグで絞っているときの表示。「✕」で絞り込みをやめる
    private var tagFilterSummary: some View {
        let names = tagManager.tags(for: Array(selectedTagIDs)).map(\.name).joined(separator: "・")
        return HStack(spacing: 8) {
            Button {
                showsTagFilter = true
            } label: {
                Label(names.isEmpty ? String(localized: "タグ") : names, systemImage: "number")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            Button {
                withAnimation { selectedTagIDs = [] }
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .accessibilityLabel("絞り込みをやめる")
        }
        .foregroundColor(themeManager.currentTheme.secondaryLabel(on: themeManager.currentTheme.calendarScreenTop(for: colorScheme),
                                                                  opacity: 0.12))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(themeManager.currentTheme.secondary.opacity(0.12)))
    }

    /// 絞り込みに出すタグ（「すべて」では全部、カテゴリを選んでいればそのカテゴリのタグ）
    private var filterTags: [PlanTag] {
        switch categorySelection {
        case .all: return tagManager.tags
        case .personal: return tagManager.tags(inCategory: nil)
        case .category(let id): return tagManager.tags(inCategory: id)
        }
    }

    /// カテゴリとタグで絞った予定
    private var visiblePlans: [Plan] {
        guard showsTravory else { return [] }
        return viewModel.plans.filter { plan in
            categorySelection.includes(categoryId: plan.categoryId)
                && (selectedTagIDs.isEmpty || !selectedTagIDs.isDisjoint(with: plan.tagIDs))
        }
    }

    /// 旅行計画と iPhone の予定はカテゴリに入らない。「すべて」と「自分用」で、タグを選んでいないときだけ出す
    private var showsUncategorized: Bool {
        categorySelection.showsUncategorized && selectedTagIDs.isEmpty
    }

    private var visibleTravelPlans: [TravelPlan] {
        showsTravory && showsUncategorized ? travelViewModel.travelPlans : []
    }

    /// iPhone のカレンダーの予定は、出どころのボタンで出し分ける（どのカテゴリを見ていても出せる）。
    /// タグで絞っているときは出さない（タグは Travory の予定にしか付かない）
    private var visibleExternalEvents: [ExternalCalendarEvent] {
        guard selectedTagIDs.isEmpty else { return [] }
        // iPhone の祝日カレンダーを出していると、Travory の祝日と同じものが2つ並ぶ。同じ日・同じ名前の終日の予定は出さない（4.4）
        guard holidayRegion != .off else { return externalEvents }
        return externalEvents.filter { event in
            !(event.isAllDay && holidayName(on: event.start) == event.title)
        }
    }

    // MARK: 祝日（4.4）

    private var holidayRegion: HolidayRegion { HolidayRegion.resolved(holidayRegionRaw) }

    private func holidayName(on date: Date) -> String? {
        HolidayCalendar.shared.holiday(on: date, region: holidayRegion)
    }

    /// 数字を赤くする日（祝日と日曜）。祝日を出さない設定なら赤くしない
    private func isRedDay(_ date: Date) -> Bool {
        guard holidayRegion != .off else { return false }
        return calendar.component(.weekday, from: date) == 1 || holidayName(on: date) != nil
    }

    // MARK: 予定の出どころ（Travory・iCloud・Google…）

    /// 月の下に1段だけ並べる。押すたびに出す・出さないを切り替える。
    /// iPhone のカレンダーを読めないときは、Travory だけなので出さない
    @ViewBuilder
    private var sourceChips: some View {
        let sources = calendarService.hasAccess ? calendarService.externalSources() : []
        if !sources.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    sourceChip(name: "Travory", color: themeManager.currentTheme.actionFill, isOn: showsTravory) {
                        withAnimation(.easeInOut(duration: 0.2)) { showsTravory.toggle() }
                    }
                    ForEach(sources) { source in
                        let isOn = calendarService.isShown(source)
                        sourceChip(name: source.name, color: source.color.map { Color(cgColor: $0) } ?? .gray, isOn: isOn) {
                            withAnimation(.easeInOut(duration: 0.2)) { calendarService.setShown(!isOn, source: source) }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 10)
        }
    }

    private func sourceChip(name: String, color: Color, isOn: Bool, action: @escaping () -> Void) -> some View {
        let theme = themeManager.currentTheme
        let ground = theme.calendarScreenTop(for: colorScheme)
        let label = isOn ? theme.secondaryLabel(on: ground, opacity: 0.12) : ThemePreset.readableTintEitherWay(theme.secondaryText, on: ground)
        return Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color.opacity(isOn ? 1 : 0.35))
                    .frame(width: 8, height: 8)
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                }
            }
            .foregroundColor(label)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(theme.secondary.opacity(isOn ? 0.12 : 0.04)))
            .overlay(Capsule().stroke(label.opacity(isOn ? 0 : 0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name)の予定")
        .accessibilityValue(isOn ? String(localized: "表示中") : String(localized: "非表示"))
    }

    // MARK: - Computed Properties
    private var selectedDatePlans: [Plan] {
        visiblePlans.filter { plan in
            isDateInPlanRange(date: selectedDate, plan: plan)
        }.sorted { plan1, plan2 in
            // 時系列順にソート (0時→24時)
            let time1 = plan1.time ?? calendar.startOfDay(for: plan1.startDate)
            let time2 = plan2.time ?? calendar.startOfDay(for: plan2.startDate)

            let components1 = calendar.dateComponents([.hour, .minute], from: time1)
            let components2 = calendar.dateComponents([.hour, .minute], from: time2)

            let minutes1 = (components1.hour ?? 0) * 60 + (components1.minute ?? 0)
            let minutes2 = (components2.hour ?? 0) * 60 + (components2.minute ?? 0)

            return minutes1 < minutes2
        }
    }

    private var dailyTimeline: [CalendarTimelineItem] {
        timelineItems(on: selectedDate)
    }

    /// その日の予定（下の一覧と、週・1日の時間割に出す）
    private func timelineItems(on selectedDate: Date) -> [CalendarTimelineItem] {
        // Daily plan items
        let dailyPlanItems = visiblePlans
            .filter { plan in
                plan.planType == .daily &&
                isDateInPlanRange(date: selectedDate, plan: plan)
            }
            .compactMap { plan -> CalendarTimelineItem? in
                let time = plan.time ?? calendar.startOfDay(for: plan.startDate)
                return CalendarTimelineItem(
                    time: time,
                    title: plan.title,
                    subtitle: plan.description,
                    type: .dailyPlan,
                    relatedPlan: plan,
                    relatedTravelPlan: nil,
                    // 日常の予定だけが時刻を持つ。それも入力は任意
                    hasTime: plan.time != nil
                )
            }

        // Outing plan items
        let outingPlanItems = visiblePlans
            .filter { plan in
                plan.planType == .outing &&
                isDateInPlanRange(date: selectedDate, plan: plan)
            }
            .map { plan -> CalendarTimelineItem in
                let time = plan.time ?? calendar.startOfDay(for: selectedDate)
                let dateInfo = formatOutingDateInfo(plan: plan, on: selectedDate)
                return CalendarTimelineItem(
                    time: time,
                    title: plan.title,
                    subtitle: dateInfo,
                    type: .outingPlan,
                    relatedPlan: plan,
                    relatedTravelPlan: nil,
                    hasTime: plan.time != nil
                )
            }

        // 記念日。時刻を持たないので、その日の先頭に置く
        let anniversaryItems = visiblePlans
            .filter { plan in
                plan.planType == .anniversary &&
                isDateInPlanRange(date: selectedDate, plan: plan)
            }
            .map { plan -> CalendarTimelineItem in
                CalendarTimelineItem(
                    time: calendar.startOfDay(for: selectedDate),
                    title: plan.title,
                    subtitle: anniversaryCountText(for: plan, on: selectedDate),
                    type: .anniversary,
                    relatedPlan: plan,
                    relatedTravelPlan: nil
                )
            }

        // Travel plan items
        let travelItems = visibleTravelPlans
            .filter { travelPlan in
                isDateInTravelPlanRange(date: selectedDate, travelPlan: travelPlan)
            }
            .map { travelPlan -> CalendarTimelineItem in
                let dateInfo = formatTravelDateInfo(travelPlan: travelPlan, on: selectedDate)
                return CalendarTimelineItem(
                    time: selectedDate,
                    title: travelPlan.title,
                    subtitle: dateInfo,
                    type: .travel,
                    relatedPlan: nil,
                    relatedTravelPlan: travelPlan
                )
            }

        // iPhone のカレンダーの予定（見るだけ）
        let externalItems = visibleExternalEvents
            .filter { $0.occurs(on: selectedDate, calendar: calendar) }
            .map { event -> CalendarTimelineItem in
                // その日に始まる時刻つきの予定だけ時刻で並べる。前の日からの続きや終日は先頭に置く
                let startsToday = calendar.isDate(event.start, inSameDayAs: selectedDate)
                let timed = !event.isAllDay && startsToday
                return CalendarTimelineItem(
                    time: timed ? event.start : calendar.startOfDay(for: selectedDate),
                    title: event.title,
                    subtitle: event.calendarName,
                    type: .external,
                    relatedPlan: nil,
                    relatedTravelPlan: nil,
                    hasTime: timed,
                    externalEvent: event
                )
            }

        // 時系列順にソート
        return (anniversaryItems + dailyPlanItems + outingPlanItems + travelItems + externalItems).sorted { item1, item2 in
            let components1 = calendar.dateComponents([.hour, .minute], from: item1.time)
            let components2 = calendar.dateComponents([.hour, .minute], from: item2.time)

            let minutes1 = (components1.hour ?? 0) * 60 + (components1.minute ?? 0)
            let minutes2 = (components2.hour ?? 0) * 60 + (components2.minute ?? 0)

            return minutes1 < minutes2
        }
    }

    // 指定日がプランの範囲内かチェック
    private func isDateInPlanRange(date: Date, plan: Plan) -> Bool {
        let startOfSelectedDate = calendar.startOfDay(for: date)
        let startOfPlanStartDate = calendar.startOfDay(for: plan.startDate)
        let startOfPlanEndDate = calendar.startOfDay(for: plan.endDate)

        if plan.planType == .daily {
            // 日常プランは完全一致
            return calendar.isDate(plan.startDate, inSameDayAs: date)
        } else {
            // おでかけプランは範囲内
            return startOfSelectedDate >= startOfPlanStartDate && startOfSelectedDate <= startOfPlanEndDate
        }
    }

    // おでかけプランの日付情報をフォーマット
    private func formatOutingDateInfo(plan: Plan, on selectedDate: Date) -> String {
        let isStartDate = calendar.isDate(plan.startDate, inSameDayAs: selectedDate)
        let isEndDate = calendar.isDate(plan.endDate, inSameDayAs: selectedDate)

        if isStartDate && isEndDate {
            return String(localized: "日帰り旅行")
        } else if isStartDate {
            return String(localized: "出発日 - \(dateRangeString(plan.startDate, plan.endDate))")
        } else if isEndDate {
            return String(localized: "最終日 - \(dateRangeString(plan.startDate, plan.endDate))")
        } else {
            let dayNumber = calendar.dayDifference(from: plan.startDate, to: selectedDate)
            return String(localized: "\(dayNumber + 1)日目 - \(dateRangeString(plan.startDate, plan.endDate))")
        }
    }

    // 旅行プランの日付情報をフォーマット
    private func formatTravelDateInfo(travelPlan: TravelPlan, on selectedDate: Date) -> String {
        let isStartDate = calendar.isDate(travelPlan.startDate, inSameDayAs: selectedDate)
        let isEndDate = calendar.isDate(travelPlan.endDate, inSameDayAs: selectedDate)

        if isStartDate && isEndDate {
            return String(localized: "\(travelPlan.destination) - 日帰り旅行")
        } else if isStartDate {
            return String(localized: "\(travelPlan.destination) - 出発日 (\(dateRangeString(travelPlan.startDate, travelPlan.endDate)))")
        } else if isEndDate {
            return String(localized: "\(travelPlan.destination) - 最終日 (\(dateRangeString(travelPlan.startDate, travelPlan.endDate)))")
        } else {
            let dayNumber = calendar.dayDifference(from: travelPlan.startDate, to: selectedDate)
            return String(localized: "\(travelPlan.destination) - \(dayNumber + 1)日目 (\(dateRangeString(travelPlan.startDate, travelPlan.endDate)))")
        }
    }

    /// 矢印のあいだの題名。月の表は年月、週は年月、1日はその日（4.4）
    private var headerTitle: String {
        guard displayStyle == .day else { return monthYearString }
        let formatter = DateFormatter()
        formatter.dateFormat = AppLanguage.dateFormat("yyyy年M月d日 (E)", template: "yMMMdEEE")
        formatter.locale = AppLanguage.locale
        return formatter.string(from: selectedDate)
    }

    private var monthYearString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = AppLanguage.dateFormat("yyyy年 M月", template: "yMMMM")
        formatter.locale = AppLanguage.locale
        return formatter.string(from: displayStyle.isMonth ? currentMonth : selectedDate)
    }

    private var daysInMonth: [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: currentMonth) else {
            return []
        }

        var days: [Date?] = []

        // 月の最初の日の曜日を取得
        let firstDayWeekday = calendar.component(.weekday, from: monthInterval.start)

        // 月曜日始まりの場合のオフセット計算
        // weekday: 1=日, 2=月, 3=火, ... 7=土
        // 月曜始まりの場合: 月=0, 火=1, 水=2, 木=3, 金=4, 土=5, 日=6
        let offset = (firstDayWeekday - calendar.firstWeekday + 7) % 7

        // 空白セルを追加
        for _ in 0..<offset {
            days.append(nil)
        }

        // 月の日付を追加
        var currentDate = monthInterval.start
        while currentDate < monthInterval.end {
            days.append(currentDate)
            guard let nextDate = calendar.date(byAdding: .day, value: 1, to: currentDate) else { break }
            currentDate = nextDate
        }

        return days
    }

    // MARK: - Month Navigation Header
    private var monthNavigationHeader: some View {
        HStack(spacing: 20) {
            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    page(by: -1)
                }
            }) {
                Image(systemName: "chevron.left")
                    .font(.title3.weight(.semibold))
                    .foregroundColor(themeManager.currentTheme.secondary)
            }
            .accessibilityLabel(displayStyle == .week ? String(localized: "前の週") : displayStyle == .day ? String(localized: "前の日") : String(localized: "前の月"))

            Spacer()

            // 年月は矢印のあいだに置く（題名はカテゴリの切り替えに使うため）
            Text(headerTitle)
                .font(.headline)
                .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)

            Spacer()

            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    page(by: 1)
                }
            }) {
                Image(systemName: "chevron.right")
                    .font(.title3.weight(.semibold))
                    .foregroundColor(themeManager.currentTheme.secondary)
            }
            .accessibilityLabel(displayStyle == .week ? String(localized: "次の週") : displayStyle == .day ? String(localized: "次の日") : String(localized: "次の月"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Month Calendar Grid
    private var monthCalendarGrid: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(Array(daysOfWeek.enumerated()), id: \.offset) { index, day in
                    Text(day)
                        .font(.caption.weight(.semibold))
                        // 月曜はじまりなので、最後の列が日曜
                        .foregroundColor(index == 6 && holidayRegion != .off
                                         ? CalendarHolidayStyle.color(for: colorScheme)
                                         : (colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1))
                        .frame(maxWidth: .infinity)
                }
            }

            // 週ごとの行にして、旅行の帯をその行に重ねる（4.4）
            Group {
                if displayStyle == .tiles {
                    tileMonthGrid
                } else {
                    dotsMonthGrid
                }
            }
            .offset(x: dragOffset)
        }
        .gesture(
            DragGesture()
                .onChanged { value in
                    dragOffset = value.translation.width
                }
                .onEnded { value in
                    let threshold: CGFloat = 50

                    if value.translation.width < -threshold {
                        // 左スワイプ → 次月へ
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            changeMonth(by: 1)
                            dragOffset = 0
                        }
                    } else if value.translation.width > threshold {
                        // 右スワイプ → 前月へ
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            changeMonth(by: -1)
                            dragOffset = 0
                        }
                    } else {
                        // スワイプ距離が足りない場合は元に戻す
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            dragOffset = 0
                        }
                    }
                }
        )
    }

    /// 点の表示の月。日付の下に旅行の名前の入った帯を引く（4.4）
    private var dotsMonthGrid: some View {
        let spacing: CGFloat = 8
        return VStack(spacing: 4) {
            ForEach(Array(monthWeeks.enumerated()), id: \.offset) { _, week in
                let segments = CalendarBandLayout.segments(for: tripSpans, days: week, calendar: calendar)
                HStack(spacing: spacing) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                        if let date {
                            calendarDayCell(date: date)
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: Self.dotsCellHeight)
                        }
                    }
                }
                .overlay(alignment: .topLeading) {
                    if !segments.isEmpty {
                        CalendarMonthBandLayer(segments: segments, spacing: spacing, style: .dots)
                    }
                }
            }
        }
    }

    /// 点の表示の日のマスの高さ。数字の丸 44・点・旅行の帯の場所
    static let dotsCellHeight: CGFloat = 68

    /// 予定の名前の表示の月（4.4 で作り直し）。週のあいだに横の線だけを引き、予定は色の付いた札で並べる。
    /// 前は日ごとに枠の付いたタイルを並べていて、枠と隙間で予定の名前が入る幅が狭かった
    private var tileMonthGrid: some View {
        let theme = themeManager.currentTheme
        let weeks = monthWeeks
        let rule = (colorScheme == .dark ? theme.accent2 : theme.accent1).opacity(0.09)
        return VStack(spacing: 0) {
            ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                let segments = CalendarBandLayout.segments(for: tripSpans, days: week, calendar: calendar)
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { column, date in
                        Group {
                            if let date {
                                tileDayCell(date: date,
                                            reservedLanes: CalendarMonthBandLayer.reservedLanes(segments, column: column))
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: Self.tileHeight)
                            }
                        }
                    }
                }
                .overlay(alignment: .topLeading) {
                    if !segments.isEmpty {
                        CalendarMonthBandLayer(segments: segments, spacing: 0, style: .tiles)
                    }
                }
                // 週のあいだに横の線だけ（iPhone のカレンダーと同じ）
                .overlay(alignment: .top) {
                    rule.opacity(1.6).frame(height: 1)
                }
            }
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { tileCellWidth = proxy.size.width / 7 }
                .onChange(of: proxy.size.width) { _, value in tileCellWidth = value / 7 }
        })
    }

    private func calendarDayCell(date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let dotColors = dotColors(for: date)
        let dayNumber = calendar.component(.day, from: date)
        let isRed = isRedDay(date)

        return VStack(spacing: 3) {
            Text("\(dayNumber)")
                .font(.system(size: 16, weight: isSelected ? .bold : .regular))
                .foregroundColor(isSelected ? (colorScheme == .dark ? themeManager.currentTheme.dark : themeManager.currentTheme.light) : (isToday ? themeManager.currentTheme.secondary : (isRed ? CalendarHolidayStyle.color(for: colorScheme) : (colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1))
))
                .frame(width: 44, height: 44)
                .background(
                    ZStack {
                        if isSelected {
                            Circle()
                                .fill(themeManager.currentTheme.secondary)
                                .matchedGeometryEffect(id: "selectedDay", in: animation)
                        } else if isToday {
                            Circle()
                                .stroke(themeManager.currentTheme.secondary, lineWidth: 2)
                        }
                    }
                )

            // イベントインジケーター（イベントタイプごとに色分け）
            //
            // 予定の無い日で行ごと消すと、その日のマスだけ背が低くなる。
            // 週の高さは一番高いマスで決まるため、予定のある日の数字が
            // 上へ、無い日の数字が下へずれて見えていた。高さは常に確保する
            HStack(spacing: 2) {
                ForEach(dotColors.prefix(3).indices, id: \.self) { index in
                    Circle()
                        .fill(dotColors[index])
                        .frame(width: 4, height: 4)
                }
            }
            .frame(height: 4)

            // 旅行の帯（行に重ねて描く）の場所。帯の無い日も同じ高さにして、行の高さをそろえる
            Color.clear.frame(height: max(Self.dotsCellHeight - 44 - 3 - 4 - 3, 0))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dayAccessibilityLabel(date))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .modifier(DayCellGestures(date: date, onSelect: selectDay, onLongPress: { historyTarget = HistoryTarget(date: $0) }))
    }

    /// 点の表示の日のマスの読み上げ。祝日と旅行の名前も読む（4.4）
    private func dayAccessibilityLabel(_ date: Date) -> String {
        var parts = [DateFormatter.japaneseDate.string(from: date)]
        if let holiday = holidayName(on: date) { parts.append(holiday) }
        parts += tripSpans.filter { span in
            let day = calendar.startOfDay(for: date)
            return day >= calendar.startOfDay(for: span.start) && day <= calendar.startOfDay(for: span.end)
        }.map(\.title)
        return parts.joined(separator: "、")
    }

    /// 見ている月を週ごとに分けた日付（月の外は nil）
    private var monthWeeks: [[Date?]] {
        var days = daysInMonth
        while days.count % 7 != 0 { days.append(nil) }
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
    }

    /// 月の表に帯で出す旅行（4.4）
    private var tripSpans: [CalendarSpan] {
        visibleTravelPlans.map { travel in
            // 旅行ごとに選んだカードの色があればその色。旅行が2つ重なっても見分けられる
            CalendarSpan(id: "travel:\(travel.id ?? travel.title)", title: travel.title,
                         color: travel.cardColor ?? themeManager.currentTheme.travelColor,
                         start: travel.startDate, end: travel.endDate)
        }
    }

    private func selectDay(_ date: Date) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            selectedDate = date
        }
    }

    // MARK: - タイルの表示（3.5）
    //
    // 点だけでは「何の予定か」は日を押すまで分からない。マスに予定の名前を並べ、月を見渡すだけで
    // 中身まで分かるようにする。予定が多い日ほど枠を濃く太く、過ぎた日は薄くする

    private var displayStyle: CalendarDisplayStyle {
        CalendarDisplayStyle(rawValue: displayStyleRaw) ?? .dots
    }

    /// 見せ方の切り替え（右上）。月（点・予定の名前）・週・1日から選ぶ（4.4。前は押すたびに点とタイルが入れ替わった）。
    /// アイコンは今の見せ方を出す
    private var displayStyleMenu: some View {
        Menu {
            Picker("カレンダーの表示", selection: Binding(
                get: { displayStyle },
                set: { newValue in
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        displayStyleRaw = newValue.rawValue
                        isTimelineExpanded = false
                        // 月の表に戻ったら、選んでいた日の月を出す
                        currentMonth = selectedDate
                    }
                }
            )) {
                ForEach(CalendarDisplayStyle.allCases) { style in
                    Label(style.title, systemImage: style.systemImage).tag(style)
                }
            }
        } label: {
            Image(systemName: displayStyle.systemImage)
                .font(.title3)
                .foregroundColor(themeManager.currentTheme.secondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel("カレンダーの表示")
        .accessibilityValue(displayStyle.title)
    }

    // MARK: - 週・1日の時間割（4.4）

    /// 時間割に並べる日。週は選んでいる日を含む月曜から日曜まで
    private var scheduleDays: [Date] {
        let day = calendar.startOfDay(for: selectedDate)
        guard displayStyle == .week else { return [day] }
        let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var scheduleView: some View {
        let days = scheduleDays
        return CalendarScheduleView(
            days: days,
            itemsByDay: days.map { timelineItems(on: $0) },
            holidays: days.map { holidayName(on: $0) },
            selectedDate: selectedDate,
            calendar: calendar,
            marksSundays: holidayRegion != .off,
            onSelectDay: { day in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    selectedDate = day
                    displayStyleRaw = CalendarDisplayStyle.day.rawValue
                }
            },
            onAddAt: { start, end in
                quickAdd = AddPlanRequest(date: start, time: start, endTime: end)
            },
            onMove: movePlan,
            onPage: { direction in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { page(by: direction) }
            }
        )
        .environmentObject(viewModel)
        .environmentObject(travelViewModel)
    }

    /// 矢印・横スワイプでめくる。月の表は月、週は7日、1日は1日ずつ
    private func page(by value: Int) {
        switch displayStyle {
        case .dots, .tiles:
            changeMonth(by: value)
        case .week, .day:
            let step = displayStyle == .week ? 7 : 1
            guard let date = calendar.date(byAdding: .day, value: value * step, to: selectedDate) else { return }
            selectedDate = date
            currentMonth = date
        }
    }

    // MARK: - 予定を探す（4.4）

    /// 探した予定の日へ移る。見ているカテゴリ・タグで隠れている予定なら、絞り込みをやめて「すべて」で見る
    private func jump(to result: CalendarSearchResult) {
        let isVisible: Bool
        switch result.kind {
        case .plan(let plan): isVisible = visiblePlans.contains { $0.id == plan.id }
        case .travel(let travel): isVisible = visibleTravelPlans.contains { $0.id == travel.id }
        }
        if !isVisible {
            categorySelectionKey = PlanCategorySelection.all.storageKey
            selectedTagIDs = []
            showsTravory = true
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            selectedDate = result.date
            currentMonth = result.date
        }
    }

    /// 予定の名前の表示の日のマスの高さ
    static let tileHeight: CGFloat = 70
    /// 予定の札1つ分の高さ（札 12 と間 1）
    private static let tileChipStep: CGFloat = 13
    /// 日付の段の高さ（旅行の帯はこの下から）
    private static let tileNumberRow: CGFloat = CalendarMonthBandLayer.tileBandTop

    private func tileDayCell(date: Date, reservedLanes: Int = 0) -> some View {
        let entries = tileEntries(for: date)
        let holiday = holidayName(on: date)
        let isRed = isRedDay(date)
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let isPast = calendar.startOfDay(for: date) < calendar.startOfDay(for: Date())
        let dayNumber = calendar.component(.day, from: date)
        let theme = themeManager.currentTheme
        let textColor = colorScheme == .dark ? theme.accent2 : theme.accent1
        // 帯がかかっている日だけ、その段の分を下げる。かかっていない日は上から並べる
        let bandSpace = CGFloat(reservedLanes) * CalendarMonthBandLayer.tileLaneStep
        // 祝日の名前が日付の横に入りきらないときは、予定の札の上に2行までで出す（4.4。横に置いたままだと途中で切れて読めなかった）
        let holidayLayout = tileHolidayLayout(holiday)
        let available = Self.tileHeight - Self.tileNumberRow - bandSpace - 2 - holidayLayout.rowHeight
        let capacity = max(Int(available / Self.tileChipStep), 0)
        // 入りきらないときは最後の1行を「+n」にする
        let shown = entries.count > capacity ? Array(entries.prefix(max(capacity - 1, 0))) : entries

        return VStack(alignment: .leading, spacing: 0) {
            // 日付と祝日の名前を1行に
            HStack(spacing: 3) {
                Text("\(dayNumber)")
                    .font(.system(size: 12, weight: isToday || isSelected ? .heavy : .semibold))
                    .monospacedDigit()
                    .foregroundColor(isToday
                                     ? ThemePreset.readableText(on: theme.secondary)
                                     : (isRed ? CalendarHolidayStyle.color(for: colorScheme) : textColor))
                    .frame(minWidth: 20, minHeight: 20)
                    .background {
                        if isToday { Circle().fill(theme.secondary) }
                    }
                    .opacity(isPast && !isToday ? 0.45 : 1)
                if let holiday, holidayLayout.inline {
                    Text(holiday)
                        .font(.system(size: Self.holidayFontSize, weight: .bold))
                        .foregroundColor(CalendarHolidayStyle.color(for: colorScheme))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(height: Self.tileNumberRow - 2, alignment: .leading)
            .padding(.top, 2)

            if bandSpace > 0 {
                Color.clear.frame(height: bandSpace)
            }

            if let holiday, !holidayLayout.inline {
                Text(holiday)
                    .font(.system(size: Self.holidayFontSize, weight: .bold))
                    .foregroundColor(CalendarHolidayStyle.color(for: colorScheme))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .lineSpacing(-1)
                    .padding(.leading, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: holidayLayout.rowHeight - 1, alignment: .topLeading)
                    .padding(.bottom, 1)
            }

            VStack(alignment: .leading, spacing: 1) {
                ForEach(shown) { entry in
                    tileChip(entry)
                }
                if entries.count > shown.count {
                    Text("+\(entries.count - shown.count)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(theme.secondaryText)
                        .padding(.leading, 3)
                        .frame(height: 12)
                }
            }
            .opacity(isPast ? 0.55 : 1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, minHeight: Self.tileHeight, maxHeight: Self.tileHeight, alignment: .topLeading)
        .clipped()
        .background(isSelected ? theme.secondary.opacity(colorScheme == .dark ? 0.22 : 0.12) : Color.clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tileAccessibilityLabel(date: date, entries: (holiday.map { [CalendarTileEntry(id: "holiday", title: $0, color: .clear, order: -3)] } ?? []) + entries))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .modifier(DayCellGestures(date: date, onSelect: selectDay, onLongPress: { historyTarget = HistoryTarget(date: $0) }))
    }

    private static let holidayFontSize: CGFloat = 8

    /// 祝日の名前を日付の横に置けるか。置けなければ札の上の段に出し、その段の高さを返す
    private func tileHolidayLayout(_ holiday: String?) -> (inline: Bool, rowHeight: CGFloat) {
        guard let holiday else { return (true, 0) }
        let font = UIFont.systemFont(ofSize: Self.holidayFontSize, weight: .bold)
        let width = ceil((holiday as NSString).size(withAttributes: [.font: font]).width)
        // マスの幅から、左右の余白・日付（20）・間（3）を引いた分
        let cell = tileCellWidth > 0 ? tileCellWidth : (UIScreen.main.bounds.width - 32) / 7
        if width <= cell - 4 - 20 - 3 { return (true, 0) }
        // 1行に入るか、2行にするか（2行でも入らない長さは文字を小さくする）
        return (false, width <= cell - 6 ? 12 : 21)
    }

    /// 予定の名前の札。色はタグの色（月の点・下の一覧と同じ）。名前は「…」で切らず、入るところまで出す
    private func tileChip(_ entry: CalendarTileEntry) -> some View {
        let surface = themeManager.currentTheme.elevatedSurface(for: colorScheme)
        // 名前は重ねて描くだけにして、マスの幅を押し広げないようにする（押し広げると列の線が行ごとにずれる）
        return entry.color.opacity(colorScheme == .dark ? 0.3 : 0.16)
            .frame(maxWidth: .infinity)
            .frame(height: 12)
            .overlay(alignment: .leading) {
                Text(entry.title)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundColor(ThemePreset.readableTint(entry.color, on: surface))
                    .padding(.horizontal, 3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }

    private func tileAccessibilityLabel(date: Date, entries: [CalendarTileEntry]) -> String {
        let day = DateFormatter.japaneseDate.string(from: date)
        let trips = tripSpans.filter { span in
            let start = calendar.startOfDay(for: date)
            return start >= calendar.startOfDay(for: span.start) && start <= calendar.startOfDay(for: span.end)
        }.map(\.title)
        let titles = trips + entries.map(\.title)
        return titles.isEmpty ? String(localized: "\(day)、予定なし") : "\(day)、\(titles.joined(separator: "、"))"
    }

    /// その日のマスに出す予定。旅行・記念日・時刻の無い予定を先に、時刻のある予定は時刻の順
    private func tileEntries(for date: Date) -> [CalendarTileEntry] {
        let theme = themeManager.currentTheme
        var entries: [CalendarTileEntry] = []
        // 旅行は帯で出すので、ここには入れない（4.4）

        for plan in visiblePlans where isDateInPlanRange(date: date, plan: plan) {
            let color = tagManager.tags(for: plan.tagIDs).first?.color ?? plan.planType.color(theme)
            let order = plan.planType == .daily ? (plan.time.map(minutesOfDay) ?? -1) : -1
            entries.append(CalendarTileEntry(id: "plan:\(plan.id)", title: plan.title, color: color, order: order))
        }

        for event in visibleExternalEvents where event.occurs(on: date, calendar: calendar) {
            let timed = !event.isAllDay && calendar.isDate(event.start, inSameDayAs: date)
            entries.append(CalendarTileEntry(id: "external:\(event.id)", title: event.title,
                                             color: event.color.map { Color(cgColor: $0) } ?? theme.secondaryText,
                                             order: timed ? minutesOfDay(event.start) : -1))
        }

        return entries.sorted { $0.order < $1.order }
    }

    private func minutesOfDay(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// 履歴から作る。選ばれた予定を、長押しした日付で作り直す
    private func createFromHistory(_ plan: Plan, on date: Date) {
        guard let userId = authVM.userId else { return }

        viewModel.add(plan.recreated(on: date), userId: userId)

        // 作った日を開いて、増えたことがその場で見えるようにする
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            selectedDate = date
        }
    }

    private func hasEventsOn(date: Date) -> Bool {
        let hasPlans = visiblePlans.contains { plan in
            isDateInPlanRange(date: date, plan: plan)
        }

        let hasTravelPlans = visibleTravelPlans.contains { travelPlan in
            isDateInTravelPlanRange(date: date, travelPlan: travelPlan)
        }

        return hasPlans || hasTravelPlans
    }

    // 指定日が旅行プランの範囲内かチェック
    private func isDateInTravelPlanRange(date: Date, travelPlan: TravelPlan) -> Bool {
        let startOfSelectedDate = calendar.startOfDay(for: date)
        let startOfPlanStartDate = calendar.startOfDay(for: travelPlan.startDate)
        let startOfPlanEndDate = calendar.startOfDay(for: travelPlan.endDate)

        return startOfSelectedDate >= startOfPlanStartDate && startOfSelectedDate <= startOfPlanEndDate
    }

    // 指定日のイベントタイプのリストを取得（種別ごとに1つ、色分けが機能するよう重複排除）
    /// その日のマスに出す点の色。
    ///
    /// 予定の分類はタグが担うので、点もタグの色にする。
    /// 種別（おでかけ／日常／記念日）で塗り分けていた頃は、月を見渡しても
    /// 「日常が多い週」までしか分からなかった。
    /// 同じ画面の下にある予定リストもタグの色なので、そちらとも揃う
    private func dotColors(for date: Date) -> [Color] {
        var colors: [Color] = []

        // 旅行は数字の後ろの帯で出すので、点は付けない（4.4）

        let plansOfDay = visiblePlans.filter { isDateInPlanRange(date: date, plan: $0) }
        // Travory の予定が無い日も、iPhone の予定（祝日など）の点は出す。
        // 前はここで終わっていて、祝日だけの日に点が付かなかった
        guard !plansOfDay.isEmpty else { return colors + externalDotColor(for: date) }

        // 同じタグは1つにまとめる。並びは絞り込み行と同じ順にしたいので、
        // その日のタグを拾うのではなくタグ側の並びを走る
        let idsOfDay = Set(plansOfDay.flatMap(\.tagIDs))
        for tag in tagManager.tags where idsOfDay.contains(tag.id) {
            colors.append(tag.color)
        }

        // タグの付いていない予定は中立の灰色でまとめて1つ。
        // 出さないと「予定があるのに点が無い日」ができる
        if plansOfDay.contains(where: { tagManager.tags(for: $0.tagIDs).isEmpty }) {
            colors.append(themeManager.currentTheme.secondaryText.opacity(0.55))
        }

        return colors + externalDotColor(for: date)
    }

    /// iPhone の予定がある日の点。**カレンダーごとに1つずつ**、そのカレンダーの色で出す
    /// （仕事と祝日があれば2つ）。前は1日に1つしか出しておらず、予定が2つあっても点が1つだった
    private func externalDotColor(for date: Date) -> [Color] {
        var seen = Set<String>()
        return visibleExternalEvents
            .filter { $0.occurs(on: date, calendar: calendar) && seen.insert($0.calendarId).inserted }
            .map { event in event.color.map { Color(cgColor: $0) } ?? themeManager.currentTheme.secondaryText }
    }

    /// 見ている月（前後の週を含む）の、iPhone のカレンダーの予定を読み直す
    private func reloadExternalEvents() {
        guard calendarService.showsExternalEvents,
              let interval = calendar.dateInterval(of: .month, for: currentMonth) else {
            externalEvents = []
            return
        }
        let start = calendar.date(byAdding: .day, value: -7, to: interval.start) ?? interval.start
        let end = calendar.date(byAdding: .day, value: 7, to: interval.end) ?? interval.end
        externalEvents = calendarService.externalEvents(from: start, to: end)
    }

    /// 「10回目の結婚記念日」。開始年からの経過で数える
    private func anniversaryCountText(for plan: Plan, on selectedDate: Date) -> String {
        let years = calendar.component(.year, from: selectedDate) - calendar.component(.year, from: plan.startDate)
        return years > 0 ? String(localized: "\(years + 1)回目") : String(localized: "1回目")
    }

    /// 時間割で動かした予定を保存する。日付・始まり・終わりを入れ替えるだけで、ほかはそのまま
    private func movePlan(_ item: CalendarTimelineItem, to start: Date, end: Date?) {
        guard var plan = item.relatedPlan else { return }
        guard let userId = authVM.userId else {
            showAuthError = true
            return
        }
        let before = plan
        plan.startDate = start
        plan.endDate = start
        plan.time = start
        plan.endTime = end
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            viewModel.update(plan, userId: userId)
        }
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.setLocalizedDateFormatFromTemplate("MdEHm")
        var when = formatter.string(from: start)
        if let end {
            let timeFormatter = DateFormatter()
            timeFormatter.locale = AppLanguage.locale
            timeFormatter.setLocalizedDateFormatFromTemplate("Hm")
            when += "〜" + timeFormatter.string(from: end)
        }
        let moved = MovedPlan(before: before, message: String(localized: "\(plan.title)を\(when)にしました"))
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { movedPlan = moved }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if movedPlan == moved {
                withAnimation(.easeOut(duration: 0.25)) { movedPlan = nil }
            }
        }
    }

    /// 動かした直後に出す知らせと「元に戻す」
    @ViewBuilder
    private var movedPlanBanner: some View {
        if let movedPlan {
            let theme = themeManager.currentTheme
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(theme.secondary)
                Text(movedPlan.message)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button {
                    if let userId = authVM.userId {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            viewModel.update(movedPlan.before, userId: userId)
                            self.movedPlan = nil
                        }
                    }
                } label: {
                    Text("元に戻す")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(theme.secondary)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.82)))
            .padding(.horizontal, 12)
            // 下のタブの上に出す
            .padding(.bottom, 96)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func openQuickAddFromOutside() {
        quickAddInbox.isPending = false
        // ほかの画面が出ていれば、重ねられないので閉じてから
        addDetail = nil
        quickAdd = nil
        showsOneLine = true
    }

    private func addPlan(_ plan: Plan) {
        if let userId = authVM.userId {
            viewModel.add(plan, userId: userId)
        } else {
            showAuthError = true
        }
    }

    // MARK: - Helper Methods
    private func changeMonth(by value: Int) {
        if let newMonth = calendar.date(byAdding: .month, value: value, to: currentMonth) {
            currentMonth = newMonth
            // 下のシートが前の月の日のままにならないよう、その月の日を選ぶ（3.8）。
            // 今日のある月なら今日、ほかの月は1日
            if calendar.isDate(Date(), equalTo: newMonth, toGranularity: .month) {
                selectedDate = Date()
            } else if let first = calendar.dateInterval(of: .month, for: newMonth)?.start {
                selectedDate = first
            }
        }
    }

    private func formatTime(_ time: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.locale = AppLanguage.locale
        return formatter.string(from: time)
    }

    private func dateRangeString(_ start: Date, _ end: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = AppLanguage.dateFormat("M/d", template: "Md")
        formatter.locale = AppLanguage.locale
        return String(localized: "\(formatter.string(from: start))〜\(formatter.string(from: end))")
    }
}

//#Preview {
//    CalendarView()
//}

// MARK: - カレンダーの見せ方（3.5）

enum CalendarDisplayStyle: String, CaseIterable, Identifiable {
    /// 日付の下に点（今まで）
    case dots
    /// マスに予定の名前を並べる
    case tiles
    /// 1週間の時間割（4.4）
    case week
    /// 1日の時間割（4.4）
    case day

    var id: String { rawValue }

    /// 月の表か（下に選んだ日の予定のシートを出す）
    var isMonth: Bool { self == .dots || self == .tiles }

    var title: String {
        switch self {
        case .dots: return String(localized: "点で見る")
        case .tiles: return String(localized: "予定の名前で見る")
        case .week: return String(localized: "週の時間割で見る")
        case .day: return String(localized: "1日の時間割で見る")
        }
    }

    var systemImage: String {
        switch self {
        case .dots: return "circle.grid.3x3"
        case .tiles: return "square.grid.3x3"
        case .week: return "rectangle.split.3x1"
        case .day: return "calendar.day.timeline.left"
        }
    }
}

/// タイルの1行（予定の名前と色）
struct CalendarTileEntry: Identifiable {
    let id: String
    let title: String
    let color: Color
    /// 並び。-2 旅行、-1 時刻の無い予定、0 以上はその日の分
    let order: Int
}

/// 日のマスを押す・長押しする
private struct DayCellGestures: ViewModifier {
    let date: Date
    let onSelect: (Date) -> Void
    let onLongPress: (Date) -> Void

    func body(content: Content) -> some View {
        content
            // マス全体で受ける。付けないと、数字や点の描かれたところしか押せない
            .contentShape(Rectangle())
            .onTapGesture { onSelect(date) }
            // 長押しで、これまでの予定からその日に置ける。
            // 「またジム」「また同じ店」を毎回打ち直さずに済ませるため。
            // 月をめくる横スワイプとは競合しない（長押しは指が動くと成立しない）
            .onLongPressGesture(minimumDuration: 0.45) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onLongPress(date)
            }
    }
}


/// 予定を作る画面を開くときに渡すもの（4.4）
struct AddPlanRequest: Identifiable {
    let id = UUID()
    /// 作る日
    var date: Date
    /// 始める時刻。時間割の空いた時間を押したときだけ
    var time: Date? = nil
    /// 終わる時刻。時間割をなぞったときはその終わり
    var endTime: Date? = nil
    /// すぐ作る画面で入れた内容
    var draft: Plan? = nil
}
