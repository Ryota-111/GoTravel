import Foundation
import SwiftUI
import MapKit

struct AddPlanView: View {
    /// 経路案内の行き先。開くアプリはプロフィールの設定に従う（`mapNavigation`）

    // MARK: - Properties
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.colorScheme) var colorScheme
    @ObservedObject var themeManager = ThemeManager.shared

    /// 履歴の元データ。既存の予定をそのままテンプレートとして再利用する
    var historyPlans: [Plan] = []
    /// 開始日の初期値。カレンダーで選んでいる日から作るときに渡す
    var initialDate: Date? = nil
    /// 始める時刻（4.4）。週・1日の時間割で空いた時間を押したときに入り、日常の予定をその時刻で始める
    var initialTime: Date? = nil
    /// 入れ始めるカテゴリ（3.0。カレンダーで見ているカテゴリ。nil は「自分用」）
    var initialCategoryId: String? = nil
    /// すぐ作る画面（`QuickAddPlanSheet`）で入れた内容（4.4）。「詳しく入れる」から続けたときに入る
    var draft: Plan? = nil
    var onSave: (Plan) -> Void

    // Wizard state
    @State private var currentStep: Int = 0
    @State private var isGoingForward: Bool = true
    @State private var showDiscardConfirm: Bool = false
    @State private var showHistoryPicker: Bool = false
    @State private var expandedField: DateField?
    @State private var hasAppliedInitialDate = false
    @FocusState private var isTitleFocused: Bool
    @FocusState private var isDescriptionFocused: Bool

    // Form data
    @State private var selectedPlanType: PlanType = .outing
    @State private var title: String = ""
    @State private var startDate: Date = Date()
    @State private var endDate: Date = Date()
    @State private var places: [PlannedPlace] = []
    @State private var dailyDate: Date = Date()
    @State private var dailyTime: Date = Date()
    /// 終わりの時間は任意。付けた人だけが持つ
    @State private var hasDailyEndTime: Bool = false
    @State private var dailyEndTime: Date = Date()
    /// 時間未定（3.5）。時刻を入れずに日付だけで作る。カレンダーでは時刻の無い予定として先頭に並ぶ
    @State private var isDailyTimeUndecided: Bool = false
    @State private var description: String = ""
    @State private var linkURL: String = ""
    @State private var recurrence: PlanRecurrence = .none
    /// 選んだ通知（4.4）。nil は触っていない状態で、種類ごとの「通知の初期設定」を使う
    @State private var reminderChoice: [PlanReminder]?
    @State private var selectedTagIDs: [String] = []
    @State private var selectedCategoryId: String?
    @State private var hasAppliedInitialCategory = false

    // Map state
    @State private var showMapPicker: Bool = false

    // MARK: - Computed Properties
    // 0:種別+タイトル / 1:日付 / 2:場所 / 3:内容+リンク（日常のみ）
    // 記念日は場所も内容も持たないので日付で終わり
    private var totalSteps: Int {
        switch selectedPlanType {
        case .outing:      return 3
        case .daily:       return 4
        case .anniversary: return 2
        }
    }
    private var isLastStep: Bool { currentStep == totalSteps - 1 }

    private var canProceed: Bool {
        switch currentStep {
        case 0: return !title.trimmingCharacters(in: .whitespaces).isEmpty
        case 1: return selectedPlanType == .outing ? startDate <= endDate : true
        default: return true
        }
    }

    /// タイトルさえ入っていれば残りは任意なので、いつでも保存できる
    private var canSaveNow: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && (selectedPlanType == .daily || startDate <= endDate)
    }

    // MARK: - History

    /// 同じタイトルの予定をまとめた履歴の1件
    private struct HistoryEntry: Identifiable {
        let id: String        // 正規化したタイトル
        let plan: Plan        // プリフィル元となる最新の予定
        let count: Int        // 作成回数
        let lastUsed: Date
    }

    private static let historyLimit = 20

    /// 過去の予定をタイトルでまとめ、よく使う順に並べる
    private var historyEntries: [HistoryEntry] {
        let grouped = Dictionary(grouping: historyPlans) { plan in
            plan.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }

        let entries = grouped.compactMap { key, plans -> HistoryEntry? in
            // historyPlans は開始日の降順で渡されるため、先頭が最新の予定
            guard !key.isEmpty, let latest = plans.first else { return nil }
            let lastUsed = plans.map(\.startDate).max() ?? latest.startDate
            return HistoryEntry(id: key, plan: latest, count: plans.count, lastUsed: lastUsed)
        }

        return entries
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.lastUsed > rhs.lastUsed
            }
            .prefix(Self.historyLimit)
            .map { $0 }
    }

    // 入力途中の内容があるか（誤操作による破棄を防ぐ）
    private var hasUnsavedInput: Bool {
        currentStep > 0
            || !title.trimmingCharacters(in: .whitespaces).isEmpty
            || !places.isEmpty
            || !description.trimmingCharacters(in: .whitespaces).isEmpty
            || !linkURL.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - Theme-Adaptive Colors

    // おでかけ=青・日常=オレンジ・記念日=ローズ で全テーマ統一。
    // 2種類前提の三項演算子だと、記念日が日常と同じオレンジになる
    private func planColorFor(_ type: PlanType) -> Color {
        type.color(themeManager.currentTheme)
    }

    private var effectivePlanColor: Color { planColorFor(selectedPlanType) }

    /// 白文字を載せるための塗り。種別ごとに文字色が黒と白で入れ替わらないよう、
    /// 明るい色（オレンジなど）は白が読める濃さまで落とす
    private var filledPlanColor: Color {
        ThemePreset.readableTint(effectivePlanColor, on: .white)
    }

    /// 文字の色。背景を明るい面に統一したので、種別で出し分ける必要がなくなった。
    /// 以前はおでかけ=青／日常=オレンジのべた塗りで明るさが正反対になり、
    /// テーマごとに文字色を場合分けしていた
    private var uiAccentColor: Color {
        themeManager.currentTheme.adaptiveText(for: colorScheme)
    }

    /// 明るい面に種別色をふわりと流すだけにする。
    /// 面ごと塗ると、選んだ種別で画面の明暗が入れ替わってしまう
    private var backgroundGradient: some View {
        let base = colorScheme == .dark
            ? themeManager.currentTheme.backgroundDark
            : themeManager.currentTheme.backgroundLight

        return ZStack {
            base

            RadialGradient(
                colors: [effectivePlanColor.opacity(colorScheme == .dark ? 0.30 : 0.16), .clear],
                center: UnitPoint(x: 0.06, y: 0),
                startRadius: 0,
                endRadius: 430
            )

            RadialGradient(
                colors: [effectivePlanColor.opacity(colorScheme == .dark ? 0.16 : 0.09), .clear],
                center: UnitPoint(x: 1, y: 0.92),
                startRadius: 0,
                endRadius: 380
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: selectedPlanType)
    }

    private var stepTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: isGoingForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: isGoingForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    // MARK: - Body
    var body: some View {
        // iPad・Mac の広い画面では、入力欄を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
    }

    @ViewBuilder private var editorBody: some View {
        ZStack {
            backgroundGradient
            VStack(spacing: 0) {
                headerView
                progressView
                stepContentView
                navigationButtons
            }
        }
        // 地図で探す。地図に出ている施設を押しても、長押しでピンを立てても選べる（`MapPlaceSearchView`）
        .fullScreenCover(isPresented: $showMapPicker) {
            MapPlaceSearchView(title: String(localized: "地図から検索"), startRegion: TravelPlan.japanRegion, accent: uiAccentColor) { picked in
                let item = MKMapItem(placemark: MKPlacemark(coordinate: picked.coordinate))
                item.name = picked.name
                addPlaceFromMapResult(item, address: picked.address)
            }
        }
        .sheet(isPresented: $showHistoryPicker) { historyPickerView }
        .navigationBarHidden(true)
        .interactiveDismissDisabled(hasUnsavedInput)
        .confirmationDialog("入力内容を破棄しますか？", isPresented: $showDiscardConfirm, titleVisibility: .visible) {
            Button("破棄する", role: .destructive) {
                presentationMode.wrappedValue.dismiss()
            }
            Button("編集を続ける", role: .cancel) {}
        } message: {
            Text("作成途中のプランは保存されません")
        }
        .onAppear {
            if !hasAppliedInitialCategory {
                hasAppliedInitialCategory = true
                selectedCategoryId = initialCategoryId
            }
            // 渡された日で始める。時刻は今のままにして、日付だけ合わせる
            guard !hasAppliedInitialDate, let initialDate else { return }
            hasAppliedInitialDate = true
            startDate = initialDate
            endDate = initialDate
            dailyDate = initialDate
            if let initialTime {
                selectedPlanType = .daily
                dailyTime = initialTime
                dailyEndTime = Calendar.current.date(byAdding: .hour, value: 1, to: initialTime) ?? initialTime
            }
            if let draft { apply(draft) }
        }
        .onChange(of: startDate) { _, newValue in
            // 開始日を終了日より後にした場合は終了日を自動で追従させる
            if endDate < newValue {
                endDate = newValue
            }
        }
        .onChange(of: dailyTime) { _, newValue in
            // 始まりを終わりより後にしたら、終わりを1時間後へ追従させる。
            // 日をまたぐ用事はここでは扱わない
            guard hasDailyEndTime, minutesOfDay(dailyEndTime) < minutesOfDay(newValue) else { return }
            dailyEndTime = Calendar.current.date(byAdding: .hour, value: 1, to: newValue) ?? newValue
        }
    }

    /// 時刻の比較用。`dailyTime` と `dailyEndTime` は日付部分がばらばらなので、時分だけを見る
    private func minutesOfDay(_ date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    // MARK: - Header
    //
    // 中央のタイトルは外した。「新しいプラン」と出しても、
    // 今どの質問に答えているかは分からない。見出しは各ステップが持つ
    private var headerView: some View {
        HStack {
            Button(action: {
                if currentStep > 0 {
                    goBack()
                } else if hasUnsavedInput {
                    showDiscardConfirm = true
                } else {
                    presentationMode.wrappedValue.dismiss()
                }
            }) {
                // 最初のステップだけ閉じる。以降は1つ前へ戻す
                Image(systemName: currentStep > 0 ? "chevron.left" : "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(uiAccentColor)
                    .frame(width: 38, height: 38)
                    .background(uiAccentColor.opacity(0.08), in: Circle())
            }
            .accessibilityLabel(currentStep > 0 ? String(localized: "前の質問へ") : String(localized: "閉じる"))

            Spacer()

            // 名前さえ入れば途中のステップを飛ばして保存できる
            if canSaveNow {
                Button(action: savePlan) {
                    Text("保存")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(filledPlanColor, in: Capsule())
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: canSaveNow)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: - Progress Indicator
    private var progressView: some View {
        HStack(spacing: 5) {
            ForEach(0..<totalSteps, id: \.self) { i in
                Capsule()
                    .fill(i <= currentStep ? effectivePlanColor : uiAccentColor.opacity(0.14))
                    .frame(height: 4)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: currentStep)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: totalSteps)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    // MARK: - Step Heading
    //
    // 質問文そのものを見出しにする。中央タイトルと小さな問いかけの二段構えは、
    // どちらも主役になれていなかった
    private func stepHeading(_ stepName: String, question: String, sub: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ステップ \(currentStep + 1) · \(stepName)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(effectivePlanColor)

            Text(question)
                .font(.system(size: 27, weight: .heavy))
                .foregroundColor(uiAccentColor)
                .fixedSize(horizontal: false, vertical: true)

            if let sub {
                Text(sub)
                    .font(.system(size: 14))
                    .foregroundColor(uiAccentColor.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 4)
    }

    // MARK: - Step Content
    private var stepContentView: some View {
        ZStack {
            switch currentStep {
            case 0: step0TypeAndTitle
            case 1: step1Date
            case 2: step2Places
            case 3: step3DescriptionAndLink
            default: EmptyView()
            }
        }
        .id(currentStep)
        .transition(stepTransition)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Navigation Buttons
    //
    // 「戻る」と「次へ」を同じ大きさで下に並べると、進む先が主役に見えない。
    // 戻るはヘッダー左の ‹ に移し、下は主ボタン1つだけにした
    private var navigationButtons: some View {
        VStack(spacing: 10) {
            Button(action: goForward) {
                HStack(spacing: 6) {
                    if isLastStep {
                        Image(systemName: selectedPlanType == .outing ? "airplane.departure" : "calendar.badge.clock")
                        Text("保存")
                    } else {
                        Text("次へ")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                    }
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(canProceed ? .white : uiAccentColor.opacity(0.35))
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous)
                        .fill(canProceed ? AnyShapeStyle(filledPlanColor) : AnyShapeStyle(uiAccentColor.opacity(0.08)))
                )
                .shadow(
                    color: canProceed ? effectivePlanColor.opacity(colorScheme == .dark ? 0 : 0.32) : .clear,
                    radius: 14,
                    x: 0,
                    y: 7
                )
                .animation(.easeInOut(duration: 0.2), value: canProceed)
            }
            .disabled(!canProceed)

            // 任意の項目は、入れずに進めることが分かるようにしておく
            if isOptionalStep && !isLastStep {
                Button(action: goForward) {
                    Text("この項目をとばす")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(uiAccentColor.opacity(0.5))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 26)
    }

    /// 場所と、内容・リンクは入れなくても保存できる
    private var isOptionalStep: Bool {
        currentStep == 2 || currentStep == 3
    }

    private func goBack() {
        isGoingForward = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            currentStep -= 1
        }
    }

    private func goForward() {
        guard !isLastStep else {
            savePlan()
            return
        }
        isGoingForward = true
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            currentStep += 1
        }
    }

    // MARK: - Step 0: Type + Title
    private var step0TypeAndTitle: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                stepHeading(
                    String(localized: "名前とタグ"),
                    question: String(localized: "何の予定を\n作りますか？")
                )

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        // 4.4 で「日常」を「予定」にし、ふつうの予定をいちばん左に置いた
                        typeSegment(type: .daily, icon: PlanType.daily.icon, title: PlanType.daily.displayName)
                        typeSegment(type: .outing, icon: "figure.walk", title: String(localized: "おでかけ"))
                        typeSegment(type: .anniversary, icon: "heart.fill", title: String(localized: "記念日"))
                    }

                    // 選んだ結果をその場に出す。3つの違いは入力項目そのものなので、
                    // 名前から想像させずに済む
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 10, weight: .bold))
                        Text(selectedPlanType.inputSummary)
                            .font(.system(size: 13))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundColor(uiAccentColor.opacity(0.55))
                    .padding(.leading, 2)
                    .id(selectedPlanType)
                    .transition(.opacity)
                }
                .padding(.horizontal, 20)
                .animation(.easeInOut(duration: 0.2), value: selectedPlanType)

                // 箱をやめて直接書く。文字を大きくすると、
                // ここが今答える場所だと一目で分かる
                VStack(alignment: .leading, spacing: 10) {
                    Text("名前")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(uiAccentColor.opacity(0.5))

                    ZStack(alignment: .leading) {
                        if title.isEmpty {
                            Text(selectedPlanType.titlePlaceholder)
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(uiAccentColor.opacity(0.22))
                        }
                        TextField("", text: $title)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundColor(uiAccentColor)
                            .focused($isTitleFocused)
                            // 改行のキーはキーボードを閉じるだけにする（4.4）。
                            // 前は次の画面へ進んでいて、名前を打ち終えたつもりで押すとタグを選ぶ前に進んでしまった
                            .submitLabel(.done)
                            .onSubmit { isTitleFocused = false }
                    }

                    // 入れ終わったことが下線の色で分かる
                    Rectangle()
                        .fill(title.isEmpty ? uiAccentColor.opacity(0.15) : effectivePlanColor)
                        .frame(height: 2)
                        .animation(.easeInOut(duration: 0.2), value: title.isEmpty)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)

                tagField

                historyEntryButton

                Spacer(minLength: 20)
            }
        }
    }

    /// タグ。**予定の分類はここが本命**で、この上の種別は
    /// 次の質問で何を聞くかを決めるためだけのもの。
    /// そのため見出しに「任意」とは書かない
    private var tagField: some View {
        VStack(alignment: .leading, spacing: 10) {
            // カテゴリ（カレンダー）。作っている人だけに出る（3.0）
            if !PlanCategoryManager.shared.categories.isEmpty {
                Text("カテゴリ")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(uiAccentColor.opacity(0.5))
                PlanCategoryPicker(categoryId: $selectedCategoryId, tagIDs: $selectedTagIDs, accentColor: uiAccentColor)
                    .padding(.bottom, 6)
            }

            Text("タグ")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(uiAccentColor.opacity(0.5))

            PlanTagPicker(selectedIDs: $selectedTagIDs, accentColor: uiAccentColor, categoryId: selectedCategoryId)
        }
        .padding(.horizontal, 20)
    }

    /// 繰り返し。日常の用事は繰り返すが、おでかけには無い概念
    private var recurrenceField: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("繰り返し")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(uiAccentColor.opacity(0.5))

            RecurrencePicker(selection: $recurrence, textColor: uiAccentColor, fillColor: filledPlanColor,
                             fieldColor: uiAccentColor.opacity(0.06), height: 44, cornerRadius: AppRadius.large)
        }
        .padding(.horizontal, 20)
    }

    /// 今の選び方での通知。触っていなければ「通知の初期設定」
    private var selectedReminders: [PlanReminder] {
        reminderChoice ?? PlanReminderDefaults.shared.reminders(for: selectedPlanType)
    }

    private var hasDailyTime: Bool { selectedPlanType == .daily && !isDailyTimeUndecided }

    /// 通知（4.4）。作るときに鳴らすものを選べる
    private var reminderField: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("通知")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(uiAccentColor.opacity(0.5))

            ReminderPicker(
                selection: selectedReminders,
                options: PlanReminder.options(for: selectedPlanType, hasTime: hasDailyTime),
                isMissingTime: selectedPlanType == .daily && isDailyTimeUndecided,
                onToggle: { reminderChoice = PlanReminder.toggling($0, in: selectedReminders) },
                textColor: uiAccentColor, fillColor: filledPlanColor,
                fieldColor: uiAccentColor.opacity(0.06), height: 44, cornerRadius: AppRadius.large
            )
        }
        .padding(.horizontal, 20)
    }

    /// 履歴が1件もないうちはボタン自体を出さない
    @ViewBuilder
    private var historyEntryButton: some View {
        if !historyEntries.isEmpty {
            Button(action: { showHistoryPicker = true }) {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("履歴から作成")
                            .font(.headline)
                        Text("よく使う予定を選んですぐ作成")
                            .font(.caption)
                            .opacity(0.7)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .opacity(0.5)
                }
                .foregroundColor(uiAccentColor)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(uiAccentColor.opacity(0.1))
                .cornerRadius(AppRadius.large)
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.horizontal, 20)
        }
    }

    /// 種別の選択。
    ///
    /// 以前は説明文つきのカードを縦に3枚積んでいたが、種別は
    /// この先どの項目を聞くかを決めるだけのものになったので、
    /// 3つ横並びの小さな選択に落とした。名前とタグを同じ画面に収めるためでもある
    private func typeSegment(type: PlanType, icon: String, title: String) -> some View {
        let isSelected = selectedPlanType == type
        // 塗りは白文字が読める濃さまで落とす。
        // オレンジのまま白を載せると比 2.1 で読めず、かといって
        // 黒文字にすると3つのうち日常と記念日だけ黒になって揃わない
        let cardColor = ThemePreset.readableTint(planColorFor(type), on: .white)
        let onColor = Color.white

        return Button(action: {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                if selectedPlanType != type { reminderChoice = nil }
                selectedPlanType = type
            }
        }) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(isSelected ? onColor : cardColor)

                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                    .foregroundColor(isSelected ? onColor : uiAccentColor.opacity(0.7))
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(cardColor) : AnyShapeStyle(uiAccentColor.opacity(0.05)))
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Step 1: Date / DateTime
    @ViewBuilder
    private var step1Date: some View {
        switch selectedPlanType {
        case .outing:      outingDateStep
        case .daily:       dailyDateTimeStep
        case .anniversary: anniversaryDateStep
        }
    }

    /// 記念日は日付だけ。時刻も期間も持たない
    private var anniversaryDateStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(String(localized: "日付"), question: String(localized: "いつの記念日ですか？"), sub: String(localized: "毎年この日に知らせます。"))

            VStack(spacing: 0) {
                dateField(.dailyDate, label: String(localized: "日付"), date: $dailyDate)
            }
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(cardSurface)
            )
            .shadow(color: colorScheme == .dark ? .clear : Color.black.opacity(0.06), radius: 12, x: 0, y: 5)
            .padding(.horizontal, 20)

            Text("最初の年から数えて「何回目か」を出します。")
                .font(.system(size: 13))
                .foregroundColor(uiAccentColor.opacity(0.55))
                .padding(.horizontal, 24)

            reminderField
                .padding(.top, 6)

            Spacer(minLength: 20)
        }
        .scrollableStep()
    }

    private var outingDateStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(String(localized: "日程"), question: String(localized: "いつ行きますか？"))

            // 同じ体裁の行を2本置くと、開始と終了のつながりが読めない。
            // 1枚にまとめて、間に矢印を置く
            VStack(spacing: 0) {
                dateField(.start, label: String(localized: "開始"), date: $startDate)

                Divider()
                    .background(uiAccentColor.opacity(0.08))
                    .padding(.leading, 16)

                dateField(.end, label: String(localized: "終了"), date: $endDate, range: startDate...)
            }
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(cardSurface)
            )
            .shadow(color: colorScheme == .dark ? .clear : Color.black.opacity(0.06), radius: 12, x: 0, y: 5)
            .padding(.horizontal, 20)

            Group {
                if endDate < startDate {
                    Label("終了日は開始日以降にしてください", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(themeManager.currentTheme.error)
                } else {
                    Text(nightsText)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(effectivePlanColor)
                }
            }
            .padding(.horizontal, 24)

            reminderField
                .padding(.top, 6)

            Spacer(minLength: 20)
        }
        .scrollableStep()
    }

    /// 「2泊3日の日程になります」。選んだ日付が何日間になるのかを、
    /// その場で返す
    private var nightsText: String {
        let nights = Calendar.current.dayDifference(from: startDate, to: endDate)
        return nights <= 0 ? String(localized: "日帰りの予定です") : String(localized: "\(nights)泊\(nights + 1)日の日程になります")
    }

    private var dailyDateTimeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(String(localized: "日時"), question: String(localized: "いつですか？"))

            VStack(spacing: 0) {
                dateField(.dailyDate, label: String(localized: "日付"), date: $dailyDate)

                Divider()
                    .background(uiAccentColor.opacity(0.08))
                    .padding(.leading, 16)

                Divider()
                    .background(uiAccentColor.opacity(0.08))
                    .padding(.leading, 16)

                dailyUndecidedToggle

                if !isDailyTimeUndecided {
                    Divider()
                        .background(uiAccentColor.opacity(0.08))
                        .padding(.leading, 16)

                    dateField(.dailyTime, label: String(localized: "始まり"), date: $dailyTime, components: .hourAndMinute)
                }

                if hasDailyEndTime && !isDailyTimeUndecided {
                    Divider()
                        .background(uiAccentColor.opacity(0.08))
                        .padding(.leading, 16)

                    dateField(
                        .dailyEndTime,
                        label: String(localized: "終わり"),
                        date: $dailyEndTime,
                        components: .hourAndMinute,
                        onClear: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                hasDailyEndTime = false
                                expandedField = nil
                            }
                        }
                    )
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(cardSurface)
            )
            .shadow(color: colorScheme == .dark ? .clear : Color.black.opacity(0.06), radius: 12, x: 0, y: 5)
            .padding(.horizontal, 20)

            if !hasDailyEndTime && !isDailyTimeUndecided {
                addEndTimeButton
            }

            if selectedPlanType == .daily {
                recurrenceField
                    .padding(.top, 6)
            }

            reminderField
                .padding(.top, 6)

            Spacer(minLength: 20)
        }
        .scrollableStep()
    }

    /// 時間未定のスイッチ（3.5）。「行く日は決めたけど、時間はまだ」という用事のため
    private var dailyUndecidedToggle: some View {
        Toggle(isOn: Binding(
            get: { isDailyTimeUndecided },
            set: { newValue in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    isDailyTimeUndecided = newValue
                    if newValue, expandedField == .dailyTime || expandedField == .dailyEndTime {
                        expandedField = nil
                    }
                }
            }
        )) {
            VStack(alignment: .leading, spacing: 3) {
                Text("時間未定")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(uiAccentColor)
                Text("時間を決めずに、日付だけで入れます")
                    .font(.system(size: 12))
                    .foregroundColor(uiAccentColor.opacity(0.5))
            }
        }
        .tint(effectivePlanColor)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    /// 終わりの時間を足す口。
    /// 最初から欄を出すと、終わりを決めていない用事にも入力を強いることになる
    private var addEndTimeButton: some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                // 1時間後を初期値にする。ここから縮める人のほうが多い
                dailyEndTime = Calendar.current.date(byAdding: .hour, value: 1, to: dailyTime) ?? dailyTime
                hasDailyEndTime = true
                expandedField = .dailyEndTime
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                Text("終わりの時間を追加")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(effectivePlanColor)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                Capsule().strokeBorder(effectivePlanColor.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
        }
        .buttonStyle(PlainButtonStyle())
        .padding(.horizontal, 20)
    }

    private var cardSurface: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : themeManager.currentTheme.backgroundLight
    }

    /// 日付そのものを大きく出す。ラベルは小さく上に添える。
    ///
    /// 標準の compact ピッカーは自前の表示と二重になるため置いていない
    /// （隠そうとすると、灰色の日付ボタンがそのまま残る）。
    /// 行を押したらカレンダーがその場で開く形にする
    private func dateField(
        _ field: DateField,
        label: String,
        date: Binding<Date>,
        range: PartialRangeFrom<Date>? = nil,
        components: DatePickerComponents = .date,
        onClear: (() -> Void)? = nil
    ) -> some View {
        let isExpanded = expandedField == field

        return VStack(spacing: 0) {
            Button {
                // 日付や時刻を選ぶあいだは、予定名のキーボードを閉じる（4.2）
                hideKeyboard()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    expandedField = isExpanded ? nil : field
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(label)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(uiAccentColor.opacity(0.5))

                        Text(fieldValueText(date.wrappedValue, components: components))
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundColor(uiAccentColor)

                        if components == .date {
                            Text(Self.weekdayFormatter.string(from: date.wrappedValue))
                                .font(.system(size: 12))
                                .foregroundColor(uiAccentColor.opacity(0.5))
                        }
                    }

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(isExpanded ? effectivePlanColor : uiAccentColor.opacity(0.35))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .overlay(alignment: .trailing) {
                // 任意の欄だけ、外す口を出す
                if let onClear {
                    Button(action: onClear) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(uiAccentColor.opacity(0.28))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .padding(.trailing, 44)
                    .accessibilityLabel("終わりの時間を外す")
                }
            }

            if isExpanded {
                Group {
                    if components == .hourAndMinute {
                        DatePicker("", selection: date, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel)
                    } else if let range {
                        DatePicker("", selection: date, in: range, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    } else {
                        DatePicker("", selection: date, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                }
                .labelsHidden()
                .tint(effectivePlanColor)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .transition(.opacity)
            }
        }
    }

    /// 開いているカレンダーは常に1つだけにする
    private enum DateField {
        case start, end, dailyDate, dailyTime, dailyEndTime
    }

    private func fieldValueText(_ date: Date, components: DatePickerComponents) -> String {
        components == .hourAndMinute
            ? DateFormatter.japaneseTime.string(from: date)
            : Self.monthDayFormatter.string(from: date)
    }

    private static let monthDayFormatter = japaneseFormatter(AppLanguage.dateFormat("M月d日", template: "MMMd"))
    private static let weekdayFormatter = japaneseFormatter("EEEE")

    private static func japaneseFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = format
        return formatter
    }

    // MARK: - Step 2: Places
    private var step2Places: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(
                String(localized: "場所"),
                question: selectedPlanType == .outing ? String(localized: "行きたい場所は\nありますか？") : String(localized: "行く場所は\nありますか？"),
                sub: selectedPlanType == .outing ? String(localized: "いくつでも追加できます。") : String(localized: "あとから追加もできます。")
            )

            ScrollView {
                VStack(spacing: 10) {
                    if places.isEmpty {
                        HStack {
                            Image(systemName: "mappin.slash")
                                .foregroundColor(uiAccentColor.opacity(0.4))
                            Text("まだ場所が追加されていません")
                                .font(.subheadline)
                                .foregroundColor(uiAccentColor.opacity(0.4))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .background(uiAccentColor.opacity(0.07))
                        .cornerRadius(AppRadius.large)
                    } else {
                        ForEach(places) { place in
                            placeRow(place)
                        }
                    }

                    Button(action: { showMapPicker = true }) {
                        Label("場所を追加", systemImage: "plus.circle.fill")
                            .font(.headline)
                            .foregroundColor(uiAccentColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(effectivePlanColor.opacity(0.25))
                            .cornerRadius(AppRadius.large)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func placeRow(_ place: PlannedPlace) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.circle.fill")
                .foregroundColor(effectivePlanColor)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name)
                    .font(.headline)
                    .foregroundColor(uiAccentColor)
                if let address = place.address {
                    Text(address)
                        .font(.caption)
                        .foregroundColor(uiAccentColor.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer()
            Button(action: { deletePlace(place) }) {
                Image(systemName: "trash")
                    .foregroundColor(themeManager.currentTheme.error)
                    .padding(8)
            }
        }
        .padding(16)
        .background(uiAccentColor.opacity(0.1))
        .cornerRadius(AppRadius.large)
    }

    // MARK: - Step 3: Description + Link (daily only, optional)
    private var step3DescriptionAndLink: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                stepHeading(
                    String(localized: "内容とリンク"),
                    question: String(localized: "何をしますか？"),
                    sub: String(localized: "どちらも任意です。このまま保存できます。")
                )

                ZStack(alignment: .topLeading) {
                    if description.isEmpty {
                        Text("例：英語の課題をやる、ジムで30分走る")
                            .foregroundColor(uiAccentColor.opacity(0.3))
                            .font(.body)
                            .padding(.top, 8)
                            .padding(.leading, 4)
                    }
                    TextEditor(text: $description)
                        .resetFormMargins()
                        .font(.body)
                        .foregroundColor(uiAccentColor)
                        .frame(height: 140)
                        .scrollContentBackground(.hidden)
                        .focused($isDescriptionFocused)
                }
                .padding(16)
                .background(uiAccentColor.opacity(0.1))
                .cornerRadius(AppRadius.large)
                .padding(.horizontal, 20)

                HStack(spacing: 12) {
                    Image(systemName: "link")
                        .foregroundColor(uiAccentColor.opacity(0.6))
                    ZStack(alignment: .leading) {
                        if linkURL.isEmpty {
                            Text("https://example.com")
                                .foregroundColor(uiAccentColor.opacity(0.3))
                        }
                        TextField("", text: $linkURL)
                            .foregroundColor(uiAccentColor)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                    }
                }
                .padding(20)
                .background(uiAccentColor.opacity(0.1))
                .cornerRadius(AppRadius.large)
                .padding(.horizontal, 20)

                Spacer(minLength: 20)
            }
        }
    }

    // MARK: - History Picker View
    private var historyPickerView: some View {
        NavigationView {
            ZStack {
                backgroundGradient

                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(historyEntries) { entry in
                            Button(action: { applyHistory(entry) }) {
                                historyRow(entry)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("履歴から作成")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("閉じる") { showHistoryPicker = false }
                        .foregroundColor(uiAccentColor)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func historyRow(_ entry: HistoryEntry) -> some View {
        let color = planColorFor(entry.plan.planType)

        return HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(color.opacity(0.15))
                    .frame(width: 44, height: 44)
                Image(systemName: entry.plan.planType.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(color)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.plan.title)
                    .font(.headline)
                    .foregroundColor(uiAccentColor)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    Text("\(entry.count)回")
                    Text("最終 \(DateFormatter.japaneseMonthDay.string(from: entry.lastUsed))")
                    if !entry.plan.places.isEmpty {
                        Text("場所\(entry.plan.places.count)件")
                    }
                }
                .font(.caption)
                .foregroundColor(uiAccentColor.opacity(0.6))
            }

            Spacer(minLength: 0)

            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundColor(color)
        }
        .padding(14)
        .background(uiAccentColor.opacity(0.1))
        .cornerRadius(AppRadius.large)
    }

    /// 履歴の内容をフォームに流し込み、日付ステップから再開する
    /// すぐ作る画面で入れた内容を、そのまま引き継ぐ。名前と日付は決まっているので、場所を入れる手前から始める
    private func apply(_ draft: Plan) {
        selectedPlanType = draft.planType
        title = draft.title
        startDate = draft.startDate
        endDate = draft.endDate
        dailyDate = draft.startDate
        places = draft.places
        description = draft.description ?? ""
        linkURL = draft.linkURL ?? ""
        selectedTagIDs = draft.tagIDs
        selectedCategoryId = draft.categoryId
        reminderChoice = draft.reminders
        if draft.planType == .daily {
            recurrence = draft.recurrence
            isDailyTimeUndecided = draft.time == nil
            if let time = draft.time { dailyTime = time }
            hasDailyEndTime = draft.endTime != nil
            if let endTime = draft.endTime { dailyEndTime = endTime }
        }
        // 記念日は日付で終わるので日付から。ほかは場所から
        currentStep = draft.planType == .anniversary ? 1 : 2
    }

    private func applyHistory(_ entry: HistoryEntry) {
        let source = entry.plan
        let calendar = Calendar.current
        // カレンダーで選んだ日から開いたときは、その日に作る（今日にすると、選んだ日が変わってしまう）
        let today = initialDate ?? Date()

        selectedPlanType = source.planType
        title = source.title
        places = source.places
        description = source.description ?? ""
        linkURL = source.linkURL ?? ""
        // 同じ予定をまた作るなら仕分けも同じはず。付け直させない
        selectedTagIDs = source.tagIDs
        reminderChoice = source.reminders
        selectedCategoryId = source.categoryId

        // 日付は引き継がない（毎回変わるため）。おでかけの日数（2泊3日など）だけは保つ
        let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: source.startDate),
                                           to: calendar.startOfDay(for: source.endDate)).day ?? 0
        startDate = today
        endDate = source.planType == .outing
            ? calendar.date(byAdding: .day, value: max(span, 0), to: today) ?? today
            : today
        dailyDate = today

        // 時刻の無い日常の予定は、時間未定のまま引き継ぐ
        isDailyTimeUndecided = source.planType == .daily && source.time == nil

        // 時刻は時分だけ引き継ぎ、今日の日付上に組み立て直す
        if let previousTime = source.time {
            let components = calendar.dateComponents([.hour, .minute], from: previousTime)
            dailyTime = calendar.date(
                bySettingHour: components.hour ?? 0,
                minute: components.minute ?? 0,
                second: 0,
                of: today
            ) ?? today
        }

        if let previousEndTime = source.endTime {
            let components = calendar.dateComponents([.hour, .minute], from: previousEndTime)
            dailyEndTime = calendar.date(
                bySettingHour: components.hour ?? 0,
                minute: components.minute ?? 0,
                second: 0,
                of: today
            ) ?? today
            hasDailyEndTime = true
        } else {
            hasDailyEndTime = false
        }

        showHistoryPicker = false
        isGoingForward = true
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            currentStep = 1   // 種別とタイトルは決まっているので日付ステップへ
        }
    }

    private func addPlaceFromMapResult(_ result: MKMapItem, address: String? = nil) {
        places.append(PlannedPlace(
            name: result.name ?? String(localized: "名称不明"),
            latitude: result.placemark.coordinate.latitude,
            longitude: result.placemark.coordinate.longitude,
            // 地図で選んだ住所だけを使う。緯度・経度から作り直した場所の「住所」は国名になる
            address: address
        ))
        showMapPicker = false
    }

    // MARK: - Helper Methods
    private func deletePlace(_ place: PlannedPlace) {
        places.removeAll { $0.id == place.id }
    }

    /// 未入力の内容は nil として保存する（詳細画面で空欄が表示されないように）
    private var trimmedDescription: String? {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// スキームが省略されたURLに https:// を補完する
    private func normalizedLinkURL() -> String? {
        let trimmed = linkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        return "https://\(trimmed)"
    }

    private func savePlan() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let plan: Plan

        switch selectedPlanType {
        case .outing:
            plan = Plan(
                title: trimmedTitle,
                startDate: startDate,
                endDate: endDate < startDate ? startDate : endDate,
                places: places,
                planType: .outing,
                tagIDs: selectedTagIDs,
                reminders: selectedReminders
            )
        case .daily:
            plan = Plan(
                title: trimmedTitle,
                startDate: dailyDate,
                endDate: dailyDate,
                places: places,
                planType: .daily,
                time: isDailyTimeUndecided ? nil : dailyTime,
                endTime: hasDailyEndTime && !isDailyTimeUndecided ? dailyEndTime : nil,
                description: trimmedDescription,
                linkURL: normalizedLinkURL(),
                tagIDs: selectedTagIDs,
                recurrence: recurrence,
                reminders: selectedReminders
            )
        case .anniversary:
            // 記念日は時刻も場所も持たない。毎年めぐってくるものなので繰り返しは固定
            plan = Plan(
                title: trimmedTitle,
                startDate: dailyDate,
                endDate: dailyDate,
                places: [],
                planType: .anniversary,
                tagIDs: selectedTagIDs,
                recurrence: .yearly,
                reminders: selectedReminders
            )
        }

        var saved = plan
        saved.categoryId = selectedCategoryId
        onSave(saved)
        presentationMode.wrappedValue.dismiss()
    }
}

// MARK: - Preview
#Preview {
    AddPlanView { _ in }
}

private extension View {
    /// 日付のステップは、繰り返しと通知まで並ぶと小さい画面で下が切れるので、縦に動かせるようにする
    func scrollableStep() -> some View {
        ScrollView { self }
            .scrollDismissesKeyboard(.interactively)
    }
}
