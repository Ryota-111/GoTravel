import SwiftUI

// MARK: - 週・1日の時間割（4.4）
//
// 月の表では「何時から何時まで埋まっているか」「どこが空いているか」が分からない。
// 時刻の目盛りに予定を長さどおりに並べ、重なった予定は横に分けて出す。
// 日付だけの予定（旅行・おでかけ・記念日・終日の予定・祝日）は上の「終日」の段に帯で並べる。
// 空いているところを押すと、その時刻で予定を作り始める

struct CalendarScheduleView: View {
    /// 並べる日（週なら7日、1日なら1日）
    let days: [Date]
    /// 日ごとの予定（`days` と同じ並び）
    let itemsByDay: [[CalendarTimelineItem]]
    /// 日ごとの祝日の名前
    let holidays: [String?]
    let selectedDate: Date
    let calendar: Calendar
    /// 日曜を赤くするか（祝日を出しているときだけ）
    var marksSundays: Bool = true
    /// 週の見出しの日を押した（その日を1日で見る）
    var onSelectDay: (Date) -> Void = { _ in }
    /// 空いた時間を押した・なぞった（その始まりと終わりで予定を作る）
    var onAddAt: (Date, Date) -> Void = { _, _ in }
    /// 予定を動かした・長さを変えた（新しい始まりと終わり。終わりの無い予定を動かしたときは nil）
    var onMove: (CalendarTimelineItem, Date, Date?) -> Void = { _, _, _ in }
    /// 横にめくった（+1 で次、-1 で前）
    var onPage: (Int) -> Void = { _ in }

    @ObservedObject private var themeManager = ThemeManager.shared
    @ObservedObject private var tagManager = PlanTagManager.shared
    @Environment(\.colorScheme) private var colorScheme
    /// 長押ししてなぞっている時間（4.4）
    @State private var selection: TimeSelection?
    /// 指を置いた高さ。長押しが決まっても動かすまでは位置が届かないので、別に覚えておく
    @State private var touchBox = TouchBox()
    /// 長押しして動かしている予定（4.4）
    @State private var blockDrag: BlockDrag?

    final class TouchBox {
        var startY: CGFloat?
    }

    private var isWeek: Bool { days.count > 1 }
    private var hourHeight: CGFloat { isWeek ? 44 : 56 }
    private let gutter: CGFloat = 40
    private static let allDayLaneHeight: CGFloat = 20

    private var theme: ThemePreset { themeManager.currentTheme }
    private var textColor: Color { colorScheme == .dark ? theme.accent2 : theme.accent1 }

    var body: some View {
        VStack(spacing: 0) {
            if isWeek {
                weekHeader
                    .padding(.bottom, 6)
            }
            allDaySection
            Rectangle()
                .fill(textColor.opacity(0.12))
                .frame(height: 1)
            timeGrid
        }
        .contentShape(Rectangle())
        .sensoryFeedback(.selection, trigger: selection.map { selection -> Int in
            let range = selection.range(calendarStep: Self.selectionStep)
            return range.start * 10_000 + range.end
        })
        .sensoryFeedback(.impact(weight: .medium), trigger: selection != nil) { _, isOn in isOn }
        .sensoryFeedback(.impact(weight: .medium), trigger: blockDrag != nil) { _, isOn in isOn }
        .sensoryFeedback(.selection, trigger: blockDrag.map { $0.toDay * 1_000_000 + $0.start * 10_000 + $0.end })
        .simultaneousGesture(
            DragGesture(minimumDistance: 25)
                .onEnded { value in
                    // 時間をなぞっている・予定を動かしているあいだは、横にずれても週をめくらない
                    guard selection == nil, blockDrag == nil else { return }
                    let dx = value.translation.width, dy = value.translation.height
                    guard abs(dx) > 70, abs(dx) > abs(dy) * 1.8 else { return }
                    onPage(dx < 0 ? 1 : -1)
                }
        )
    }

    // MARK: - 週の見出し

    private var weekHeader: some View {
        HStack(spacing: 0) {
            // 高さを決めないと、縦いっぱいに広がって見出しが間延びする
            Color.clear.frame(width: gutter, height: 1)
            ForEach(days.indices, id: \.self) { index in
                let day = days[index]
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
                let isToday = calendar.isDateInToday(day)
                let isRed = holidays[index] != nil || (marksSundays && calendar.component(.weekday, from: day) == 1)
                Button {
                    onSelectDay(day)
                } label: {
                    VStack(spacing: 3) {
                        Text(Self.weekdayFormatter.string(from: day))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(isRed ? CalendarHolidayStyle.color(for: colorScheme) : textColor.opacity(0.75))
                        Text("\(calendar.component(.day, from: day))")
                            .font(.system(size: 16, weight: isSelected || isToday ? .bold : .medium))
                            .monospacedDigit()
                            .foregroundColor(isToday
                                             ? ThemePreset.readableText(on: theme.secondary)
                                             : (isRed ? CalendarHolidayStyle.color(for: colorScheme) : textColor))
                            .frame(width: 32, height: 32)
                            .background {
                                if isToday {
                                    Circle().fill(theme.secondary)
                                } else if isSelected {
                                    Circle().stroke(theme.secondary, lineWidth: 2)
                                }
                            }
                        // 週は1日の幅が狭く、終日の段に祝日を置くと長い名前が途中で切れて読めなかった。
                        // 日付の下に2行まで出し、入らなければ文字を小さくする（4.4）
                        if isWeek, holidays.contains(where: { $0 != nil }) {
                            let name = holidays[index] ?? " "
                            // 日本語は語の途中で折り返して「建国記念の／日」のようになるので、短い名前は1行のまま縮める。
                            // 語の区切りのある名前（英語など）と、とても長い名前は2行に折る
                            let wraps = name.contains(" ") || name.count > 8
                            Text(name)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(CalendarHolidayStyle.color(for: colorScheme))
                                .multilineTextAlignment(.center)
                                .lineLimit(wraps ? 2 : 1)
                                .minimumScaleFactor(wraps ? 0.6 : 0.7)
                                .frame(height: 22, alignment: .top)
                                .padding(.horizontal, 1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel([DateFormatter.japaneseDate.string(from: day), holidays[index]].compactMap { $0 }.joined(separator: " "))
                .accessibilityHint(String(localized: "押すと、この日を1日で見ます"))
            }
        }
    }

    private static var weekdayFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = "EEE"
        return formatter
    }

    // MARK: - 終日の段

    /// 日付だけの予定と祝日を、日をまたぐ帯にまとめる
    private var allDaySpans: [CalendarSpan] {
        var spans: [CalendarSpan] = []
        // 週の祝日は日付の下に出すので、帯にするのは1日のときだけ
        for (index, day) in days.enumerated() where !isWeek {
            if let holiday = holidays[index] {
                spans.append(CalendarSpan(id: "holiday:\(index)", title: holiday,
                                          color: CalendarHolidayStyle.color(for: colorScheme), start: day, end: day))
            }
        }
        var seen = Set<String>()
        for dayItems in itemsByDay {
            for item in dayItems where !item.hasTime && seen.insert(item.id).inserted {
                let range = Self.dateRange(of: item, within: days, itemsByDay: itemsByDay, calendar: calendar)
                spans.append(CalendarSpan(id: item.id, title: item.title, color: color(for: item),
                                          start: range.start, end: range.end, item: item))
            }
        }
        return spans
    }

    /// 帯の初日と最終日。旅行・おでかけ・iPhone の予定は本当の期間（見ている週の外へ続くことがある）、
    /// ほかは並べた日のうち出てくる日
    static func dateRange(of item: CalendarTimelineItem, within days: [Date], itemsByDay: [[CalendarTimelineItem]],
                          calendar: Calendar) -> (start: Date, end: Date) {
        if let travel = item.relatedTravelPlan { return (travel.startDate, travel.endDate) }
        if let plan = item.relatedPlan, plan.planType == .outing { return (plan.startDate, plan.endDate) }
        if let event = item.externalEvent {
            // 終日の予定の終わりは次の日の 0:00 ちょうどなので、少し戻して最終日にする
            return (event.start, max(event.start, event.end.addingTimeInterval(-1)))
        }
        let indices = itemsByDay.indices.filter { itemsByDay[$0].contains { $0.id == item.id } }
        let first = indices.first.map { days[$0] } ?? item.time
        let last = indices.last.map { days[$0] } ?? item.time
        return (first, last)
    }

    private var allDaySection: some View {
        let segments = CalendarBandLayout.segments(for: allDaySpans, days: days.map { Optional($0) }, calendar: calendar)
        let lanes = (segments.map(\.lane).max() ?? -1) + 1
        let shownLanes = min(lanes, 4)
        return HStack(alignment: .top, spacing: 0) {
            Text("終日")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(theme.secondaryText)
                .frame(width: gutter - 6, alignment: .trailing)
                .padding(.trailing, 6)
                .padding(.top, 3)
                .opacity(lanes > 0 ? 1 : 0.6)

            ScrollView(.vertical, showsIndicators: false) {
                GeometryReader { proxy in
                    let columnWidth = proxy.size.width / CGFloat(days.count)
                    ForEach(segments) { segment in
                        allDayChip(segment)
                            .frame(width: max(CGFloat(segment.endColumn - segment.startColumn + 1) * columnWidth - 3, 10),
                                   height: Self.allDayLaneHeight - 3)
                            .offset(x: CGFloat(segment.startColumn) * columnWidth + 1.5,
                                    y: CGFloat(segment.lane) * Self.allDayLaneHeight)
                    }
                }
                .frame(height: max(CGFloat(lanes), 1) * Self.allDayLaneHeight)
            }
            .frame(height: max(CGFloat(shownLanes), 1) * Self.allDayLaneHeight + (lanes > 4 ? Self.allDayLaneHeight / 2 : 0))
            .scrollDisabled(lanes <= 4)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func allDayChip(_ segment: CalendarBandSegment) -> some View {
        let span = segment.span
        let isHoliday = span.item == nil
        let shape = CalendarBandShape(radius: 5, roundsLeft: !segment.continuesLeft, roundsRight: !segment.continuesRight)
        let chip = HStack(spacing: 3) {
            if isHoliday {
                Image(systemName: "flag.fill").font(.system(size: 8, weight: .bold))
            }
            Text(span.title)
                .font(.system(size: isWeek ? 10 : 12, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundColor(isHoliday ? span.color : ThemePreset.readableTint(span.color, on: colorScheme == .dark ? .black : .white))
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(span.color.opacity(colorScheme == .dark ? 0.3 : 0.17)))
        .contentShape(shape)

        if let item = span.item {
            CalendarItemLink(item: item) { chip }
                .accessibilityLabel(span.title)
        } else {
            chip
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(span.title)
        }
    }

    // MARK: - 時刻の目盛り
    //
    // 予定の無い時間まで24時間ぶん並べると、予定を探して上下に何度もめくることになる。
    // 予定のある時間の前後2時間だけを出し、あいだの時間は細い切れ目にたたむ（4.4）

    /// 並べた日の時刻のある予定（日ごと）
    private var blocksByDay: [[TimedBlock]] {
        days.indices.map { Self.layout(itemsByDay[$0].filter(\.hasTime), on: days[$0], calendar: calendar) }
    }

    private var axis: TimeAxis {
        TimeAxis(ranges: TimeAxis.visibleRanges(for: blocksByDay.flatMap { $0 }.map { ($0.start, $0.realEnd) }),
                 hourHeight: hourHeight)
    }

    private var timeGrid: some View {
        let axis = axis
        let blocksByDay = blocksByDay
        return ScrollView(.vertical, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                hourLines(axis)
                HStack(spacing: 0) {
                    Color.clear.frame(width: gutter, height: 1)
                    ForEach(days.indices, id: \.self) { index in
                        dayColumn(index, blocks: blocksByDay[index], axis: axis)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(height: axis.height)
            .padding(.top, 10)
            // 下のタブに隠れないよう、最後の時刻のあとに空きを置く
            .padding(.bottom, 110)
        }
        // なぞっているあいだは上下に動かない
        .scrollDisabled(selection != nil || blockDrag != nil)
    }

    private func hourLines(_ axis: TimeAxis) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(axis.segments.indices, id: \.self) { index in
                let segment = axis.segments[index]
                ForEach(segment.startHour...segment.endHour, id: \.self) { hour in
                    HStack(spacing: 0) {
                        Text(hour == 0 || hour == 24 ? "" : hourLabel(hour))
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundColor(theme.secondaryText)
                            .frame(width: gutter - 6, alignment: .trailing)
                            .padding(.trailing, 6)
                        Rectangle()
                            .fill(textColor.opacity(0.09))
                            .frame(height: 1)
                    }
                    .frame(height: 12)
                    .offset(y: (axis.y(minutes: hour * 60) ?? 0) - 6)
                }
                // たたんだ時間の切れ目
                if index < axis.segments.count - 1 {
                    gapMark
                        .offset(y: segment.bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// たたんだ時間。点線を引き、目盛りの欄に「⋯」
    private var gapMark: some View {
        HStack(spacing: 0) {
            Image(systemName: "ellipsis")
                .font(.system(size: 9, weight: .bold))
                .rotationEffect(.degrees(90))
                .foregroundColor(theme.secondaryText.opacity(0.7))
                .frame(width: gutter - 6, alignment: .trailing)
                .padding(.trailing, 6)
            Line()
                .stroke(textColor.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(height: 1)
        }
        .frame(height: TimeAxis.gap)
        .background(textColor.opacity(0.04))
        .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("H:mm", template: "j")
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date)
    }

    // MARK: - 日の列

    private func dayColumn(_ index: Int, blocks: [TimedBlock], axis: TimeAxis) -> some View {
        let day = days[index]
        let isToday = calendar.isDateInToday(day)
        return GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                // 空いたところを押すと、その時刻（30分きざみ）から1時間の予定を作る。たたんだ切れ目では作らない。
                // 長押ししてそのまま上下になぞると、なぞった長さ（15分きざみ）で作る（4.4）
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .gesture(addGesture(index, axis: axis))
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in touchBox.startY = value.startLocation.y }
                    )

                Rectangle()
                    .fill(textColor.opacity(0.09))
                    .frame(width: 1)

                ForEach(blocks) { block in
                    let columnWidth = (width - 3) / CGFloat(block.columns)
                    let top = axis.y(minutes: block.start) ?? 0
                    let bottom = axis.y(minutes: block.end) ?? top + hourHeight / 2
                    let height = max(bottom - top - 2, 20)
                    Group {
                        if Self.isMovable(block.item) {
                            blockView(block, height: height)
                                // 押すと開くのはそのまま。長押しで動かすのは一緒に見る（優先にすると、押しても開かなくなった）
                                .simultaneousGesture(moveGesture(block, dayIndex: index, axis: axis,
                                                                 dayWidth: width, height: height))
                                .accessibilityActions { moveActions(block) }
                        } else {
                            blockView(block, height: height)
                        }
                    }
                    // 動かしている予定は、元の場所に薄く残す
                    .opacity(blockDrag?.itemID == block.id ? 0.3 : 1)
                    .frame(width: max(columnWidth - 2, 8))
                    .offset(x: 2 + CGFloat(block.column) * columnWidth, y: top + 1)
                }

                if let blockDrag, blockDrag.toDay == index {
                    movingBlockView(blockDrag, axis: axis, width: width)
                }

                if isToday, let y = axis.y(minutes: nowMinutes) {
                    nowLine(width: width, y: y)
                }

                if let selection, selection.dayIndex == index {
                    selectionView(selection, axis: axis, width: width)
                }
            }
        }
        .frame(height: axis.height)
    }

    // MARK: - 予定を動かす（4.4）
    //
    // 予定を長押しして、そのまま上下左右に動かすと時刻と日が変わる。下の端を長押しして上下に動かすと長さが変わる。
    // 動かせるのは時刻のある「予定」だけ。おでかけ・旅行は日をまたぐことがあり、iPhone の予定は Travory からは直さない

    static func isMovable(_ item: CalendarTimelineItem) -> Bool {
        item.type == .dailyPlan && item.hasTime && item.relatedPlan?.time != nil
    }

    /// 下の端のこの高さを長押ししたら、長さを変える
    private static let resizeZone: CGFloat = 14

    private func moveGesture(_ block: TimedBlock, dayIndex: Int, axis: TimeAxis, dayWidth: CGFloat, height: CGFloat) -> some Gesture {
        let hasEnd = block.item.relatedPlan?.endTime != nil
        let length = block.realEnd - block.start
        return LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                guard let drag else {
                    // 長押しが決まったところ。動かすまでは元の位置で持ち上げて見せる
                    if blockDrag == nil {
                        blockDrag = BlockDrag(itemID: block.id, mode: .move, fromDay: dayIndex, toDay: dayIndex,
                                              start: block.start, end: block.realEnd, hasEnd: hasEnd)
                    }
                    return
                }
                // どちらを動かすかは、指を置いた場所で決める（短い予定は長さを変えられない）
                let mode: BlockDrag.Mode = blockDrag?.mode == .resize || (blockDrag?.changed != true
                    && height >= 28 && drag.startLocation.y > height - Self.resizeZone) ? .resize : .move
                var next = BlockDrag(itemID: block.id, mode: mode, fromDay: dayIndex, toDay: dayIndex,
                                     start: block.start, end: block.realEnd, hasEnd: hasEnd)
                let step = Self.selectionStep
                switch mode {
                case .move:
                    let shift = Int((drag.translation.width / max(dayWidth, 1)).rounded())
                    next.toDay = max(0, min(days.count - 1, dayIndex + shift))
                    let top = (axis.y(minutes: block.start) ?? 0) + drag.translation.height
                    var start = Int((Double(axis.nearestMinutes(atY: top)) / Double(step)).rounded()) * step
                    start = max(0, min(start, 24 * 60 - max(length, step)))
                    next.start = start
                    next.end = start + length
                case .resize:
                    let bottom = (axis.y(minutes: block.realEnd) ?? axis.y(minutes: block.end) ?? 0) + drag.translation.height
                    var end = Int((Double(axis.nearestMinutes(atY: bottom)) / Double(step)).rounded()) * step
                    end = max(block.start + step, min(end, 24 * 60))
                    next.end = end
                    next.hasEnd = true
                }
                next.changed = next.toDay != dayIndex || next.start != block.start || next.end != block.realEnd
                    || (blockDrag?.changed ?? false)
                blockDrag = next
            }
            .onEnded { _ in
                defer { DispatchQueue.main.async { blockDrag = nil } }
                guard let blockDrag, blockDrag.itemID == block.id,
                      blockDrag.toDay != dayIndex || blockDrag.start != block.start || blockDrag.end != block.realEnd
                else { return }
                let day = calendar.startOfDay(for: days[blockDrag.toDay])
                let start = day.addingTimeInterval(TimeInterval(blockDrag.start * 60))
                let end = blockDrag.hasEnd ? day.addingTimeInterval(TimeInterval(blockDrag.end * 60)) : nil
                onMove(block.item, start, end)
            }
    }

    /// VoiceOver では、動かす代わりに操作の一覧から時刻と日をずらせる
    @ViewBuilder
    private func moveActions(_ block: TimedBlock) -> some View {
        let hasEnd = block.item.relatedPlan?.endTime != nil
        let shifts: [(String, Int, Int)] = [
            (String(localized: "1時間早くする"), 0, -60),
            (String(localized: "1時間遅くする"), 0, 60),
            (String(localized: "前の日へ移す"), -1, 0),
            (String(localized: "次の日へ移す"), 1, 0),
        ]
        ForEach(shifts, id: \.0) { shift in
            Button(shift.0) {
                let start = block.start + shift.2
                guard start >= 0, start + (block.realEnd - block.start) <= 24 * 60 else { return }
                let day = calendar.date(byAdding: .day, value: shift.1, to: calendar.startOfDay(for: block.day)) ?? block.day
                let startDate = day.addingTimeInterval(TimeInterval(start * 60))
                let endDate = hasEnd ? startDate.addingTimeInterval(TimeInterval((block.realEnd - block.start) * 60)) : nil
                onMove(block.item, startDate, endDate)
            }
        }
    }

    /// 動かしている予定。行き先の列に、新しい時刻で出す
    private func movingBlockView(_ drag: BlockDrag, axis: TimeAxis, width: CGFloat) -> some View {
        let item = blocksByDay[drag.fromDay].first { $0.id == drag.itemID }?.item
        let color = item.map { color(for: $0) } ?? theme.secondary
        let top = axis.nearestY(minutes: drag.start)
        let bottom = axis.nearestY(minutes: max(drag.end, drag.start + 30))
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return VStack(alignment: .leading, spacing: 1) {
            Text(item?.title ?? "")
                .font(.system(size: isWeek ? 10 : 13, weight: .semibold))
                .lineLimit(1)
            Text(Self.minutesText(drag.start) + "〜" + Self.minutesText(drag.end))
                .font(.system(size: isWeek ? 9 : 11, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundColor(blockText(color))
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .frame(width: max(width - 4, 8), height: max(bottom - top - 2, 20), alignment: .topLeading)
        .background(shape.fill(color.opacity(colorScheme == .dark ? 0.45 : 0.3)))
        .overlay(shape.stroke(blockText(color), lineWidth: 1.5))
        .overlay(alignment: .bottom) {
            // 長さを変えているときは、下の端に取っ手を出す
            if drag.mode == .resize {
                Capsule().fill(blockText(color)).frame(width: 22, height: 4).padding(.bottom, 3)
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
        .offset(x: 2, y: top + 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - なぞって作る（4.4）

    private static let selectionStep = 15

    private func addGesture(_ index: Int, axis: TimeAxis) -> some Gesture {
        let day = days[index]
        let longDrag = LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                // 動かさずに押したままのときは、置いた高さで1時間の枠を出す
                guard let startY = drag?.startLocation.y ?? touchBox.startY else { return }
                let anchor = axis.nearestMinutes(atY: startY)
                let current = axis.nearestMinutes(atY: drag?.location.y ?? startY)
                // 一度動かしたら、元の位置に戻しても「なぞった」ままにする
                let moved = (selection?.moved ?? false) || abs(drag?.translation.height ?? 0) > 6
                selection = TimeSelection(dayIndex: index, anchor: anchor, current: current, moved: moved)
            }
            .onEnded { _ in
                guard let selection, selection.dayIndex == index else { return }
                let range = selection.range(calendarStep: Self.selectionStep)
                let start = calendar.startOfDay(for: day)
                onAddAt(start.addingTimeInterval(TimeInterval(range.start * 60)),
                        start.addingTimeInterval(TimeInterval(range.end * 60)))
                // 横にめくるほうの終わりが先に来ても、なぞっていたことが分かるよう少し残す
                DispatchQueue.main.async { self.selection = nil }
            }
        let tap = SpatialTapGesture(coordinateSpace: .local)
            .onEnded { value in
                guard let minute = axis.minutes(atY: value.location.y) else { return }
                let minutes = max(0, min(minute / 30 * 30, 23 * 60 + 30))
                let start = calendar.startOfDay(for: day).addingTimeInterval(TimeInterval(minutes * 60))
                onAddAt(start, start.addingTimeInterval(3600))
            }
        return longDrag.exclusively(before: tap)
    }

    /// なぞっている時間の枠と、始まり〜終わりの時刻
    private func selectionView(_ selection: TimeSelection, axis: TimeAxis, width: CGFloat) -> some View {
        let range = selection.range(calendarStep: Self.selectionStep)
        let top = axis.y(minutes: range.start) ?? 0
        let bottom = axis.y(minutes: range.end) ?? axis.height
        let color = theme.secondary
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return VStack(alignment: .leading, spacing: 1) {
            Text(Self.minutesText(range.start) + "〜" + Self.minutesText(range.end))
                .font(.system(size: isWeek ? 10 : 13, weight: .bold))
                .monospacedDigit()
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if !isWeek {
                Text(Self.durationText(range.end - range.start))
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.8)
            }
        }
        .foregroundColor(ThemePreset.readableTint(color, on: colorScheme == .dark ? .black : .white))
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .frame(width: max(width - 4, 8), height: max(bottom - top - 2, 18), alignment: .topLeading)
        .background(shape.fill(color.opacity(colorScheme == .dark ? 0.34 : 0.22)))
        .overlay(shape.stroke(color, lineWidth: 1.5))
        .offset(x: 2, y: top + 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func minutesText(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    private static func durationText(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return String(localized: "\(rest)分") }
        if rest == 0 { return String(localized: "\(hours)時間") }
        return String(localized: "\(hours)時間\(rest)分")
    }

    private var nowMinutes: Int {
        let parts = calendar.dateComponents([.hour, .minute], from: Date())
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func nowLine(width: CGFloat, y: CGFloat) -> some View {
        let color = theme.secondary
        return HStack(spacing: 0) {
            Circle().fill(color).frame(width: 7, height: 7)
            Rectangle().fill(color).frame(height: 1.5)
        }
        .frame(width: width + 3)
        .offset(x: -3.5, y: y - 3.5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func blockView(_ block: TimedBlock, height: CGFloat) -> some View {
        let item = block.item
        let color = color(for: item)
        let isPast = blockEndDate(block) < Date()
        let isCompleted = item.relatedPlan?.isCompleted == true
        return CalendarItemLink(item: item) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: isWeek ? 10 : 13, weight: .semibold))
                    .strikethrough(isCompleted)
                    .lineLimit(height > 40 ? 3 : 1)
                if height >= 30 {
                    Text(timeText(block))
                        .font(.system(size: isWeek ? 9 : 11))
                        .monospacedDigit()
                        .opacity(0.8)
                        .lineLimit(1)
                }
            }
            .foregroundColor(blockText(color))
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(height: height)
            .background(blockBackground(color))
            .opacity(isPast || isCompleted ? 0.55 : 1)
        }
        .accessibilityLabel("\(timeText(block))、\(item.title)")
    }

    /// 予定の箱は、タグの色を淡く敷き、文字もその色にする
    private func blockText(_ color: Color) -> Color {
        ThemePreset.readableTint(color, on: colorScheme == .dark ? .black : .white)
    }

    private func blockBackground(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(color.opacity(colorScheme == .dark ? 0.3 : 0.17))
    }

    private func blockEndDate(_ block: TimedBlock) -> Date {
        calendar.startOfDay(for: block.day).addingTimeInterval(TimeInterval(block.realEnd * 60))
    }

    private func timeText(_ block: TimedBlock) -> String {
        func text(_ minutes: Int) -> String {
            String(format: "%d:%02d", minutes / 60, minutes % 60)
        }
        // 週は列が細いので、始まりだけ
        return isWeek ? text(block.start) : "\(text(block.start))–\(text(block.realEnd))"
    }

    /// 予定の色。タグがあればタグの色（月の表・下の一覧と同じ）
    private func color(for item: CalendarTimelineItem) -> Color {
        switch item.type {
        case .travel: return item.relatedTravelPlan?.cardColor ?? theme.travelColor
        case .external: return item.externalEvent?.color.map { Color(cgColor: $0) } ?? theme.secondaryText
        case .dailyPlan, .outingPlan, .anniversary:
            guard let plan = item.relatedPlan else { return theme.secondaryText }
            return tagManager.tags(for: plan.tagIDs).first?.color ?? plan.planType.color(theme)
        }
    }

    // MARK: - 重なった予定を横に分ける

    struct TimedBlock: Identifiable {
        let item: CalendarTimelineItem
        let day: Date
        /// その日の 0:00 からの分。`end` は見た目の終わり（短い予定も読める長さにする）
        let start: Int
        let end: Int
        let realEnd: Int
        var column: Int
        var columns: Int

        var id: String { item.id }
    }

    /// 時刻のある予定を、重なりごとに列へ分ける。重なりのまとまりの中で、空いた一番左の列に入れる
    static func layout(_ items: [CalendarTimelineItem], on day: Date, calendar: Calendar) -> [TimedBlock] {
        func minutes(_ date: Date) -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        let ranges: [(item: CalendarTimelineItem, start: Int, end: Int)] = items.map { item in
            let start = minutes(item.time)
            var end = start + 60
            if let event = item.externalEvent {
                end = calendar.isDate(event.end, inSameDayAs: day) ? minutes(event.end) : 24 * 60
            } else if let endTime = item.relatedPlan?.endTime {
                end = minutes(endTime)
            }
            if end <= start { end = min(start + 60, 24 * 60) }
            return (item, start, end)
        }
        .sorted { $0.start != $1.start ? $0.start < $1.start : $0.end > $1.end }

        var blocks: [TimedBlock] = []
        var clusterStart = 0
        var clusterEnd = -1
        var columnEnds: [Int] = []

        func closeCluster() {
            for index in clusterStart..<blocks.count { blocks[index].columns = max(columnEnds.count, 1) }
            clusterStart = blocks.count
            columnEnds = []
        }

        for range in ranges {
            let visualEnd = min(max(range.end, range.start + 30), 24 * 60)
            if range.start >= clusterEnd, !blocks.isEmpty, clusterStart < blocks.count {
                closeCluster()
            }
            var column = columnEnds.firstIndex { $0 <= range.start } ?? columnEnds.count
            if column == columnEnds.count { columnEnds.append(visualEnd) } else { columnEnds[column] = visualEnd }
            column = min(column, columnEnds.count - 1)
            blocks.append(TimedBlock(item: range.item, day: day, start: range.start, end: visualEnd,
                                     realEnd: range.end, column: column, columns: 1))
            clusterEnd = blocks.count - clusterStart == 1 ? visualEnd : max(clusterEnd, visualEnd)
        }
        if clusterStart < blocks.count { closeCluster() }
        return blocks
    }
}

// MARK: - たたんだ時刻の目盛り（4.4）

/// 出す時間（まとまりごと）と、分から高さへの置き換え。あいだのたたんだ時間は `gap` の高さの切れ目になる
/// 時間割で長押しして動かしている予定（4.4）
struct BlockDrag: Equatable {
    enum Mode { case move, resize }
    var itemID: String
    var mode: Mode
    var fromDay: Int
    var toDay: Int
    /// その日の 0:00 からの分
    var start: Int
    var end: Int
    /// 終わりの時刻を持たせるか（持っていない予定を動かすだけなら持たせない。長さを変えたら持たせる）
    var hasEnd: Bool
    /// 一度でも元の場所から動いたか
    var changed = false
}

/// 時間割で長押ししてなぞっている時間（4.4）
struct TimeSelection: Equatable {
    var dayIndex: Int
    /// 押したところ（その日の 0:00 からの分）
    var anchor: Int
    /// 今指があるところ
    var current: Int
    /// 上下に動かしたか。動かさずに離したときは、押した時刻から1時間にする
    var moved: Bool

    /// 作る時間。押したところと今のところを `step` 分きざみに広げ、0:00〜24:00 に収める
    func range(calendarStep step: Int) -> (start: Int, end: Int) {
        let day = 24 * 60
        guard moved else {
            let start = min(anchor / step * step, day - step)
            return (start, min(start + 60, day))
        }
        let low = min(anchor, current), high = max(anchor, current)
        var start = low / step * step
        var end = Int((Double(high) / Double(step)).rounded(.up)) * step
        if end - start < step { end = start + step }
        end = min(end, day)
        start = min(start, end - step)
        return (max(start, 0), end)
    }
}

struct TimeAxis {
    struct Segment: Equatable {
        let startHour: Int
        let endHour: Int
        let top: CGFloat
        let bottom: CGFloat
    }

    static let gap: CGFloat = 18
    /// 予定の前後に出す時間
    static let padding = 2
    /// 時刻のある予定が無いときに出す時間
    static let emptyRange = (9, 18)

    let segments: [Segment]
    let hourHeight: CGFloat

    var height: CGFloat { segments.last?.bottom ?? 0 }

    init(ranges: [(Int, Int)], hourHeight: CGFloat) {
        self.hourHeight = hourHeight
        var top: CGFloat = 0
        var segments: [Segment] = []
        for (index, range) in ranges.enumerated() {
            if index > 0 { top += Self.gap }
            let bottom = top + CGFloat(range.1 - range.0) * hourHeight
            segments.append(Segment(startHour: range.0, endHour: range.1, top: top, bottom: bottom))
            top = bottom
        }
        self.segments = segments
    }

    /// 予定（その日の 0:00 からの分。始まりと終わり）から、出す時間のまとまりを作る。
    /// 前後2時間を足し、重なる・接するまとまりはつなげる
    static func visibleRanges(for events: [(Int, Int)]) -> [(Int, Int)] {
        guard !events.isEmpty else { return [emptyRange] }
        let raw = events.map { event -> (Int, Int) in
            let startHour = event.0 / 60
            let endHour = Int((Double(max(event.1, event.0 + 1)) / 60).rounded(.up))
            return (max(startHour - padding, 0), min(endHour + padding, 24))
        }
        .sorted { $0.0 < $1.0 }
        var merged: [(Int, Int)] = []
        for range in raw {
            if let last = merged.last, range.0 <= last.1 {
                merged[merged.count - 1].1 = max(last.1, range.1)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// その時刻の高さ。たたんだ時間なら nil
    func y(minutes: Int) -> CGFloat? {
        for segment in segments where minutes >= segment.startHour * 60 && minutes <= segment.endHour * 60 {
            return segment.top + CGFloat(minutes - segment.startHour * 60) / 60 * hourHeight
        }
        return nil
    }

    /// その時刻の高さ。たたんだ時間なら、近いほうの出している時間の端
    func nearestY(minutes: Int) -> CGFloat {
        if let y = y(minutes: minutes) { return y }
        guard let first = segments.first, let last = segments.last else { return 0 }
        if minutes < first.startHour * 60 { return first.top }
        for (index, segment) in segments.enumerated() where index + 1 < segments.count {
            let next = segments[index + 1]
            if minutes > segment.endHour * 60 && minutes < next.startHour * 60 {
                return minutes - segment.endHour * 60 < next.startHour * 60 - minutes ? segment.bottom : next.top
            }
        }
        return last.bottom
    }

    /// 高さから時刻（分）。たたんだ切れ目や上下の外は、いちばん近い出している時刻にする（なぞるとき用）
    func nearestMinutes(atY y: CGFloat) -> Int {
        guard let first = segments.first, let last = segments.last else { return 0 }
        if y <= first.top { return first.startHour * 60 }
        for (index, segment) in segments.enumerated() {
            if y < segment.bottom {
                return segment.startHour * 60 + Int((y - segment.top) / hourHeight * 60)
            }
            // 切れ目の中なら、近いほうの端へ
            if index + 1 < segments.count {
                let next = segments[index + 1]
                if y < next.top {
                    return y - segment.bottom < next.top - y ? segment.endHour * 60 : next.startHour * 60
                }
            }
        }
        return last.endHour * 60
    }

    /// 高さから時刻（分）。たたんだ切れ目なら nil
    func minutes(atY y: CGFloat) -> Int? {
        for segment in segments where y >= segment.top && y < segment.bottom {
            return segment.startHour * 60 + Int((y - segment.top) / hourHeight * 60)
        }
        return nil
    }
}
