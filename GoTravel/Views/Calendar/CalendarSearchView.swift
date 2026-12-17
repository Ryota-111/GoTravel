import SwiftUI

// MARK: - 予定を探す（4.4）
//
// 「あのお店に行ったのはいつだっけ」「次の歯医者は何日だっけ」を、月をめくらずに探す。
// 予定の名前・メモ・場所・タグ、旅行の名前・行き先から探し、押すとその日のカレンダーへ移る。
// 何も打っていないときは、これからの予定を近い順に出す

/// 探して見つかった予定1つ
struct CalendarSearchResult: Identifiable {
    enum Kind {
        case plan(Plan)
        case travel(TravelPlan)
    }

    let kind: Kind
    /// 押したときに移る日
    let date: Date
    let start: Date
    let end: Date

    var id: String {
        switch kind {
        case .plan(let plan): return "plan:\(plan.id)"
        case .travel(let travel): return "travel:\(travel.id)"
        }
    }

    var title: String {
        switch kind {
        case .plan(let plan): return plan.title
        case .travel(let travel): return travel.title
        }
    }

    /// これからか（終わりが今日より前でなければ、これから）
    func isUpcoming(today: Date, calendar: Calendar) -> Bool {
        calendar.startOfDay(for: end) >= calendar.startOfDay(for: today)
    }
}

enum CalendarSearch {
    /// 予定と旅行から探す。言葉が空なら全部
    static func results(query: String, plans: [Plan], travelPlans: [TravelPlan], tags: [PlanTag],
                        today: Date = Date(), calendar: Calendar = .current) -> [CalendarSearchResult] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        func matches(_ fields: [String?]) -> Bool {
            words.allSatisfy { word in fields.contains { $0?.localizedStandardContains(word) == true } }
        }
        let todayStart = calendar.startOfDay(for: today)
        func jumpDate(start: Date, end: Date) -> Date {
            // 続いている途中の予定は今日へ
            calendar.startOfDay(for: start) < todayStart && calendar.startOfDay(for: end) >= todayStart ? today : start
        }

        var results: [CalendarSearchResult] = []
        for plan in plans {
            let tagNames = tags.filter { plan.tagIDs.contains($0.id) }.map(\.name)
            let fields: [String?] = [plan.title, plan.description] + plan.places.map(\.name)
                + plan.places.map(\.address) + plan.scheduleItems.map(\.title) + tagNames
            guard matches(fields) else { continue }
            let end = plan.planType == .outing ? plan.endDate : plan.startDate
            results.append(CalendarSearchResult(kind: .plan(plan), date: jumpDate(start: plan.startDate, end: end),
                                                start: plan.startDate, end: end))
        }
        for travel in travelPlans {
            guard matches([travel.title, travel.destination]) else { continue }
            results.append(CalendarSearchResult(kind: .travel(travel), date: jumpDate(start: travel.startDate, end: travel.endDate),
                                                start: travel.startDate, end: travel.endDate))
        }
        return results
    }
}

/// 予定を探す画面（4.4）。
///
/// iOS の標準の検索の一覧ではなく、カレンダーと同じ色の面に、大きな検索欄と日付の札の付いた行を並べる。
/// 行は月ごとにまとめ、日付を札にして「いつの予定か」を名前より先に目で拾えるようにする。
/// 打った言葉は名前の中で色を変えて、どこが当たったかを見せる
struct CalendarSearchView: View {
    let plans: [Plan]
    let travelPlans: [TravelPlan]
    let onSelect: (CalendarSearchResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var themeManager = ThemeManager.shared
    @ObservedObject private var tagManager = PlanTagManager.shared
    @State private var query = ""
    @State private var scope: Scope = .upcoming
    @FocusState private var isFieldFocused: Bool

    private enum Scope { case upcoming, past }

    private var calendar: Calendar { .current }
    private var theme: ThemePreset { themeManager.currentTheme }
    private var textColor: Color { colorScheme == .dark ? theme.accent2 : theme.accent1 }
    private var surface: Color { theme.elevatedSurface(for: colorScheme) }
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    private var results: [CalendarSearchResult] {
        CalendarSearch.results(query: trimmedQuery, plans: plans, travelPlans: travelPlans, tags: tagManager.tags)
    }

    private var upcoming: [CalendarSearchResult] {
        let found = results.filter { $0.isUpcoming(today: Date(), calendar: calendar) }.sorted { $0.date < $1.date }
        // 何も打っていないときは近いものだけ
        return trimmedQuery.isEmpty ? Array(found.prefix(30)) : found
    }

    private var past: [CalendarSearchResult] {
        guard !trimmedQuery.isEmpty else { return [] }
        return results.filter { !$0.isUpcoming(today: Date(), calendar: calendar) }.sorted { $0.start > $1.start }
    }

    private var shown: [CalendarSearchResult] {
        trimmedQuery.isEmpty || scope == .upcoming ? upcoming : past
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 14)

            searchField
                .padding(.horizontal, 16)

            if trimmedQuery.isEmpty {
                tagSuggestions
                    .padding(.top, 12)
            } else {
                scopePicker
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }

            if shown.isEmpty {
                emptyState
                    .frame(maxHeight: .infinity)
            } else {
                resultList
            }
        }
        .background(
            LinearGradient(colors: colorScheme == .dark ? [theme.gradientDark, theme.backgroundDark] : [theme.gradientLight, theme.light],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { isFieldFocused = true }
        }
        .onChange(of: trimmedQuery) { _, _ in
            // これからに無く、過ぎた予定にだけあるときは、そちらを見せる
            if upcoming.isEmpty && !past.isEmpty { scope = .past } else if !upcoming.isEmpty { scope = .upcoming }
        }
    }

    // MARK: - 上

    private var header: some View {
        HStack {
            Text("予定を探す")
                .font(.title2.weight(.bold))
                .foregroundColor(textColor)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(textColor.opacity(0.7))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(surface))
            }
            .accessibilityLabel("閉じる")
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(theme.secondary)
            TextField("", text: $query, prompt: Text("予定・場所・旅行を探す").foregroundColor(theme.secondaryText))
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(textColor)
                .focused($isFieldFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(theme.secondaryText.opacity(0.7))
                }
                .accessibilityLabel("消す")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(surface))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.secondary.opacity(isFieldFocused ? 0.7 : 0.15), lineWidth: isFieldFocused ? 2 : 1)
        )
        .shadow(color: theme.accent1.opacity(colorScheme == .dark ? 0 : 0.08), radius: 10, x: 0, y: 4)
        .animation(.easeOut(duration: 0.15), value: isFieldFocused)
    }

    /// 何も打っていないとき、タグを押してそのタグの予定を探せる
    @ViewBuilder
    private var tagSuggestions: some View {
        let tags = Array(tagManager.tags.prefix(10))
        if !tags.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags) { tag in
                        Button {
                            query = tag.name
                        } label: {
                            HStack(spacing: 5) {
                                Circle().fill(tag.color).frame(width: 7, height: 7)
                                Text(tag.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(textColor)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(surface))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    /// 「これから」と「過ぎた予定」の切り替え。見つかった数も出す
    private var scopePicker: some View {
        HStack(spacing: 8) {
            scopeButton(String(localized: "これから"), count: upcoming.count, scope: .upcoming)
            scopeButton(String(localized: "過ぎた予定"), count: past.count, scope: .past)
            Spacer()
        }
    }

    private func scopeButton(_ title: String, count: Int, scope target: Scope) -> some View {
        let isOn = scope == target
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { scope = target }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                Text("\(count)")
                    .font(.system(size: 12, weight: .heavy))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(isOn ? Color.white.opacity(0.25) : theme.secondary.opacity(0.12)))
            }
            .foregroundColor(isOn ? ThemePreset.readableText(on: theme.secondary) : textColor)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(isOn ? theme.secondary : surface))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - 見つかった予定

    /// 月ごとのまとまり
    private var monthGroups: [(key: Date, items: [CalendarSearchResult])] {
        var groups: [(key: Date, items: [CalendarSearchResult])] = []
        for result in shown {
            let month = calendar.dateInterval(of: .month, for: result.date)?.start ?? result.date
            if let index = groups.firstIndex(where: { $0.key == month }) {
                groups[index].items.append(result)
            } else {
                groups.append((month, [result]))
            }
        }
        return groups
    }

    private var resultList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8, pinnedViews: []) {
                if trimmedQuery.isEmpty {
                    Text("これからの予定")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(theme.secondaryText)
                        .padding(.top, 4)
                }
                ForEach(monthGroups, id: \.key) { group in
                    Text(monthTitle(group.key))
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundColor(textColor)
                        .padding(.top, 10)
                        .padding(.leading, 4)
                    ForEach(group.items) { row($0) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func row(_ result: CalendarSearchResult) -> some View {
        let color = color(for: result)
        let isPast = !result.isUpcoming(today: Date(), calendar: calendar)
        return Button {
            onSelect(result)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                dateBadge(result, color: color)
                VStack(alignment: .leading, spacing: 4) {
                    Text(highlighted(result.title, size: 16))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(textColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 4) {
                        Image(systemName: icon(for: result))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(color)
                        Text(highlighted(detail(for: result), size: 12))
                            .font(.system(size: 12))
                            .foregroundColor(theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(theme.secondaryText.opacity(0.5))
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(surface))
            .opacity(isPast ? 0.8 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(String(localized: "押すと、この日のカレンダーへ移ります"))
    }

    /// 日付の札。曜日と日、何日かにまたがるものは最終日も
    private func dateBadge(_ result: CalendarSearchResult, color: Color) -> some View {
        let weekday = DateFormatter()
        weekday.locale = AppLanguage.locale
        weekday.dateFormat = "EEE"
        let isMultiDay = !calendar.isDate(result.start, inSameDayAs: result.end)
        let tint = ThemePreset.readableTint(color, on: surface)
        return VStack(spacing: 0) {
            Text(weekday.string(from: result.start))
                .font(.system(size: 10, weight: .bold))
            Text("\(calendar.component(.day, from: result.start))")
                .font(.system(size: 21, weight: .heavy, design: .rounded))
                .monospacedDigit()
            if isMultiDay {
                Text("〜\(calendar.component(.day, from: result.end))")
                    .font(.system(size: 9, weight: .bold))
                    .monospacedDigit()
            }
        }
        .foregroundColor(tint)
        .frame(width: 50, height: 56)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(colorScheme == .dark ? 0.28 : 0.14)))
    }

    /// 打った言葉に当たったところの色を変える
    private func highlighted(_ text: String, size: CGFloat) -> AttributedString {
        var attributed = AttributedString(text)
        for word in trimmedQuery.split(whereSeparator: \.isWhitespace) {
            var searchStart = attributed.startIndex
            while searchStart < attributed.endIndex,
                  let range = attributed[searchStart...].range(of: String(word), options: [.caseInsensitive, .widthInsensitive]) {
                attributed[range].foregroundColor = theme.secondary
                attributed[range].font = .system(size: size, weight: .heavy)
                searchStart = range.upperBound
            }
        }
        return attributed
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: trimmedQuery.isEmpty ? "calendar" : "magnifyingglass")
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(theme.secondary)
                .frame(width: 64, height: 64)
                .background(Circle().fill(surface))
            Text(trimmedQuery.isEmpty ? String(localized: "これからの予定はありません") : String(localized: "「\(trimmedQuery)」は見つかりませんでした"))
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(textColor)
                .multilineTextAlignment(.center)
            Text("予定の名前・場所・メモから探せます。")
                .font(.system(size: 13))
                .foregroundColor(theme.secondaryText)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 80)
    }

    private func monthTitle(_ month: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("yyyy年M月", template: "yMMMM")
        return formatter.string(from: month)
    }

    private func icon(for result: CalendarSearchResult) -> String {
        switch result.kind {
        case .plan(let plan): return plan.planType.icon
        case .travel: return "airplane"
        }
    }

    private func color(for result: CalendarSearchResult) -> Color {
        switch result.kind {
        case .plan(let plan):
            return tagManager.tags(for: plan.tagIDs).first?.color ?? plan.planType.color(theme)
        case .travel(let travel):
            return travel.cardColor ?? theme.travelColor
        }
    }

    /// 「20:00 · 鎌倉駅」「12/14〜12/17 · 沖縄」
    private func detail(for result: CalendarSearchResult) -> String {
        var parts: [String] = []
        if !calendar.isDate(result.start, inSameDayAs: result.end) {
            let short = DateFormatter()
            short.locale = AppLanguage.locale
            short.dateFormat = AppLanguage.dateFormat("M/d", template: "Md")
            parts.append(short.string(from: result.start) + "〜" + short.string(from: result.end))
        }
        switch result.kind {
        case .plan(let plan):
            if plan.planType == .daily, let time = plan.time {
                parts.append(DateFormatter.japaneseTime.string(from: time))
            } else if plan.planType == .daily {
                parts.append(String(localized: "時間未定"))
            }
            if let place = plan.places.first?.name, !place.isEmpty { parts.append(place) }
            if plan.planType == .anniversary { parts.append(PlanType.anniversary.displayName) }
        case .travel(let travel):
            if !travel.destination.isEmpty { parts.append(travel.destination) }
        }
        return parts.isEmpty ? (DateFormatter.japaneseDate.string(from: result.start)) : parts.joined(separator: " · ")
    }
}
