import SwiftUI

/// カレンダーから予定をすぐ作る画面（4.4）。
///
/// 予定を作る画面（`AddPlanView`）は種類・日付・場所・内容を1つずつ聞くので、
/// 名前と時刻だけの予定でも「次へ」を何度も押していた。ほかのカレンダーのように1枚で入れて保存できるようにし、
/// 場所やメモを入れたいときだけ「詳しく入れる」から今の画面へ続ける。
struct QuickAddPlanSheet: View {
    /// 作る日（カレンダーで選んでいる日）
    let date: Date
    /// 始める時刻。時間割の空いた時間を押したときに入る
    var initialTime: Date? = nil
    /// 終わる時刻。時間割をなぞったときに入る（無ければ始まりの1時間後）
    var initialEndTime: Date? = nil
    /// 入れるカテゴリ。nil は「自分用」
    var categoryId: String? = nil
    /// 名前を打つと出す候補の元（前に作った予定）
    var historyPlans: [Plan] = []
    var onSave: (Plan) -> Void
    /// 入れた内容のまま、詳しく入れる画面へ続ける
    var onMoreDetails: (Plan) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var themeManager = ThemeManager.shared
    @ObservedObject private var tagManager = PlanTagManager.shared
    @FocusState private var isTitleFocused: Bool

    @State private var title = ""
    @State private var planType: PlanType = .daily
    @State private var day = Date()
    @State private var endDay = Date()
    @State private var startTime = Date()
    @State private var endTime = Date()
    @State private var isTimeUndecided = false
    @State private var recurrence: PlanRecurrence = .none
    /// 選んだ通知。nil は触っていない状態で、種類ごとの「通知の初期設定」を使う
    @State private var reminderChoice: [PlanReminder]?
    @State private var isNotificationDenied = false
    @State private var tagIDs: [String] = []
    /// 候補から選んだ予定。場所・メモ・リンクも引き継ぐ
    @State private var source: Plan?
    @State private var hasSetUp = false

    private var theme: ThemePreset { themeManager.currentTheme }
    private var textColor: Color { theme.adaptiveText(for: colorScheme) }
    private var typeColor: Color { planType.color(theme) }
    private var filledColor: Color { ThemePreset.readableTint(typeColor, on: .white) }
    private var calendar: Calendar { Calendar.current }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmedTitle.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    titleField
                    if !suggestions.isEmpty { suggestionRow }
                    typePicker
                    dateRows
                    if !availableTags.isEmpty { tagRow }
                    moreDetailsButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(background)
        .onAppear(perform: setUp)
        .onChange(of: day) { _, new in
            if endDay < new { endDay = new }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: planType)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: isTimeUndecided)
    }

    // MARK: - 見出し

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(textColor.opacity(0.7))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(textColor.opacity(0.08)))
            }
            .accessibilityLabel("閉じる")

            Spacer()

            Text("新しい予定")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(textColor)

            Spacer()

            Button(action: save) {
                Text("保存")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(canSave ? .white : textColor.opacity(0.35))
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .background(Capsule().fill(canSave ? AnyShapeStyle(filledColor) : AnyShapeStyle(textColor.opacity(0.08))))
            }
            .disabled(!canSave)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var background: some View {
        ZStack {
            colorScheme == .dark ? theme.backgroundDark : theme.backgroundLight
            RadialGradient(colors: [typeColor.opacity(colorScheme == .dark ? 0.26 : 0.14), .clear],
                           center: UnitPoint(x: 0.05, y: 0), startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.3), value: planType)
    }

    // MARK: - 名前

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .leading) {
                if title.isEmpty {
                    Text(planType.titlePlaceholder)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(textColor.opacity(0.22))
                        .allowsHitTesting(false)
                }
                TextField("", text: $title)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(textColor)
                    .tint(filledColor)
                    .focused($isTitleFocused)
                    .submitLabel(.done)
                    // 名前を打って改行を押せば、それで保存する
                    .onSubmit { if canSave { save() } }
                    .accessibilityLabel("予定の名前")
            }
            Rectangle()
                .fill(isTitleFocused ? filledColor : textColor.opacity(0.12))
                .frame(height: 2)
        }
    }

    /// 打った名前で始まる、前に作った予定（よく作った順に3つまで）
    private var suggestions: [Plan] {
        let query = trimmedTitle.lowercased()
        guard !query.isEmpty, source == nil else { return [] }
        let grouped = Dictionary(grouping: historyPlans) {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        return grouped
            .filter { key, _ in key != query && key.hasPrefix(query) }
            .sorted { lhs, rhs in
                lhs.value.count != rhs.value.count ? lhs.value.count > rhs.value.count : lhs.key < rhs.key
            }
            .prefix(3)
            .compactMap { $0.value.max { $0.startDate < $1.startDate } }
    }

    private var suggestionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions) { plan in
                    Button {
                        apply(plan)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 11, weight: .bold))
                            Text(plan.title)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            if plan.planType == .daily, let time = plan.time {
                                Text(Self.timeFormatter.string(from: time))
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                    .opacity(0.6)
                            }
                        }
                        .foregroundColor(textColor.opacity(0.8))
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(Capsule().fill(textColor.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(String(localized: "前に作った予定と同じ内容で入れます"))
                }
            }
        }
    }

    // MARK: - 種類

    private var typePicker: some View {
        HStack(spacing: 6) {
            ForEach([PlanType.daily, .outing, .anniversary], id: \.self) { type in
                let isSelected = planType == type
                Button {
                    if planType != type { reminderChoice = nil }
                    planType = type
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: type.icon)
                            .font(.system(size: 11, weight: .bold))
                        Text(type.displayName)
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundColor(isSelected ? .white : textColor.opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(
                        Capsule().fill(isSelected
                                       ? AnyShapeStyle(ThemePreset.readableTint(type.color(theme), on: .white))
                                       : AnyShapeStyle(textColor.opacity(0.06)))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: - 日付と時刻

    private var dateRows: some View {
        VStack(spacing: 0) {
            switch planType {
            case .daily:
                row(icon: "calendar", title: String(localized: "日付")) {
                    picker($day, .date)
                }
                divider
                row(icon: "clock", title: String(localized: "時刻")) {
                    if isTimeUndecided {
                        Text("時間未定")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(textColor.opacity(0.5))
                    } else {
                        HStack(spacing: 4) {
                            picker(startBinding, .hourAndMinute)
                            // 始まりと終わりのあいだ。薄く小さいと見えず、同じ時刻が2つあるように見えた
                            Text("〜")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(textColor.opacity(0.75))
                                .padding(.horizontal, 2)
                                // 時刻の欄に場所を取られて消えないように
                                .fixedSize()
                                .layoutPriority(1)
                            picker($endTime, .hourAndMinute)
                        }
                    }
                }
                divider
                Toggle(isOn: $isTimeUndecided) {
                    HStack(spacing: 10) {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(textColor.opacity(0.45))
                            .frame(width: 22)
                        Text("時間未定")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(textColor)
                    }
                }
                .tint(filledColor)
                .padding(.vertical, 8)
                divider
                row(icon: "repeat", title: String(localized: "繰り返し")) {
                    // 「2週ごと」のような間隔は、詳しく入れる画面で選ぶ
                    Menu {
                        Picker("繰り返し", selection: $recurrence) {
                            ForEach(PlanRecurrence.choices, id: \.self) { choice in
                                Text(choice.displayName).tag(choice)
                            }
                            if !PlanRecurrence.choices.contains(recurrence) {
                                Text(recurrence.displayName).tag(recurrence)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(recurrence.displayName)
                                .font(.system(size: 15, weight: .semibold))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(recurrence == .none ? textColor.opacity(0.5) : filledColor)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Capsule().fill(textColor.opacity(0.06)))
                    }
                }
            case .outing:
                row(icon: "calendar", title: String(localized: "行く日")) {
                    picker($day, .date)
                }
                divider
                row(icon: "arrow.turn.down.right", title: String(localized: "帰る日")) {
                    picker($endDay, .date, from: day)
                }
            case .anniversary:
                row(icon: "heart", title: String(localized: "日付")) {
                    picker($day, .date)
                }
                divider
                HStack(spacing: 10) {
                    Image(systemName: "repeat")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textColor.opacity(0.45))
                        .frame(width: 22)
                    Text("毎年くり返して、あと何日かを数えます")
                        .font(.system(size: 13))
                        .foregroundColor(textColor.opacity(0.55))
                    Spacer()
                }
                .padding(.vertical, 12)
            }
            divider
            reminderRow
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(textColor.opacity(0.05)))
    }

    // MARK: - 通知

    private var selectedReminders: [PlanReminder] {
        reminderChoice ?? PlanReminderDefaults.shared.reminders(for: planType)
    }

    private var reminderOptions: [PlanReminder] {
        PlanReminder.options(for: planType, hasTime: planType == .daily && !isTimeUndecided)
    }

    /// 鳴らす通知。選ぶたびに閉じると何本も選ぶのが手間なので、メニューは開いたままにする
    private var reminderRow: some View {
        let active = reminderOptions.filter(selectedReminders.contains)
        return VStack(alignment: .leading, spacing: 0) {
            row(icon: active.isEmpty ? "bell.slash" : "bell", title: String(localized: "通知")) {
                Menu {
                    ForEach(reminderOptions) { reminder in
                        Toggle(reminder.displayName, isOn: Binding(
                            get: { selectedReminders.contains(reminder) },
                            set: { _ in reminderChoice = PlanReminder.toggling(reminder, in: selectedReminders) }
                        ))
                        .menuActionDismissBehavior(.disabled)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(PlanReminder.summary(active))
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(active.isEmpty ? textColor.opacity(0.5) : filledColor)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Capsule().fill(textColor.opacity(0.06)))
                }
                .accessibilityLabel(String(localized: "通知：\(PlanReminder.summary(active))"))
            }
            if isNotificationDenied && !active.isEmpty {
                NotificationsOffNote(textColor: textColor, tint: filledColor)
                    .padding(.leading, 32)
                    .padding(.bottom, 10)
            }
        }
        .task { isNotificationDenied = await NotificationsOffNote.isDenied() }
    }

    private var divider: some View {
        Rectangle().fill(textColor.opacity(0.08)).frame(height: 1).padding(.leading, 32)
    }

    private func row<Content: View>(icon: String, title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(textColor.opacity(0.45))
                .frame(width: 22)
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(textColor)
            Spacer(minLength: 8)
            content()
        }
        .frame(minHeight: 50)
    }

    /// 始まりを動かしたら、長さを保ったまま終わりもずらす
    private var startBinding: Binding<Date> {
        Binding(get: { startTime }, set: { new in
            let length = endTime.timeIntervalSince(startTime)
            startTime = new
            endTime = new.addingTimeInterval(length > 0 ? length : 3600)
        })
    }

    private func picker(_ value: Binding<Date>, _ components: DatePickerComponents, from lower: Date? = nil) -> some View {
        Group {
            if let lower {
                DatePicker("", selection: value, in: lower..., displayedComponents: components)
            } else {
                DatePicker("", selection: value, displayedComponents: components)
            }
        }
        .labelsHidden()
        .tint(filledColor)
        .environment(\.locale, AppLanguage.locale)
    }

    // MARK: - タグ

    private var availableTags: [PlanTag] {
        tagManager.tags(inCategory: categoryId)
    }

    private var tagRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(availableTags) { tag in
                    let isOn = tagIDs.contains(tag.id)
                    Button {
                        if isOn { tagIDs.removeAll { $0 == tag.id } } else { tagIDs.append(tag.id) }
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(tag.color).frame(width: 7, height: 7)
                            Text(tag.name)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundColor(isOn
                                         ? ThemePreset.readableTint(tag.color, on: colorScheme == .dark ? .black : .white)
                                         : textColor.opacity(0.65))
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(
                            Capsule().fill(isOn ? tag.color.opacity(colorScheme == .dark ? 0.32 : 0.18) : textColor.opacity(0.05))
                        )
                        .overlay(Capsule().stroke(isOn ? tag.color.opacity(0.6) : .clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "タグ：\(tag.name)"))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.vertical, 1)
        }
    }

    // MARK: - 詳しく入れる

    private var moreDetailsButton: some View {
        Button {
            onMoreDetails(makePlan())
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                Text(planType == .anniversary ? String(localized: "詳しく入れる") : String(localized: "場所やメモも入れる"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .opacity(0.5)
            }
            .foregroundColor(textColor.opacity(0.7))
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(textColor.opacity(0.12), lineWidth: 1))
            // 枠の中のどこを押しても効くように（線だけだと文字の上しか押せない）
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 作る

    private func setUp() {
        guard !hasSetUp else { return }
        hasSetUp = true
        day = calendar.startOfDay(for: date)
        endDay = day
        // 時刻の初期値は、押した時刻か、次のちょうどの時刻（その日に合わせる）
        let start = initialTime ?? {
            let next = calendar.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
            let hour = calendar.component(.hour, from: next)
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        }()
        startTime = start
        endTime = initialEndTime.flatMap { $0 > start ? $0 : nil } ?? start.addingTimeInterval(3600)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { isTitleFocused = true }
    }

    /// 候補の予定と同じ内容にする。日付は今選んでいる日のまま、時刻と長さを引き継ぐ
    private func apply(_ plan: Plan) {
        source = plan
        title = plan.title
        planType = plan.planType
        tagIDs = plan.tagIDs
        recurrence = plan.planType == .daily ? plan.recurrence : .none
        // 前と同じ予定なら、鳴らし方も前と同じにする
        reminderChoice = plan.reminders
        if plan.planType == .outing {
            let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: plan.startDate),
                                               to: calendar.startOfDay(for: plan.endDate)).day ?? 0
            endDay = calendar.date(byAdding: .day, value: max(span, 0), to: day) ?? day
        }
        if plan.planType == .daily {
            if let time = plan.time {
                isTimeUndecided = false
                let start = Self.onDay(day, time: time, calendar: calendar)
                startTime = start
                let end = plan.endTime.map { Self.onDay(day, time: $0, calendar: calendar) }
                endTime = end.flatMap { $0 > start ? $0 : nil } ?? start.addingTimeInterval(3600)
            } else {
                isTimeUndecided = true
            }
        }
    }

    static func onDay(_ day: Date, time: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    private func makePlan() -> Plan {
        let reminders = selectedReminders
        var plan: Plan
        switch planType {
        case .daily:
            plan = Plan(title: trimmedTitle, startDate: day, endDate: day,
                        places: source?.places ?? [], planType: .daily,
                        time: isTimeUndecided ? nil : startTime,
                        endTime: isTimeUndecided || endTime <= startTime ? nil : endTime,
                        description: source?.description, linkURL: source?.linkURL,
                        tagIDs: tagIDs, recurrence: recurrence,
                        reminders: reminders)
        case .outing:
            plan = Plan(title: trimmedTitle, startDate: day, endDate: max(endDay, day),
                        places: source?.places ?? [], planType: .outing, tagIDs: tagIDs, reminders: reminders)
        case .anniversary:
            plan = Plan(title: trimmedTitle, startDate: day, endDate: day, places: [],
                        planType: .anniversary, tagIDs: tagIDs, recurrence: .yearly, reminders: reminders)
        }
        plan.categoryId = categoryId
        return plan
    }

    private func save() {
        guard canSave else { return }
        onSave(makePlan())
        dismiss()
    }

    private static var timeFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = "H:mm"
        return formatter
    }
}
