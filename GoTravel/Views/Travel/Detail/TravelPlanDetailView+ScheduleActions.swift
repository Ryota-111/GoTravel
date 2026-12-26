import Foundation
import SwiftUI
import WeatherKit
import MapKit
import CoreLocation
import UIKit

// 旅行計画の詳細のうち、予定の並び・まとめて操作・固定・複製など（4.4.1 で `TravelPlanDetailView.swift` から分けた。中身は同じ）
extension TravelPlanDetailView {

    // MARK: - メンバーごとの時間軸

    func participantLabel(_ item: ScheduleItem, plan: TravelPlan) -> String? {
        SharedMembers.participantLabel(
            of: item,
            names: viewModel.memberNames(for: plan.id),
            members: plan.sharedWith,
            myUserId: authVM.userId
        )
    }

    /// 「全員 / 自分 / 〇〇」。共有していて2人以上のときだけ出す
    @ViewBuilder
    func memberFilterBar(plan: TravelPlan) -> some View {
        if plan.isShared && plan.sharedWith.count >= 2 {
            let names = viewModel.memberNames(for: plan.id)
            let me = authVM.userId
            // 自分を「全員」の次に置く。見る場面がいちばん多いため
            let others = plan.sharedWith.filter { $0 != me }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    memberChip(String(localized: "全員"), isSelected: memberFilter == nil) { memberFilter = nil }
                    if let me, plan.sharedWith.contains(me) {
                        memberChip(String(localized: "自分"), isSelected: memberFilter == me) { memberFilter = me }
                    }
                    ForEach(others, id: \.self) { member in
                        let name = SharedMembers.displayName(of: member, names: names,
                                                             members: plan.sharedWith, myUserId: me)
                        memberChip(name, isSelected: memberFilter == member) { memberFilter = member }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    func memberChip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                action()
                selectedItemIDs = []
            }
        } label: {
            Text(title)
                .scaledFont(13, weight: isSelected ? .semibold : .regular)
                .foregroundColor(isSelected ? .white : scheduleAccentColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(isSelected ? scheduleAccentColor : scheduleAccentColor.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - まとめて削除

    func toggleItemSelection(_ item: ScheduleItem) {
        if selectedItemIDs.contains(item.id) {
            selectedItemIDs.remove(item.id)
        } else {
            selectedItemIDs.insert(item.id)
        }
    }

    /// 選んでいて、いま表示している日の予定
    func selectedVisibleItems(plan: TravelPlan) -> [ScheduleItem] {
        plan.timelineScheduleItems(onDay: selectedDay, for: memberFilter).filter { selectedItemIDs.contains($0.id) }
    }

    func bulkItemActionBar(plan: TravelPlan) -> some View {
        let items = plan.timelineScheduleItems(onDay: selectedDay, for: memberFilter)
        let selectedCount = selectedVisibleItems(plan: plan).count
        let allSelected = !items.isEmpty && selectedCount == items.count

        return HStack {
            Button(allSelected ? String(localized: "選択を解除") : String(localized: "すべて選択")) {
                selectedItemIDs = allSelected ? [] : Set(items.map(\.id))
            }
            .font(.subheadline)
            .foregroundColor(scheduleAccentColor)

            Spacer()

            // 選んだ予定をまとめて別の日へ（予約から作った予定は動かさない）
            let movableIDs = Set(selectedVisibleItems(plan: plan).filter(\.canMoveToAnotherDay).map(\.id))
            moveToDayMenu(itemIDs: movableIDs, plan: plan, title: String(localized: "別の日へ"))
                .font(.subheadline.weight(.semibold))
                .foregroundColor(movableIDs.isEmpty
                                 ? themeManager.currentTheme.secondaryText.opacity(0.5)
                                 : scheduleAccentColor)
                .disabled(movableIDs.isEmpty)
                .padding(.trailing, 14)

            Button {
                showBulkItemDeleteConfirmation = true
            } label: {
                Label(selectedCount == 0 ? String(localized: "削除") : String(localized: "\(selectedCount)件を削除"), systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(selectedCount == 0
                             ? themeManager.currentTheme.secondaryText.opacity(0.5)
                             : themeManager.currentTheme.error)
            .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 4)
        .alert("\(selectedCount)件の予定を削除しますか？", isPresented: $showBulkItemDeleteConfirmation) {
            Button("削除", role: .destructive) { deleteSelectedItems(plan: plan) }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("Day \(selectedDay) のタイムスケジュールから削除します。")
        }
    }

    func deleteSelectedItems(plan: TravelPlan) {
        guard let userId = authVM.userId else { return }
        let ids = Set(selectedVisibleItems(plan: plan).map(\.id))
        var updatedPlan = plan
        if let dayIndex = updatedPlan.daySchedules.firstIndex(where: { $0.dayNumber == selectedDay }) {
            updatedPlan.daySchedules[dayIndex].scheduleItems.removeAll { ids.contains($0.id) }
        }
        ScheduleAttachmentStore.shared.removeAll(for: ids)
        withAnimation(.easeInOut(duration: 0.2)) {
            viewModel.update(updatedPlan, userId: userId)
            selectedItemIDs = []
            isSelectingItems = false
        }
        showToast(String(localized: "\(ids.count)件の予定を削除しました"))
    }

    // MARK: - その日の一番上に出すもの

    /// 一番上に出すのは、この件数まで。増えると予定が画面の下に押し出される
    static let visibleDayPinLimit = 3

    enum DayPin: Identifiable {
        case reservation(ReservationOnDay)
        case item(ScheduleItem)

        var id: String {
            switch self {
            case .reservation(let entry): return "reservation-\(entry.id)"
            case .item(let item): return "item-\(item.id)"
            }
        }
    }

    /// 期間のある予約（宿・レンタカーなど）→ 固定した予定 の順
    func dayPins(plan: TravelPlan) -> [DayPin] {
        plan.pinnedReservations(onDay: selectedDay).map(DayPin.reservation)
            + plan.pinnedScheduleItems(onDay: selectedDay, for: memberFilter).map(DayPin.item)
    }

    @ViewBuilder
    func dayPinsSection(plan: TravelPlan) -> some View {
        let pins = dayPins(plan: plan)
        let visible = showsAllDayPins ? pins : Array(pins.prefix(Self.visibleDayPinLimit))

        if !pins.isEmpty {
            VStack(spacing: 6) {
                ForEach(visible) { pin in
                    switch pin {
                    case .reservation(let entry):
                        dayPinRow(icon: entry.icon, title: entry.name, detail: entry.detail) {
                            // 予約番号を確かめる場面が多いので、予約確認へ移る
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .reservation }
                        }
                    case .item(let item):
                        dayPinRow(icon: "pin.fill", title: item.title, detail: pinnedItemDetail(item)) {
                            editingItem = item
                        }
                        .contextMenu {
                            Button {
                                togglePin(item, in: plan)
                            } label: {
                                Label("固定を外す", systemImage: "pin.slash")
                            }
                        }
                    }
                }

                if pins.count > Self.visibleDayPinLimit {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showsAllDayPins.toggle() }
                    } label: {
                        Text(showsAllDayPins ? String(localized: "たたむ") : String(localized: "ほか\(pins.count - Self.visibleDayPinLimit)件"))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(scheduleAccentColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// 固定した予定の添え書き。時刻と場所
    func pinnedItemDetail(_ item: ScheduleItem) -> String {
        [item.timeRangeText, item.location]
            .compactMap { $0?.isEmpty == false ? $0 : nil }
            .joined(separator: "・")
    }

    func dayPinRow(icon: String, title: String, detail: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundColor(scheduleAccentColor)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(accentColor)
                        .lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(scheduleAccentColor.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)、\(detail)")
    }

    /// 予定を一番上に固定する・外す
    /// 予定と予定の間の行。棒の上に移動手段を出す（3.2）
    /// 「移動」の予定は乗っている時間、それ以外は終わりの時刻があるときだけ終わり〜次の始まり（`timelineTransportDuration`）
    func transportDuration(from item: ScheduleItem, to next: ScheduleItem?) -> TimeInterval? {
        item.timelineTransportDuration(to: next)
    }

    func transportGapRow(item: ScheduleItem, plan: TravelPlan, state: TimelineRowState) -> some View {
        TransportGapRow(
            mode: item.timelineTransportMode,
            tint: scheduleAccentColor,
            railColor: state == .past
                ? scheduleAccentColor.opacity(0.4)
                : themeManager.currentTheme.secondaryText.opacity(0.18),
            placeholderColor: themeManager.currentTheme.secondaryText.opacity(0.45),
            isPast: state == .past,
            removable: !item.hasFixedTimelineTransport,
            isPlainLine: item.showsPlainTimelineLine,
            onSelectLine: plainLineAction(after: item, in: plan)
        ) { mode in
            setTransport(mode, after: item, in: plan)
        }
        .padding(.horizontal, 4)
    }

    /// 「線だけ」を選んだとき（4.3）。「移動」の予定の線は移動そのものなので、選べない
    func plainLineAction(after item: ScheduleItem, in plan: TravelPlan) -> (() -> Void)? {
        guard !item.isSingleMove else { return nil }
        return { setTransportValue(TransportMode.plainLineValue, after: item, in: plan) }
    }

    func setTransport(_ mode: TransportMode?, after item: ScheduleItem, in plan: TravelPlan) {
        guard let userId = authVM.userId else { return }
        var updatedPlan = plan
        for dayIndex in updatedPlan.daySchedules.indices {
            if let itemIndex = updatedPlan.daySchedules[dayIndex].scheduleItems.firstIndex(where: { $0.id == item.id }) {
                if item.isSingleMove {
                    // 「移動」の予定の線は移動そのもの。選び直したら乗り物を変える（外すことはできない）
                    guard let mode else { return }
                    updatedPlan.daySchedules[dayIndex].scheduleItems[itemIndex].move?.mode = mode.rawValue
                } else {
                    updatedPlan.daySchedules[dayIndex].scheduleItems[itemIndex].transportToNext = mode?.rawValue
                }
            }
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            viewModel.update(updatedPlan, userId: userId)
        }
    }

    /// 次の予定までの線に、手段でない値（「線だけ」）を入れる
    func setTransportValue(_ value: String, after item: ScheduleItem, in plan: TravelPlan) {
        guard let userId = authVM.userId, !item.isSingleMove else { return }
        var updatedPlan = plan
        for dayIndex in updatedPlan.daySchedules.indices {
            if let itemIndex = updatedPlan.daySchedules[dayIndex].scheduleItems.firstIndex(where: { $0.id == item.id }) {
                updatedPlan.daySchedules[dayIndex].scheduleItems[itemIndex].transportToNext = value
            }
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            viewModel.update(updatedPlan, userId: userId)
        }
    }

    // MARK: - 別の日へ移す（3.5）

    /// 移す先の日を選ぶメニュー。いま見ている日は出さない
    @ViewBuilder
    func moveToDayMenu(itemIDs: Set<String>, plan: TravelPlan, title: String = String(localized: "別の日へ移す")) -> some View {
        let days = plan.daySchedules
            .filter { $0.dayNumber != selectedDay }
            .sorted { $0.dayNumber < $1.dayNumber }
        if !days.isEmpty {
            Menu {
                ForEach(days) { day in
                    Button("Day \(day.dayNumber)　\(Self.moveDayFormatter.string(from: day.date))") {
                        moveItems(itemIDs, toDay: day.dayNumber, in: plan)
                    }
                }
            } label: {
                Label(title, systemImage: "calendar")
            }
        }
    }

    // MARK: - 場所保存に入れる（3.9）

    @ViewBuilder
    func saveToPlacesMenu(item: ScheduleItem, plan: TravelPlan) -> some View {
        if let spot = item.scheduleSpot {
            Menu {
                Button {
                    saveSpots([spot], as: .wish, plan: plan)
                } label: {
                    Label("行きたい場所として", systemImage: "heart")
                }
                Button {
                    saveSpots([spot], as: .visited, plan: plan)
                } label: {
                    Label("行った場所として", systemImage: "checkmark.circle")
                }
            } label: {
                Label("場所保存に入れる", systemImage: "mappin.and.ellipse")
            }
        }
    }

    func saveSpots(_ spots: [ScheduleSpot], as kind: ScheduleSpotSaveKind, plan: TravelPlan) {
        guard let userId = authVM.userId, !spots.isEmpty else { return }
        let summary = ScheduleSpotSaver.save(spots, as: kind, userId: userId, travelPlanId: plan.id)
        showToast(summary.message(kind: kind))
    }

    // MARK: - 複製（3.8）

    /// 複製する先の日を選ぶメニュー。いま見ている日をいちばん上に出す
    @ViewBuilder
    func duplicateMenu(item: ScheduleItem, plan: TravelPlan) -> some View {
        let days = plan.daySchedules.sorted { $0.dayNumber < $1.dayNumber }
        if days.count <= 1 {
            Button {
                duplicate(item, toDay: selectedDay, in: plan)
            } label: {
                Label("複製", systemImage: "plus.square.on.square")
            }
        } else {
            Menu {
                Button("この日に複製") {
                    duplicate(item, toDay: selectedDay, in: plan)
                }
                Section("ほかの日に複製") {
                    ForEach(days.filter { $0.dayNumber != selectedDay }) { day in
                        Button("Day \(day.dayNumber)　\(Self.moveDayFormatter.string(from: day.date))") {
                            duplicate(item, toDay: day.dayNumber, in: plan)
                        }
                    }
                }
            } label: {
                Label("複製", systemImage: "plus.square.on.square")
            }
        }
    }

    /// 複製する。ほかの日に複製したときは、その日へ切り替えて見せる
    func duplicate(_ item: ScheduleItem, toDay dayNumber: Int, in plan: TravelPlan) {
        guard let userId = authVM.userId,
              let result = plan.duplicatingItem(item.id, toDay: dayNumber) else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            viewModel.update(result.plan, userId: userId)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if dayNumber != selectedDay {
            withAnimation(.easeInOut(duration: 0.25)) { selectedDay = dayNumber }
        }
    }

    static let moveDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M/d(E)", template: "MdE")
        return formatter
    }()

    func moveItems(_ ids: Set<String>, toDay dayNumber: Int, in plan: TravelPlan) {
        guard let userId = authVM.userId else { return }
        let updatedPlan = plan.movingItems(ids, toDay: dayNumber)
        withAnimation(.easeInOut(duration: 0.25)) {
            viewModel.update(updatedPlan, userId: userId)
            selectedItemIDs.subtract(ids)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func togglePin(_ item: ScheduleItem, in plan: TravelPlan) {
        guard let userId = authVM.userId else { return }
        var updatedPlan = plan
        for dayIndex in updatedPlan.daySchedules.indices {
            if let itemIndex = updatedPlan.daySchedules[dayIndex].scheduleItems.firstIndex(where: { $0.id == item.id }) {
                let pinned = updatedPlan.daySchedules[dayIndex].scheduleItems[itemIndex].isPinned == true
                // 外すときは nil に戻す。false を入れると、固定したことの無い予定と見分けが要らない差分が出る
                updatedPlan.daySchedules[dayIndex].scheduleItems[itemIndex].isPinned = pinned ? nil : true
            }
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            viewModel.update(updatedPlan, userId: userId)
        }
    }

    /// レールの点。過ぎた分は塗り、次の1件は光らせ、これからは中を抜く
    @ViewBuilder
    func timelineDot(state: TimelineRowState) -> some View {
        switch state {
        case .now:
            Circle()
                .fill(scheduleAccentColor)
                .frame(width: 12, height: 12)
                .overlay(
                    Circle()
                        .stroke(scheduleAccentColor.opacity(0.16), lineWidth: 5)
                )
        case .past:
            Circle()
                .fill(scheduleAccentColor.opacity(0.55))
                .frame(width: 12, height: 12)
        case .future, .flat:
            Circle()
                .fill(timelineCardSurface)
                .frame(width: 12, height: 12)
                .overlay(
                    Circle()
                        .strokeBorder(
                            state == .flat
                                ? scheduleAccentColor.opacity(0.55)
                                : themeManager.currentTheme.secondaryText.opacity(0.65),
                            lineWidth: 2.5
                        )
                )
        }
    }

    /// 写真の上の丸いボタン（戻る・書き出し・共有・編集）。
    /// 写真は下の画面の奥に置いたので、押せるようにボタンだけ手前に出す
    func headerButtons(plan: TravelPlan) -> some View {
        HStack {
            // 写真が見えているあいだはここに置く。
            // スクロールで写真が隠れたらタブバー側に出る
            Button(action: { presentationMode.wrappedValue.dismiss() }) {
                ZStack {
                    Circle().fill(.ultraThinMaterial).frame(width: 40, height: 40)
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
            .padding(.leading, 16)

            Spacer()

            HStack(spacing: 10) {
                // アプリを持っていない相手にも旅程を渡せるようにする
                Menu {
                    Button {
                        exportFormat = .text
                        showExportOptions = true
                    } label: {
                        Label("テキストで送る", systemImage: "doc.plaintext")
                    }

                    Button {
                        exportFormat = .image
                        showExportOptions = true
                    } label: {
                        Label("画像で送る", systemImage: "photo")
                    }

                    // 表紙つきの冊子（PDF）。印刷やアプリを持っていない家族向け（Travory Pro）
                    Button {
                        if proStore.isPurchased { showsBooklet = true } else { showsProForBooklet = true }
                    } label: {
                        Label(proStore.isPurchased ? String(localized: "旅のしおり（PDF）") : String(localized: "旅のしおり（PDF）・Pro"),
                              systemImage: "book.closed")
                    }

                    // 撮った写真と動画を2秒ずつつないだ動画（作るのは無料。印なしは Pro）
                    Button {
                        showsRecap = true
                    } label: {
                        Label("旅のダイジェスト動画", systemImage: "film")
                    }

                    // iPhone のカレンダー（Google カレンダーも）に入れる。ご要望から（3.0）
                    Button {
                        showsCalendarExport = true
                    } label: {
                        Label("\(DeviceWord.name) のカレンダーに追加", systemImage: "calendar.badge.plus")
                    }

                    // 日程の場所をまとめて場所保存へ（3.9、ご要望から）。場所の入った予定が無ければ出さない
                    if !plan.scheduleSpots.isEmpty {
                        Button {
                            showsSaveSpotsDialog = true
                        } label: {
                            Label("スポットを場所保存に入れる", systemImage: "mappin.and.ellipse")
                        }
                    }

                    Divider()

                    // 前回の行程を土台に次の旅行を作りたい、という要望から
                    Button {
                        showDuplicateSheet = true
                    } label: {
                        Label("この計画を複製", systemImage: "doc.on.doc")
                    }
                } label: {
                    ZStack {
                        Circle().fill(.ultraThinMaterial).frame(width: 40, height: 40)
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
                .accessibilityLabel("旅程を書き出す")

                Button(action: { showShareView = true }) {
                    ZStack {
                        Circle().fill(.ultraThinMaterial).frame(width: 40, height: 40)
                        Image(systemName: plan.isShared ? "person.2.fill" : "person.2")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(plan.isShared ? themeManager.currentTheme.success : .white)
                    }
                    // 同期の様子は、写真の下の行ではなくここに小さく出す
                    .overlay(alignment: .topTrailing) {
                        shareSyncBadge(plan: plan)
                    }
                }
                .accessibilityLabel(shareButtonAccessibilityLabel(plan: plan))
                Button(action: { showBasicInfoEditor = true }) {
                    ZStack {
                        Circle().fill(.ultraThinMaterial).frame(width: 40, height: 40)
                        Image(systemName: "pencil")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
            }
            .padding(.trailing, 16)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .padding(.top, 12)
    }

    var timelineCardSurface: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : themeManager.currentTheme.backgroundLight
    }

    func planHeaderSection(plan: TravelPlan) -> some View {
        ZStack {
            // 背景画像
            //
            // 写真は大きさの決まった枠に重ねて、はみ出した分を切る。写真に高さだけを付けると、
            // 横長の写真では幅が画面より大きくなり、画面全体が横に押し広げられて端が切れていた
            Color.clear
                .frame(height: headerHeight)
                .overlay {
                    Group {
                        if let localImageFileName = plan.localImageFileName,
                           let image = LocalPhotoCache.image(named: localImageFileName, maxPixel: UIImage.storedPhotoMaxPixel) {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            Rectangle()
                                .fill(LinearGradient(
                                    gradient: Gradient(colors: [
                                        themeManager.currentTheme.primary.opacity(0.8),
                                        themeManager.currentTheme.secondary.opacity(0.6)
                                    ]),
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ))
                                .overlay(
                                    Image(systemName: "airplane")
                                        .font(.system(size: 80))
                                        .foregroundColor(.white.opacity(0.15))
                                )
                        }
                    }
                }
                .clipped()

            // グラデーションオーバーレイ（下部を暗く）
            LinearGradient(
                // 位置は高さに対する割合なので、写真を縮めると暗くなる位置も
                // 上がってしまう。早めに暗くして文字の背景を確保する
                // 写真を主役にするため、暗くするのは文字のある下のほうだけにする
                gradient: Gradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: 0.4),
                    .init(color: Color.black.opacity(0.35), location: 0.65),
                    .init(color: Color.black.opacity(0.7), location: 1)
                ]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: headerHeight)

            // テキスト情報（下部）
            //
            // 以前はバッジ・タイトル・アイコン付きの日付が同じ調子で並び、
            // 視線の行き先が定まっていなかった。
            // 目的地と日数を細い1行にまとめ、タイトルを主役にして、
            // 日付は期間で見せる。装飾のアイコンは外した
            // 文字と残り日数の円は、下の中身と同じ幅にそろえる（写真は窓いっぱい。iPhone では何もしない）
            ZStack {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(plan.destination) · \(formatTripDuration())")
                    .scaledFont(13, weight: .medium)
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)

                Text(plan.title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                Text(tripDateRange(plan: plan))
                    .scaledFont(15, weight: .medium)
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.horizontal, 20)
            .padding(.bottom, 20 + Self.headerSheetLip)
            // 右下の円と重ならないところで折り返す
            .padding(.trailing, tripCountdown(plan: plan) == nil ? 0 : 120)

            // 開くたびに「いま知りたいこと」が目に入るようにする
            countdownTicket(plan: plan)
            }
            .readableWidth(alignment: .bottom)

        }
        .frame(height: headerHeight)
        .opacity(animateContent ? 1 : 0)
        .offset(y: animateContent ? 0 : -20)
        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: animateContent)
    }

    func dayScheduleSection(plan: TravelPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // セクションヘッダー
            HStack {
                Text("タイムスケジュール")
                    .scaledFont(16, weight: .semibold)
                    .foregroundColor(accentColor)
                Spacer()

                // 予定が2件以上あるか、日が2日以上あれば並び替えられる（3.2）
                if !isSelectingItems,
                   plan.timelineScheduleItems(onDay: selectedDay, for: memberFilter).count >= 2 || plan.daySchedules.count >= 2 {
                    Button("並び替え") { showsReorder = true }
                        .scaledFont(13, weight: .semibold)
                        .foregroundColor(scheduleAccentColor)
                        .padding(.trailing, 4)
                }

                // その日の予定があるときだけ出す
                if !plan.timelineScheduleItems(onDay: selectedDay, for: memberFilter).isEmpty || isSelectingItems {
                    Button(isSelectingItems ? String(localized: "完了") : String(localized: "選択")) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isSelectingItems.toggle()
                            selectedItemIDs = []
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(scheduleAccentColor)
                    .padding(.trailing, 4)
                }

                if !isSelectingItems {
                Button(action: { showAddScheduleItem = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                        Text("追加")
                            .scaledFont(13, weight: .semibold)
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(scheduleAccentColor)
                    .clipShape(Capsule())
                }
                .buttonStyle(PlainButtonStyle())
                }
            }

            if isSelectingItems {
                bulkItemActionBar(plan: plan)
            }

            if let suggestion = localTimeSuggestion(plan) {
                localTimeBanner(plan: plan, suggestion: suggestion)
            }

            excludedFromTabSwipe("dayTabs") {
                dayTabs(plan: plan)
            }

            // 何ヶ国も回る旅行で、日ごとの時間帯を決める（3.0）
            if showsDayZoneRow(plan) {
                dayZoneRow(plan: plan)
            }

            // 共有中は、誰の時間軸を見るか選べる（出発地の違うメンバーが現地で集まる旅行のため）
            excludedFromTabSwipe("memberFilter-\(selectedTab.rawValue)") {
                memberFilterBar(plan: plan)
            }

            // その日に泊まっている宿や、固定した予定。予定より先に目に入るよう一番上に出す
            dayPinsSection(plan: plan)

            // スケジュールアイテムリスト（固定した予定は上に出しているので除く）
            let sortedItems = plan.timelineScheduleItems(onDay: selectedDay, for: memberFilter)
            // 前の日に始まって、この日に着く予定（夜行便など。3.3）。普通の予定と同じ行で、いちばん上に出す
            let arrivals = plan.arrivingScheduleItems(onDay: selectedDay, for: memberFilter)
            if !sortedItems.isEmpty || !arrivals.isEmpty {
                let nowIndex = plan.daySchedules.first(where: { $0.dayNumber == selectedDay })
                    .flatMap { nextItemIndex(in: sortedItems, dayDate: $0.date) }
                VStack(spacing: 0) {
                    ForEach(Array(arrivals.enumerated()), id: \.element.id) { index, item in
                        timelineItemView(
                            item: item,
                            isLast: sortedItems.isEmpty && index == arrivals.count - 1,
                            plan: plan,
                            // その日の予定より前のことなので、次の1件が決まっていれば過ぎたものとして出す
                            state: rowState(index: -1, nowIndex: nowIndex),
                            arrival: true
                        )
                        // 選ぶのはその日の予定だけ（着く予定は始まった日で選ぶ）
                        .allowsHitTesting(!isSelectingItems)
                        .opacity(isSelectingItems ? 0.5 : 1)
                    }
                    ForEach(Array(sortedItems.enumerated()), id: \.element.id) { index, item in
                        let state = rowState(index: index, nowIndex: nowIndex)
                        let next = sortedItems.indices.contains(index + 1) ? sortedItems[index + 1] : nil
                        // 予定の行と、次の予定までの間の行（3.2）。まとめて測り、移動手段のアイコンを区間の真ん中に置く
                        VStack(spacing: 0) {
                            timelineItemView(
                                item: item,
                                isLast: next == nil,
                                plan: plan,
                                state: state
                            )
                            // 選択中は、行の中のボタン（案内・リンクなど）を止めて、どこを押しても選べるようにする
                            .allowsHitTesting(!isSelectingItems)
                            .overlay {
                                if isSelectingItems {
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture { toggleItemSelection(item) }
                                }
                            }

                            if next != nil {
                                transportGapRow(item: item, plan: plan, state: state)
                                    .allowsHitTesting(!isSelectingItems)
                            }
                        }
                        .transportBadge(
                            mode: next == nil ? nil : item.timelineTransportMode,
                            duration: transportDuration(from: item, to: next),
                            tint: scheduleAccentColor,
                            isPast: state == .past,
                            leading: 4,
                            removable: !item.hasFixedTimelineTransport,
                            onSelectLine: plainLineAction(after: item, in: plan)
                        ) { mode in
                            setTransport(mode, after: item, in: plan)
                        }
                    }
                }
            } else {
                emptyScheduleMessage(plan: plan)
            }
        }
        .padding(.top, 4)
        .opacity(animateContent ? 1 : 0)
        .offset(y: animateContent ? 0 : 10)
        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.25), value: animateContent)
    }
}
