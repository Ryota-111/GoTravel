import Foundation
import SwiftUI
import WeatherKit
import MapKit
import CoreLocation
import UIKit

// 旅行計画の詳細のうち、写真の下のタブと、その中身（4.4.1 で `TravelPlanDetailView.swift` から分けた。中身は同じ）
extension TravelPlanDetailView {

    // MARK: - タブ

    /// 貼り付く帯の背景。中身が透けないよう不透明にする
    var tabBarBackground: some View {
        (colorScheme == .dark
         ? themeManager.currentTheme.backgroundDark
         : themeManager.currentTheme.backgroundLight)
    }

    /// 横にはっきり振ったときだけタブを移す。
    ///
    /// 指を離した時点（onEnded）で判定していたが、ScrollView が縦スクロールを
    /// 引き受けるとこのジェスチャは取り消され、onEnded 自体が呼ばれない。
    /// そのため反応しないことが多かった。
    /// ドラッグの途中で条件を満たした時点で切り替える。
    var tabSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                // 貼り付いた帯の中で始めたドラッグは、地図の操作か
                // Day タブの横スクロール。タブは動かさない
                guard !pinnedHeaderFrame.contains(value.startLocation) else { return }
                // 天気や Day タブ、メンバーの切り替えなど、横にスクロールする部品の上でも動かさない。
                // 以前は日数の多い旅行で天気を横に送ると、地図タブへ移ってしまっていた
                guard !swipeExclusionZones.contains(value.startLocation) else { return }

                let dx = value.translation.width
                let dy = value.translation.height

                // 指を置き直した直後は解除する。
                // 取り消されると onEnded が来ないので、ここでも戻しておく
                if abs(dx) < 14 && abs(dy) < 14 {
                    hasSwitchedTabInDrag = false
                    return
                }

                guard !hasSwitchedTabInDrag else { return }
                guard abs(dx) > 70, abs(dx) > abs(dy) * 2.0 else { return }

                hasSwitchedTabInDrag = true
                moveTab(forward: dx < 0)
            }
            .onEnded { _ in hasSwitchedTabInDrag = false }
    }

    /// 横にスクロールする部品を、タブ切り替えのスワイプの対象から外す。
    /// 位置は縦のスクロールでも変わるので、見えている間は追いかけて覚えておく
    func excludedFromTabSwipe<Content: View>(_ id: String,
                                                     @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                swipeExclusionZones.frames[id] = frame
            }
            .onDisappear {
                swipeExclusionZones.frames[id] = nil
            }
    }

    /// 隣のタブへ移る。端では止まる（一周させると今どこにいるか分からなくなる）
    func moveTab(forward: Bool) {
        let tabs = DetailTab.allCases
        guard let index = tabs.firstIndex(of: selectedTab) else { return }
        let next = forward ? index + 1 : index - 1
        guard tabs.indices.contains(next) else { return }

        withAnimation(.easeInOut(duration: 0.2)) {
            selectedTab = tabs[next]
        }
    }

    var detailTabBar: some View {
        HStack(spacing: 0) {
            // 写真が隠れているあいだだけ出す。写真が見えているときは
            // 写真の左上にあるので、ここには要らない
            if isChromeCompact {
                Button(action: { presentationMode.wrappedValue.dismiss() }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(accentColor)
                        .frame(width: 40, height: 44)
                }
                .accessibilityLabel(Text("戻る"))
            }

            excludedFromTabSwipe("tabButtons") {
                tabButtons
            }
        }
        .frame(height: Self.tabBarHeight)
        .background(tabBarBackground)
        .shadow(color: themeManager.currentTheme.effectiveShadow, radius: 4, y: 2)
    }

    var tabButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(DetailTab.allCases) { tab in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { selectedTab = tab }
                    } label: {
                        VStack(spacing: 6) {
                            Text(tab.rawValue.localizedForDisplay)
                                .scaledFont(15, weight: selectedTab == tab ? .bold : .regular)
                                .foregroundColor(selectedTab == tab ? scheduleAccentColor : themeManager.currentTheme.secondaryText)

                            // 選択中の下線。幅を文字に合わせるため VStack の中に置く
                            Rectangle()
                                .fill(selectedTab == tab ? scheduleAccentColor : Color.clear)
                                .frame(height: 2)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - 各タブの中身

    func scheduleTab(plan: TravelPlan) -> some View {
        VStack(spacing: 0) {
            planWeatherSection
            sectionSeparator
            dayScheduleSection(plan: plan)
            experienceRow
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 30)
    }

    /// 地図と行程表を上下に並べる。
    /// 地図だけだと「どの時間の場所か」が分からず、行程表だけだと位置関係が
    /// 分からない。並べると、片方を選ぶともう片方が追従する
    /// Day の切り替え。行程表タブと地図タブの両方で使う
    func dayTabs(plan: TravelPlan) -> some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(1...tripDuration, id: \.self) { day in
                        let isSelected = selectedDay == day
                        let itemCount = plan.daySchedules.first(where: { $0.dayNumber == day })?.scheduleItems.count ?? 0
                        let dayDate = plan.date(forDay: day)

                        Button(action: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                selectedDay = day
                            }
                        }) {
                            VStack(spacing: 4) {
                                Text("Day \(day)")
                                    .scaledFont(13, weight: .bold)
                                    .foregroundColor(isSelected ? .white : accentColor)

                                Text(formatDate(dayDate))
                                    .scaledFont(10)
                                    .foregroundColor(isSelected ? .white.opacity(0.8) : themeManager.currentTheme.secondaryText)

                                // 0件のときに行ごと消すと、その日のタブだけ低くなって
                                // 帯がでこぼこになる。予定が無いことも情報なので出す
                                Text("\(itemCount)件")
                                    .scaledFont(10, weight: .medium)
                                    .monospacedDigit()
                                    .foregroundColor(dayTabCountColor(itemCount: itemCount, isSelected: isSelected))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .fill(isSelected ? scheduleAccentColor : (colorScheme == .dark ? themeManager.currentTheme.secondaryBackgroundDark : themeManager.currentTheme.secondaryBackgroundLight))
                                    .shadow(color: isSelected ? scheduleAccentColor.opacity(0.3) : themeManager.currentTheme.shadow, radius: isSelected ? 6 : 3, x: 0, y: 2)
                            )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.vertical, 4)
            }
    }

    /// 予定が無い日の件数は弱める。出しはするが、目を引く必要はない
    func dayTabCountColor(itemCount: Int, isSelected: Bool) -> Color {
        if isSelected {
            return .white.opacity(itemCount > 0 ? 0.8 : 0.5)
        }
        return itemCount > 0
            ? scheduleAccentColor
            : themeManager.currentTheme.secondaryText.opacity(0.5)
    }

    /// タブバーと一緒に貼り付ける部分。地図と Day の切り替えを常に見せる
    func mapPinnedHeader(plan: TravelPlan) -> some View {
        VStack(spacing: 0) {
            TravelPlanMapView(
                plan: plan,
                initialDay: selectedDay,
                isEmbedded: true,
                isSplitMode: true,
                linkedDay: $selectedDay,
                linkedItemID: $focusedItemID,
                linkedWishID: $focusedWishID,
                memberFilter: memberFilter,
                participantLabels: mapParticipantLabels(plan: plan)
            )
            .frame(height: 274)
            // 貼り付けている地図は狭いので、じっくり見たいときは全画面へ。
            // 右上は「全体を表示」が使っているので左上に置く。
            // 丸いアイコンだけでは気付かれず「地図だけ大きく見たい」とご要望をいただいたので、文字を添える（3.2）
            .overlay(alignment: .topLeading) {
                Button(action: { showScheduleMap = true }) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .semibold))
                        Text("大きく見る")
                            .scaledFont(12, weight: .semibold)
                    }
                    .foregroundColor(accentColor)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .padding(12)
                .accessibilityLabel(Text("地図を全画面で見る"))
            }

            compactDayTabs(plan: plan)
                .padding(.vertical, 8)
        }
        .background(tabBarBackground)
        .shadow(color: themeManager.currentTheme.effectiveShadow, radius: 4, y: 2)
        // 帯ぜんぶの位置と大きさを覚えておく。2つのことに使う。
        // ・地図の操作と Day タブの横スクロールを、タブ切り替えの対象から外す
        // ・ピンを押して予定へ送るとき、この帯の下に出す
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            pinnedHeaderFrame = frame
        }
    }

    /// 地図タブの中身。地図と Day タブは貼り付く側にあるので、ここは予定だけ
    func mapTab(plan: TravelPlan) -> some View {
        VStack(spacing: 0) {
            // 日程タブと同じ切り替え。上の地図と下の行程表の両方がこれに従う
            excludedFromTabSwipe("memberFilter-\(selectedTab.rawValue)") {
                memberFilterBar(plan: plan)
            }
                .padding(.horizontal, 16)
                .padding(.top, 12)

            mapTabItinerary(plan: plan)

            // 行きたい場所（3.1）。予定の下に置き、押すと上の地図をその場所へ寄せる
            WishPlacesSection(plan: plan, focusedWishID: $focusedWishID) { wish in
                wishToSchedule = wish
            }
            .environmentObject(viewModel)
            .environmentObject(authVM)
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }

    /// 予定ID → 参加する人の名前（全員のものでない予定だけ）。地図のピンに添える
    func mapParticipantLabels(plan: TravelPlan) -> [String: String] {
        var labels: [String: String] = [:]
        for item in plan.daySchedules.flatMap(\.scheduleItems) {
            if let label = participantLabel(item, plan: plan) {
                labels[item.id] = label
            }
        }
        return labels
    }

    func mapTabItinerary(plan: TravelPlan) -> some View {
        Group {
            let dayItems = plan.daySchedules.first(where: { $0.dayNumber == selectedDay })?.scheduleItems ?? []
            let visibleItems = dayItems.filter { SharedMembers.includes($0, member: memberFilter) }
            if let daySchedule = plan.daySchedules.first(where: { $0.dayNumber == selectedDay }),
               !visibleItems.isEmpty {
                let sortedItems = sortedScheduleItems(visibleItems)
                let nowIndex = nextItemIndex(in: sortedItems, dayDate: daySchedule.date)
                VStack(spacing: 0) {
                    ForEach(Array(sortedItems.enumerated()), id: \.element.id) { index, item in
                        let next = sortedItems.indices.contains(index + 1) ? sortedItems[index + 1] : nil
                        timelineItemView(
                            item: item,
                            isLast: next == nil,
                            plan: plan,
                            state: rowState(index: index, nowIndex: nowIndex)
                        )
                            // 地図タブの行程表には間の行を挟まないので、予定の行の中で区間の真ん中に置く（3.2）
                            .transportBadge(
                                mode: next == nil ? nil : item.timelineTransportMode,
                                duration: transportDuration(from: item, to: next),
                                tint: scheduleAccentColor,
                                isPast: rowState(index: index, nowIndex: nowIndex) == .past,
                                leading: 4,
                                removable: !item.hasFixedTimelineTransport,
                                onSelectLine: plainLineAction(after: item, in: plan)
                            ) { mode in
                                setTransport(mode, after: item, in: plan)
                            }
                            .id(item.id)
                            .background(
                                RoundedRectangle(cornerRadius: AppRadius.medium)
                                    .fill(focusedItemID == item.id
                                          ? scheduleAccentColor.opacity(0.10)
                                          : Color.clear)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                // 上の地図をこの場所へ寄せる
                                focusedItemID = item.id
                            }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 30)
            } else {
                emptyScheduleMessage(plan: plan)
                    .padding(16)
            }
        }
    }

    /// 地図タブ用の細い Day 切り替え。
    /// 行程表タブのカード型は高さがあり、狭い下半分では場所を取りすぎる
    func compactDayTabs(plan: TravelPlan) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(1...tripDuration, id: \.self) { day in
                    let isSelected = selectedDay == day
                    let dayDate = plan.date(forDay: day)

                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            selectedDay = day
                            focusedItemID = nil
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Day \(day)")
                                .scaledFont(13, weight: .bold)
                            Text(formatDate(dayDate))
                                .scaledFont(11)
                                .opacity(0.8)
                        }
                        .foregroundColor(isSelected ? .white : accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule().fill(isSelected
                                           ? scheduleAccentColor
                                           : (colorScheme == .dark
                                              ? themeManager.currentTheme.secondaryBackgroundDark
                                              : themeManager.currentTheme.secondaryBackgroundLight))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    /// リストの種類の切り替え。nil はメモ帳
    var listSelection: Binding<PackingItem.Kind?> {
        Binding(
            get: { showsTripMemo ? nil : selectedListKind },
            set: { kind in
                if let kind {
                    selectedListKind = kind
                    showsTripMemo = false
                } else {
                    showsTripMemo = true
                }
            }
        )
    }

    func packingTab(plan: TravelPlan) -> some View {
        VStack(spacing: 14) {
            // 持ち物・お土産・やりたいことは、どれも「名前とチェック」で形が同じ。
            // 上のタブを3つ増やすと窮屈になるので、ここで切り替える
            // メモ帳もここに並べる（「リストに加えて自由な文章を残したい」というご要望から）
            Picker("リストの種類", selection: listSelection) {
                ForEach(PackingItem.Kind.allCases) { kind in
                    Text(kind.title).tag(Optional(kind))
                }
                Text("メモ").tag(PackingItem.Kind?.none)
            }
            .pickerStyle(.segmented)

            if showsTripMemo {
                TripMemoView(plan: plan)
                    .environmentObject(viewModel)
                    .environmentObject(authVM)
            } else {
                PackingListView(plan: plan, kind: selectedListKind)
                    .environmentObject(viewModel)
                    .environmentObject(authVM)
            }
        }
        .padding(16)
        .padding(.bottom, 30)
    }

    func reservationTab(plan: TravelPlan) -> some View {
        ReservationListView(plan: plan, isEmbedded: true)
            .environmentObject(viewModel)
            .environmentObject(authVM)
            .padding(16)
            .padding(.bottom, 30)
    }

    func budgetTab(plan: TravelPlan) -> some View {
        BudgetSummaryView(plan: plan, isEmbedded: true)
            .environmentObject(viewModel)
            .environmentObject(authVM)
    }

    /// 行程を組んだ流れで体験を探せるよう、予定の下に置く
    @ViewBuilder
    var experienceRow: some View {
        if AffiliateLink.isAsoviewAvailable {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    if asoviewURL != nil {
                        showExperienceWeb = true
                    } else {
                        showExperienceSearch = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16))
                            .foregroundColor(scheduleAccentColor)

                        Text(asoviewAreaName.map { String(localized: "\($0)の遊び・体験を探す") } ?? String(localized: "遊び・体験を探す"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(accentColor)

                        Spacer(minLength: 0)

                        Image(systemName: "arrow.up.forward.square")
                            .font(.caption)
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.large)
                            .fill(colorScheme == .dark
                                  ? themeManager.currentTheme.secondaryBackgroundDark
                                  : themeManager.currentTheme.secondaryBackgroundLight)
                    )
                }
                .buttonStyle(.plain)

                Text("※ プロモーションを含みます")
                    .scaledFont(10)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            .padding(.top, 20)
        }
    }

    /// セクションの区切り。両端が消えるので線が主張しすぎない
    /// （保存した場所の詳細と同じ意匠に揃えている）
    var sectionSeparator: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [Color.clear, accentColor.opacity(0.25), Color.clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1)
            .padding(.vertical, 10)
    }

    /// 天気。以前は見出し・大きな円アイコン・縦積みの出典で約150pt使っていたが、
    /// 出ている情報は「天気と最高気温」だけだった。
    /// 1行に畳んで、代わりに最低気温と降水確率も出している。
    var planWeatherSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            weatherBody
            // WeatherKit は出典の表示が必須。横1行に収める
            weatherAttributionLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .opacity(animateContent ? 1 : 0)
        .offset(y: animateContent ? 0 : 10)
        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.1), value: animateContent)
    }

    @ViewBuilder
    var weatherBody: some View {
        if let plan = currentPlan {
            if plan.latitude == nil || plan.longitude == nil {
                if isResolvingDestination {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("目的地の位置を確認しています…")
                            .font(.caption)
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                } else {
                    // 「その場所に天気が無い」のではなく「位置が分からない」。
                    // 以前は天気が無い場所と同じ文言で、利用者には直しようが無かった
                    Button { showBasicInfoEditor = true } label: {
                        weatherNote(String(localized: "目的地「\(plan.destination)」の位置が分からないため、天気を表示できません。タップして目的地を入れ直してください"),
                                    icon: "mappin.slash")
                    }
                    .buttonStyle(.plain)
                }
            } else if isLoadingPlanWeather {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("天気を確認しています…")
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
            } else if let note = planWeatherNote {
                // 押すと取り直す（覚えた予報は使わない）。「天気が出ない」というご報告から（3.8）
                Button { fetchPlanWeather(ignoringCache: true) } label: {
                    weatherNote(note.text, icon: note.icon)
                }
                .buttonStyle(.plain)
            } else if plan.dayCount == 1, let weather = weather(forDay: plan.startDate) {
                // 1日だけの旅行に「1日目」と付けても意味がないので、今までどおり1行で出す
                weatherSummary(weather)
            } else if hasWeatherForAnyDay(of: plan) {
                tripWeatherRow(plan: plan)
            } else if !planWeatherDays.isEmpty {
                // 予報は届いたのに、旅行のどの日とも合わなかった。3.7 までは何も出ずに空いていた（3.8）。
                // 予報が届く前（開いた直後）はここに来ない（何も出さない）
                if WeatherService.isWithinForecast(plan.startDate) {
                    Button { fetchPlanWeather(ignoringCache: true) } label: {
                        weatherNote(String(localized: "天気を取得できませんでした。タップすると取り直します"), icon: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                } else {
                    weatherNote(Self.notYetAvailableText, icon: "calendar")
                }
            }
        }
    }

    /// 日程ぶんの天気を横に並べる。
    ///
    /// 開始日1日ぶんしか出していなかったため、旅行中は何日目にいても
    /// 初日の予報を見せられていた（しかも過去日なので取得に失敗していた）
    func tripWeatherRow(plan: TravelPlan) -> some View {
        excludedFromTabSwipe("weather") {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(1...plan.dayCount, id: \.self) { dayNumber in
                    let date = plan.date(forDay: dayNumber)
                    if let weather = weather(forDay: date) {
                        weatherDayCell(dayNumber: dayNumber, date: date, weather: weather)
                    }
                }
            }
        }
        }
    }

    /// 旅行のどれかの日に、予報があるか
    func hasWeatherForAnyDay(of plan: TravelPlan) -> Bool {
        !planWeatherDays.isEmpty && (1...max(plan.dayCount, 1)).contains { weather(forDay: plan.date(forDay: $0)) != nil }
    }

    /// その日の予報。取れていない日は nil（10日より先など）。
    ///
    /// 予報の日付は**目的地の暦**で読む（予報の1日は目的地の 0:00 から始まるため）。
    /// 日本の暦で読むと、日本より東（ニュージーランドなど）では1日ずれる
    func weather(forDay date: Date) -> WeatherService.DayWeather? {
        let tripDay = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let destination = ScheduleClock.calendar(in: destinationTimeZone ?? .current)
        return planWeatherDays.first {
            destination.dateComponents([.year, .month, .day], from: $0.date) == tripDay
        }
    }

    func weatherDayCell(dayNumber: Int, date: Date, weather: WeatherService.DayWeather) -> some View {
        let isToday = Calendar.current.isDateInToday(date)

        // 日付と気温・降水をそれぞれ1行にまとめて、3行に畳んでいる。
        // 5行（日番号・日付・アイコン・気温・降水）だと縦を取りすぎる
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text("\(dayNumber)日目")
                    .scaledFont(11, weight: .bold)
                    .foregroundColor(isToday ? scheduleAccentColor : themeManager.currentTheme.secondaryText)

                Text(DateFormatter.japaneseMonthDayCompact.string(from: date))
                    .scaledFont(10)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }

            Image(systemName: weather.symbolName)
                .resizable()
                .scaledToFit()
                .foregroundColor(scheduleAccentColor)
                .frame(width: 26, height: 20)

            HStack(spacing: 4) {
                Text("\(Int(weather.highTemperature))°")
                    .scaledFont(14, weight: .bold)
                    .foregroundColor(accentColor)
                Text("\(Int(weather.lowTemperature))°")
                    .scaledFont(11)
                    .foregroundColor(themeManager.currentTheme.secondaryText)

                HStack(spacing: 1) {
                    Image(systemName: "umbrella.fill")
                        .font(.system(size: 8))
                    Text(weather.precipitationText)
                        .scaledFont(10)
                }
                .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            // 気温と降水を1行に詰めたので、セルの最小幅より広くなる日がある。
            // 理想幅を確保しないと、末尾の降水確率が「…」に潰れる
            .fixedSize(horizontal: true, vertical: false)
        }
        .frame(minWidth: 76)
        .padding(.vertical, 6)
        .padding(.horizontal, 7)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                // 今日の1枚だけ薄く敷いて、何日目にいるか分かるようにする
                .fill(isToday ? scheduleAccentColor.opacity(colorScheme == .dark ? 0.20 : 0.10) : Color.clear)
        )
    }

    func weatherNote(_ text: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
            Text(text)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(themeManager.currentTheme.secondaryText)
    }

    func weatherSummary(_ weather: WeatherService.DayWeather) -> some View {
        HStack(spacing: 10) {
            // font 指定だと文字枠の中に小さく描かれる。
            // resizable で枠いっぱいに描くと、行の高さはそのままで一回り大きくなる
            Image(systemName: weather.symbolName)
                .resizable()
                .scaledToFit()
                .foregroundColor(scheduleAccentColor)
                .frame(width: 42, height: 34)

            Text(weather.condition)
                .scaledFont(20, weight: .medium)
                .foregroundColor(accentColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Text("\(Int(weather.highTemperature))°")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(accentColor)
                Text("\(Int(weather.lowTemperature))°")
                    .scaledFont(17)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }

            // 傘が要るかは旅行の準備に直結するので、縮めた分ここに回す
            HStack(spacing: 3) {
                Image(systemName: "umbrella.fill")
                    .font(.caption)
                Text(weather.precipitationText)
                    .scaledFont(13)
            }
            .foregroundColor(themeManager.currentTheme.secondaryText)
        }
    }

    @ViewBuilder
    var weatherAttributionLine: some View {
        if let attribution = weatherAttribution {
            HStack(spacing: 6) {
                // いつの予報か（1時間たつまでは取り直さない）
                if let fetchedAt = weatherFetchedAt {
                    Text("\(Self.weatherUpdatedText(fetchedAt))に更新")
                        .scaledFont(9)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                Spacer(minLength: 0)

                AsyncImage(url: colorScheme == .dark ? attribution.combinedMarkDarkURL : attribution.combinedMarkLightURL) { image in
                    image.resizable().scaledToFit().frame(height: 10)
                } placeholder: {
                    Color.clear.frame(height: 10)
                }

                Link(destination: attribution.legalPageURL) {
                    Text("その他のデータソース")
                        .scaledFont(9)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
            }
        }
    }

    /// 「11:10」。今日でなければ「10/14 11:10」
    static func weatherUpdatedText(_ date: Date, now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "H:mm" : "M/d H:mm"
        return formatter.string(from: date)
    }
}
