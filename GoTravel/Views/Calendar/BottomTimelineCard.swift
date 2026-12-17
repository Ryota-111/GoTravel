import Foundation
import SwiftUI
import EventKit

struct BottomTimelineCard: View {
    let selectedDate: Date
    let timelineItems: [CalendarTimelineItem]
    @Binding var isExpanded: Bool
    var onAddPlan: () -> Void = {}
    /// 閉じているときの高さ（画面の高さに対する割合）。タイルの表示では、マスに予定の名前が出るので低くする（3.5）
    var collapsedFraction: CGFloat = 0.35
    /// 上のカレンダーの下の端（"calendarRoot" の座標）。6段の月でも最後の段を隠さないよう、閉じた高さをその下に収める（3.8）
    var calendarBottom: CGFloat? = nil
    /// 選んだ日の祝日の名前（4.4）。日付の下に赤く出す
    var holidayName: String? = nil

    @EnvironmentObject var plansViewModel: PlansViewModel
    @EnvironmentObject var travelViewModel: TravelPlanViewModel
    @ObservedObject var themeManager = ThemeManager.shared

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var dragOffset: CGFloat = 0
    /// 中身（つまみ・見出し・予定の一覧）の高さ。iPad では閉じた高さを中身に合わせる（3.8）
    @State private var chromeHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 0) {
                    // Grip bar
                    gripBar
                        .padding(.top, 12)
                        .padding(.bottom, 8)

                    // Header
                    headerSection
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                        .background(GeometryReader { proxy in
                            Color.clear
                                .onAppear { chromeHeight = proxy.size.height + 25 }
                                .onChange(of: proxy.size.height) { _, value in chromeHeight = value + 25 }
                        })

                    if timelineItems.isEmpty {
                        emptyStateView
                            .frame(maxHeight: .infinity, alignment: .top)
                    } else {
                        timelineScrollView
                            // 一覧は下のタブの裏まで描かず、シートの中で切る。
                            // 切れ目でぶつりと切れて見えないよう、下の端だけ薄くする
                            .clipped()
                            .mask(
                                VStack(spacing: 0) {
                                    Color.black
                                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                                        .frame(height: 18)
                                }
                            )

                        // 「この日に追加」は一覧の最後ではなくシートの下に置き、いつも押せるようにする（4.4）。
                        // 一覧の最後にあると、シートが低いときに下のタブの裏に隠れていた。
                        // ただし、6段の月などでシートがとても低いときは、これを置くと一覧の場所が無くなり、
                        // 1件目の予定の名前が半分しか見えなかった（ご報告から）。そのときは出さず、一覧を見せる
                        // （見出しの＋からも同じように足せる）
                        if showsAddButton(in: geometry) {
                            addOnThisDayButton
                                .padding(.horizontal, 20)
                                .padding(.top, 6)
                                .padding(.bottom, 10)
                        }
                    }
                }
                .frame(height: currentHeight(for: geometry))
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 24)
                        // 背後のカレンダーより一段明るい面にする。
                        // 同じ色だと、シートの上端が影だけになって境目が見えない
                        .fill(themeManager.currentTheme.elevatedSurface(for: colorScheme))
                        .shadow(color: themeManager.currentTheme.accent1.opacity(0.15), radius: 20, x: 0, y: -5)
                )
                .offset(y: max(0, dragOffset))
            }
            .gesture(dragGesture)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: isExpanded)
            .animation(.spring(response: 0.3, dampingFraction: 0.9), value: dragOffset)
        }
    }

    private func minHeight(for geometry: GeometryProxy) -> CGFloat {
        var preferred = geometry.size.height * collapsedFraction
        // iPad は画面が高く、予定が少ないとシートの下半分が空いていた。中身の高さまで縮める（3.8）
        if horizontalSizeClass == .regular, chromeHeight > 0, listHeight > 0 {
            preferred = min(preferred, chromeHeight + listHeight + (timelineItems.isEmpty ? 12 : 72))
        }
        guard let calendarBottom, calendarBottom > 0 else { return preferred }
        // カレンダーの下の端からシートの下の端までの空き。シートの見出しが読める高さは残す
        let available = geometry.frame(in: .named("calendarRoot")).maxY - calendarBottom - 6
        return max(min(preferred, available), 150)
    }

    /// 「この日に追加」の枠（上下の余白を含む）と、予定1件分の行の高さ
    private static let addButtonBlockHeight: CGFloat = 62
    private static let rowHeight: CGFloat = 56

    /// シートの下に「この日に追加」を置いても、予定が1件は丸ごと見えるか
    private func showsAddButton(in geometry: GeometryProxy) -> Bool {
        if isExpanded || chromeHeight == 0 { return true }
        let roomForList = currentHeight(for: geometry) - chromeHeight
        return roomForList - Self.addButtonBlockHeight >= Self.rowHeight
    }

    private func maxHeight(for geometry: GeometryProxy) -> CGFloat {
        geometry.size.height * 0.88
    }

    private func currentHeight(for geometry: GeometryProxy) -> CGFloat {
        isExpanded ? maxHeight(for: geometry) : minHeight(for: geometry)
    }

    // MARK: - Grip Bar
    private var gripBar: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.secondary.opacity(0.3))
            .frame(width: 40, height: 5)
    }

    // MARK: - Header Section
    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(formattedDate)
                    .font(.headline.bold())
                    .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)


                HStack(spacing: 6) {
                    if let holidayName {
                        Text(holidayName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(CalendarHolidayStyle.color(for: colorScheme))
                    }
                    Text("\(timelineItems.count)件の予定")
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.accent3)
                }
            }

            Spacer()

            // この日に予定を足す。シートが低いときは一覧の下の「この日に追加」が下のタブに隠れるので、
            // 見出しにも置いていつでも押せるようにする（3.8）
            Button(action: onAddPlan) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundColor(themeManager.currentTheme.secondary)
            }
            .accessibilityLabel("この日に予定を追加")

            Button(action: {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    isExpanded.toggle()
                }
            }) {
                Image(systemName: isExpanded ? "chevron.down.circle.fill" : "chevron.up.circle.fill")
                    .font(.title3)
                    .foregroundColor(themeManager.currentTheme.secondary)
            }
        }
    }

    // MARK: - Timeline Scroll View
    private var timelineScrollView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(timelineItems.enumerated()), id: \.element.id) { index, item in
                    TimelineItemCard(
                        item: item,
                        isLast: index == timelineItems.count - 1,
                        state: rowState(index: index)
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
            .background(listHeightReader)
        }
    }

    /// 選んだ日に予定を足す導線。
    ///
    /// 右上の＋は今日の日付で始まるため、8月30日を見ていても
    /// 8月30日の予定は作れなかった
    private var addOnThisDayButton: some View {
        Button(action: onAddPlan) {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                Text("この日に追加")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(themeManager.currentTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous)
                    .strokeBorder(
                        themeManager.currentTheme.secondaryText.opacity(0.35),
                        style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    /// 今日を選んでいるときだけ、過ぎた分と次の1件を出し分ける。
    ///
    /// **時刻を持たない予定は対象にしない。** おでかけ・記念日・旅行は
    /// 日付だけの予定で、並べ替えのために 0:00 を入れてある。
    /// これを時刻として数えると、日付が変わった瞬間に「0:00 に終わった予定」
    /// と見なされ、当日なのに薄く表示されてしまう
    private func rowState(index: Int) -> CalendarRowState {
        guard Calendar.current.isDateInToday(selectedDate) else { return .flat }
        guard timelineItems.indices.contains(index),
              timelineItems[index].hasTime else { return .flat }

        let nowMinutes = ScheduleNowPointer.minutes(of: Date())
        // 「いま」にするのは時刻を持つ予定だけ。終日の予定を挟んで判定しない。
        // 始まっていて終わっていない予定を「いま」にする（4.4。以前は次に始まる予定だった）
        let slots = timelineItems.map { item -> ScheduleNowPointer.Slot in
            let end = item.relatedPlan?.endTime ?? (item.hasTime ? item.externalEvent?.end : nil)
            return ScheduleNowPointer.Slot(start: item.hasTime ? ScheduleNowPointer.minutes(of: item.time) : nil,
                                           end: end.map { ScheduleNowPointer.minutes(of: $0) }, now: nowMinutes)
        }
        guard let nowIndex = ScheduleNowPointer.currentIndex(slots) else {
            return .past
        }

        if index < nowIndex { return .past }
        if index == nowIndex { return .now }
        return .future
    }

    // MARK: - Empty State
    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Text("予定がありません")
                .font(.subheadline)
                .foregroundColor(themeManager.currentTheme.accent3)

            addOnThisDayButton
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
        .padding(.bottom, 20)
        .background(listHeightReader)
    }

    /// 予定の一覧の高さを測る
    private var listHeightReader: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { listHeight = proxy.size.height }
                .onChange(of: proxy.size.height) { _, value in listHeight = value }
        }
    }

    // MARK: - Drag Gesture
    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                let translation = value.translation.height
                // 下方向のドラッグのみ許可（正の値）
                if translation > 0 {
                    dragOffset = translation * 0.5
                } else {
                    // 上方向のドラッグは抵抗を加える
                    dragOffset = translation * 0.2
                }
            }
            .onEnded { value in
                let translation = value.translation.height
                let velocity = value.predictedEndTranslation.height

                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    // 上方向のスワイプ（展開）
                    if translation < -80 || velocity < -200 {
                        if !isExpanded {
                            isExpanded = true
                        }
                    }
                    // 下方向のスワイプ（縮小）
                    else if translation > 80 || velocity > 200 {
                        if isExpanded {
                            isExpanded = false
                        }
                    }
                    // 元に戻す
                    dragOffset = 0
                }
            }
    }

    // MARK: - Date Formatter
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        formatter.locale = AppLanguage.locale
        return formatter.string(from: selectedDate)
    }
}

/// タイムラインの1行の状態。
/// 過ぎた・次の1件・これからは、選んだ日が今日のときだけ意味を持つ
enum CalendarRowState {
    case past, now, future, flat
}

// MARK: - Timeline Item Card
struct TimelineItemCard: View {
    let item: CalendarTimelineItem
    let isLast: Bool
    var state: CalendarRowState = .flat

    @EnvironmentObject var plansViewModel: PlansViewModel
    @EnvironmentObject var travelViewModel: TravelPlanViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @ObservedObject var tagManager = PlanTagManager.shared
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        CalendarItemLink(item: item) { cardContent }
    }

    /// この行の予定に付いているタグ。旅行計画はタグを持たない
    private var planTags: [PlanTag] {
        guard let plan = item.relatedPlan else { return [] }
        return tagManager.tags(for: plan.tagIDs)
    }

    /// 終わりの時刻。日常の予定だけが持つ
    private var endTimeText: String? {
        if let event = item.externalEvent, item.hasTime {
            return DateFormatter.japaneseTime.string(from: event.end)
        }
        guard let endTime = item.relatedPlan?.endTime else { return nil }
        return DateFormatter.japaneseTime.string(from: endTime)
    }

    /// 旅行計画・予定計画と同じ時刻レール。
    ///
    /// 以前は1件ごとに50ptの丸と影付きカードを積んでいたため、
    /// 閉じた高さでは2件しか見えず、時刻もカードの中に埋もれていた
    private var cardContent: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(formatTimeOrDate(item.time, type: item.type, hasTime: item.hasTime))
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundColor(state == .past
                                     ? themeManager.currentTheme.secondaryText.opacity(0.6)
                                     : themeManager.currentTheme.secondaryText)

                // 終わりの時刻はレールの下に小さく続ける。
                // 「14:00 〜 15:30」と1行にすると52ptの時刻欄に収まらない
                if let endTimeText {
                    Text("〜" + endTimeText)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.7))
                }
            }
            .frame(width: 52, alignment: .trailing)
            .padding(.top, 1)

            // レール
            VStack(spacing: 0) {
                dot

                if !isLast {
                    Rectangle()
                        .fill(state == .past
                              ? markColor.opacity(0.4)
                              : themeManager.currentTheme.secondaryText.opacity(0.18))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 12)
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.top, 3)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    // 種別は色と小さなアイコンで示す。50ptの丸は要らない
                    Image(systemName: iconName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(markColor)

                    Text(item.title)
                        .font(.system(size: 15, weight: state == .now ? .bold : .semibold))
                        .foregroundColor(state == .past
                                         ? themeManager.currentTheme.secondaryText
                                         : (colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1))
                        .lineLimit(1)

                    tagChip
                }

                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                        .lineLimit(2)
                }
            }
            // 行間はここで決まる。詰めすぎると時刻の並びが読みにくい
            .padding(.bottom, 20)

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.4))
                .padding(.top, 2)
        }
    }

    /// 代表タグ。一覧のカード（`PlanEventCardView`）と同じ大きさ・同じ出し方に揃える
    @ViewBuilder
    private var tagChip: some View {
        if let tag = planTags.first {
            Text(tag.name)
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
                .foregroundColor(state == .past ? themeManager.currentTheme.secondaryText : tag.color)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    tag.color.opacity(state == .past ? 0.08 : (colorScheme == .dark ? 0.24 : 0.14)),
                    in: RoundedRectangle(cornerRadius: AppRadius.small)
                )

            if planTags.count > 1 {
                Text("+\(planTags.count - 1)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
        }
    }

    /// レールの点。過ぎた分は塗り、次の1件は光らせ、これからは中を抜く
    @ViewBuilder
    private var dot: some View {
        switch state {
        case .now:
            Circle()
                .fill(markColor)
                .frame(width: 12, height: 12)
                .overlay(Circle().stroke(markColor.opacity(0.16), lineWidth: 5))
        case .past:
            Circle()
                .fill(markColor.opacity(0.55))
                .frame(width: 12, height: 12)
        case .future, .flat:
            Circle()
                // 中を抜いて見せる点なので、シートの面と同じ色でなければならない
                .fill(themeManager.currentTheme.elevatedSurface(for: colorScheme))
                .frame(width: 12, height: 12)
                .overlay(
                    Circle().strokeBorder(
                        state == .flat ? markColor.opacity(0.6) : themeManager.currentTheme.secondaryText.opacity(0.65),
                        lineWidth: 2.5
                    )
                )
        }
    }

    /// アイコンと点に使う色。旅行の色が白や黒のとき、シートの面と同じような色になって見えなかったので（4.4。ご報告から）、
    /// 面の色と比べて読める濃さまで寄せる。面の明暗はテーマによって違うので、実際の面の色で見る
    private var markColor: Color {
        ThemePreset.readableTintEitherWay(itemColor, on: themeManager.currentTheme.elevatedSurface(for: colorScheme))
    }

    private var itemColor: Color {
        switch item.type {
        case .dailyPlan: return themeManager.currentTheme.dailyPlanColor
        case .outingPlan: return themeManager.currentTheme.outingPlanColor
        case .anniversary: return themeManager.currentTheme.anniversaryPlanColor
        // 月の表の帯と同じ色（旅行ごとに選んだカードの色）
        case .travel: return item.relatedTravelPlan?.cardColor ?? themeManager.currentTheme.travelColor
        // カレンダーアプリと同じ色にして、どのカレンダーの予定か分かるようにする
        case .external: return item.externalEvent?.color.map { Color(cgColor: $0) } ?? themeManager.currentTheme.secondaryText
        }
    }

    private var iconName: String {
        switch item.type {
        case .dailyPlan: return PlanType.daily.icon
        case .outingPlan: return "figure.walk"
        case .anniversary: return "heart.fill"
        case .travel: return "airplane"
        case .external: return "calendar"
        }
    }

    private func formatTime(_ time: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.locale = AppLanguage.locale
        return formatter.string(from: time)
    }

    private func formatTimeOrDate(_ time: Date, type: CalendarItemType, hasTime: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale

        switch type {
        case .dailyPlan:
            // 日常プランは時刻を表示。時刻を入れていない（時間未定の）予定は、並べるために
            // その日の 0:00 を持っているだけなので「00:00」と出さない（3.5。前は「終日」）
            guard hasTime else { return String(localized: "時間未定") }
            formatter.dateFormat = "HH:mm"
        case .anniversary:
            // 記念日は時刻を持たない
            return String(localized: "終日")
        case .outingPlan, .travel:
            // おでかけプランと旅行プランは日付を表示
            formatter.dateFormat = AppLanguage.dateFormat("M月d日", template: "MMMd")
        case .external:
            // iPhone のカレンダーの予定。終日や前の日からの続きは「終日」
            guard hasTime else { return String(localized: "終日") }
            formatter.dateFormat = "HH:mm"
        }

        return formatter.string(from: time)
    }
}

#Preview {
    ZStack {
        Color.gray.opacity(0.2)
            .ignoresSafeArea()

        VStack {
            Spacer()

            BottomTimelineCard(
                selectedDate: Date(),
                timelineItems: [],
                isExpanded: .constant(false),
                onAddPlan: {}
            )
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - 予定を開く（4.4）

/// カレンダーの予定を押したときに開く先。下の一覧と、週・1日の時間割で同じものを使う。
/// Travory の予定は詳細の画面へ進み、iPhone のカレンダーの予定は iOS と同じ詳細を出す
struct CalendarItemLink<Label: View>: View {
    let item: CalendarTimelineItem
    @ViewBuilder let label: () -> Label

    @EnvironmentObject var plansViewModel: PlansViewModel
    @EnvironmentObject var travelViewModel: TravelPlanViewModel
    /// 押した iPhone のカレンダーの予定（詳細を出しているあいだだけ入る）
    @State private var externalEvent: EKEvent?

    private var externalEventBinding: Binding<Bool> {
        Binding(get: { externalEvent != nil }, set: { if !$0 { externalEvent = nil } })
    }

    var body: some View {
        if item.type == .external {
            Button {
                if let id = item.externalEvent?.eventIdentifier {
                    externalEvent = CalendarExportService.shared.event(identifier: id)
                }
            } label: {
                label()
            }
            .buttonStyle(PlainButtonStyle())
            .sheet(isPresented: externalEventBinding) {
                if let externalEvent {
                    ExternalEventDetailView(event: externalEvent) { self.externalEvent = nil }
                        .ignoresSafeArea()
                }
            }
        } else {
            NavigationLink(destination: destinationView) {
                label()
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    @ViewBuilder
    private var destinationView: some View {
        switch item.type {
        case .dailyPlan, .outingPlan, .anniversary:
            if let plan = item.relatedPlan {
                PlanDetailView(plan: plan)
                    .environmentObject(plansViewModel)
            } else {
                EmptyView()
            }
        case .travel:
            if let travelPlan = item.relatedTravelPlan {
                TravelPlanDetailView(plan: travelPlan)
                    .environmentObject(travelViewModel)
            } else {
                EmptyView()
            }
        case .external:
            EmptyView()
        }
    }
}
