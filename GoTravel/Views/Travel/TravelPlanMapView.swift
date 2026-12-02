import Foundation
import SwiftUI
import MapKit

// MARK: - Travel Plan Map View
/// 旅行計画のタイムスケジュールを地図上のピンとして表示する
struct TravelPlanMapView: View {

    // MARK: - Scope
    enum Scope: Hashable {
        case day(Int)
        case all
    }

    // MARK: - Mapped Item
    /// 座標を持つスケジュール項目に、日番号と時刻順の連番を付けたもの
    struct MappedScheduleItem: Identifiable, Equatable {
        let id: String
        let item: ScheduleItem
        let dayNumber: Int
        /// 経路の上の順番。**0 は経路に乗らない予定**（全員の見方での、特定の人の予定）
        let order: Int
        let coordinate: CLLocationCoordinate2D

        var isOnRoute: Bool { order > 0 }

        static func == (lhs: MappedScheduleItem, rhs: MappedScheduleItem) -> Bool {
            lhs.id == rhs.id
        }
    }

    private struct RouteSegment: Identifiable {
        let id: Int
        let coordinates: [CLLocationCoordinate2D]
        let color: Color
    }

    /// 同一地点の項目をまとめたピン1つ分。重なって下の項目が見えなくなるのを防ぐ
    struct PinGroup: Identifiable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let items: [MappedScheduleItem]

        var isSingle: Bool { items.count == 1 }

        /// 同じ日の項目だけで構成されているか（番号を色分けする必要があるかの判定）
        var isSameDay: Bool { Set(items.map(\.dayNumber)).count == 1 }

        var displayTitle: String {
            items.first?.item.location ?? items.first?.item.title ?? ""
        }
    }

    // MARK: - Properties
    let plan: TravelPlan

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) var colorScheme
    @ObservedObject var themeManager = ThemeManager.shared

    @State private var scope: Scope
    @State private var selectedGroupID: String?
    @State private var cameraPosition: MapCameraPosition
    @State private var navigationTarget: MapDestination?
    /// 地図に初めから出ている施設（羽田空港など）を押したもの。経路を出せる
    @State private var featureSelection: MapFeature?
    @State private var selectedFeatureItem: MKMapItem?
    /// 押した行きたい場所（3.1）。施設の案内と同じカードで出す
    @State private var selectedWishItem: MKMapItem?

    /// 実際に使う絞り込み。行程表と並べているときは向こうの日に従う
    private var effectiveScope: Scope {
        if let linkedDay { return .day(linkedDay.wrappedValue) }
        return scope
    }

    /// 1点に集中した時でも地図が寄りすぎないようにする最小の表示範囲
    private static let minimumSpan: CLLocationDegrees = 0.01

    /// 日ごとの色。区別しやすさを優先した固定パレットを順に使う
    private static let dayColors: [Color] = [
        Color(red: 0.20, green: 0.55, blue: 0.90),
        Color(red: 0.95, green: 0.55, blue: 0.20),
        Color(red: 0.30, green: 0.72, blue: 0.45),
        Color(red: 0.75, green: 0.40, blue: 0.85),
        Color(red: 0.90, green: 0.35, blue: 0.45),
        Color(red: 0.20, green: 0.70, blue: 0.75)
    ]

    // MARK: - Initialization
    /// タブに埋め込むときは true。閉じるボタンを出さない
    var isEmbedded: Bool = false

    /// 行程表と上下に並べるモード。
    /// 日の選択と項目の選択は下の行程表に任せるので、
    /// 地図側の上部バー・日の切り替え・詳細パネルは出さない
    var isSplitMode: Bool = false

    /// 下の行程表と共有する日番号
    var linkedDay: Binding<Int>?

    /// 下の行程表と共有する選択中の項目。ScheduleItem の id を入れる
    var linkedItemID: Binding<String?>?

    /// 下の「行きたい場所」で選んだもの。WishPlace の id を入れる（3.1）
    var linkedWishID: Binding<String?>?

    /// 共有した旅行で、誰の時間軸を見ているか。nil なら全員
    var memberFilter: String?
    /// 全員のものでない予定に添える名前（予定ID → 「さくら・父」）
    var participantLabels: [String: String]

    init(plan: TravelPlan,
         initialDay: Int,
         isEmbedded: Bool = false,
         isSplitMode: Bool = false,
         linkedDay: Binding<Int>? = nil,
         linkedItemID: Binding<String?>? = nil,
         linkedWishID: Binding<String?>? = nil,
         memberFilter: String? = nil,
         participantLabels: [String: String] = [:]) {
        self.plan = plan
        self.isEmbedded = isEmbedded
        self.isSplitMode = isSplitMode
        self.linkedDay = linkedDay
        self.linkedItemID = linkedItemID
        self.linkedWishID = linkedWishID
        self.memberFilter = memberFilter
        self.participantLabels = participantLabels
        _scope = State(initialValue: .day(initialDay))

        // 実際の範囲は onAppear でピンに合わせ直す
        let fallback = CLLocationCoordinate2D(
            latitude: plan.latitude ?? 36.2048,
            longitude: plan.longitude ?? 138.2529
        )
        let span = plan.latitude == nil
            ? MKCoordinateSpan(latitudeDelta: 10, longitudeDelta: 10)
            : MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        _cameraPosition = State(initialValue: .region(MKCoordinateRegion(center: fallback, span: span)))
    }

    // MARK: - Computed Properties
    private var tripDuration: Int {
        let days = Calendar.current.dayDifference(from: plan.startDate, to: plan.endDate)
        return max(days + 1, 1)
    }

    private var scopedDaySchedules: [DaySchedule] {
        plan.daySchedules
            .filter { effectiveScope == .all || effectiveScope == .day($0.dayNumber) }
            .sorted { $0.dayNumber < $1.dayNumber }
    }

    /// 全員の見方で、メンバーごとの予定を経路から外すか。
    ///
    /// 出発地の違うメンバーの移動を時刻順に1本でつなぐと、羽田 → 伊丹 → 那覇 のように
    /// 誰も通らない線になる。全員の見方では全員の予定だけをつなぎ、
    /// 特定の人の予定はピンだけにして名前を添える
    private var separatesMembers: Bool {
        memberFilter == nil && plan.isShared && plan.sharedWith.count >= 2
    }

    /// 表示対象のうち座標を持つ項目。連番は日ごとに1から振り直す。
    /// 共有した旅行では、見ている人の時間軸に入る予定だけを出す
    private var mappedItems: [MappedScheduleItem] {
        var result: [MappedScheduleItem] = []

        for day in scopedDaySchedules {
            var order = 0
            for item in sortedByTime(day.scheduleItems) where SharedMembers.includes(item, member: memberFilter) {
                guard let latitude = item.latitude, let longitude = item.longitude else { continue }
                let isMemberOnly = !(item.participantIds ?? []).isEmpty
                if separatesMembers && isMemberOnly {
                    result.append(
                        MappedScheduleItem(
                            id: item.id,
                            item: item,
                            dayNumber: day.dayNumber,
                            order: 0,
                            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                        )
                    )
                    continue
                }
                order += 1
                result.append(
                    MappedScheduleItem(
                        id: item.id,
                        item: item,
                        dayNumber: day.dayNumber,
                        order: order,
                        coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                    )
                )
                // 移動の1件（3.4）は、到着地にもピンを立てる（出発地 → 到着地を線でつなぐ）
                if let arrival = Self.arrivalStop(of: item) {
                    order += 1
                    result.append(
                        MappedScheduleItem(id: "\(item.id)#arrival", item: arrival.item, dayNumber: day.dayNumber,
                                           order: order, coordinate: arrival.coordinate)
                    )
                }
            }
        }
        return result
    }

    /// 移動の予定の到着地。場所を到着地にした写しを返す（ピンの名前・一覧の場所が到着地になる）
    private static func arrivalStop(of item: ScheduleItem) -> (item: ScheduleItem, coordinate: CLLocationCoordinate2D)? {
        guard item.isSingleMove, let to = item.move?.to, let latitude = to.latitude, let longitude = to.longitude else { return nil }
        var arrival = item
        arrival.location = to.name
        arrival.address = to.address
        arrival.latitude = latitude
        arrival.longitude = longitude
        return (arrival, CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
    }

    /// 同一座標の項目をまとめる。表示順は各グループの先頭項目の順序に従う
    private var pinGroups: [PinGroup] {
        var order: [String] = []
        var buckets: [String: [MappedScheduleItem]] = [:]

        for mapped in mappedItems {
            let key = Self.locationKey(mapped.coordinate)
            if buckets[key] == nil {
                buckets[key] = []
                order.append(key)
            }
            buckets[key]?.append(mapped)
        }

        return order.compactMap { key in
            guard let items = buckets[key], let first = items.first else { return nil }
            return PinGroup(id: key, coordinate: first.coordinate, items: items)
        }
    }

    private var selectedGroup: PinGroup? {
        guard let selectedGroupID else { return nil }
        return pinGroups.first { $0.id == selectedGroupID }
    }

    /// 日をまたいで線がつながらないよう、日ごとに独立した経路として描く
    private var routeSegments: [RouteSegment] {
        Dictionary(grouping: mappedItems.filter(\.isOnRoute), by: \.dayNumber)
            .compactMap { dayNumber, items -> RouteSegment? in
                let sorted = items.sorted { $0.order < $1.order }
                guard sorted.count >= 2 else { return nil }
                return RouteSegment(
                    id: dayNumber,
                    coordinates: sorted.map(\.coordinate),
                    color: Self.dayColor(for: dayNumber)
                )
            }
            .sorted { $0.id < $1.id }
    }

    /// 場所が未設定で地図に出せない項目の数
    private var unmappableCount: Int {
        var count = 0
        for day in scopedDaySchedules {
            for item in day.scheduleItems where item.latitude == nil || item.longitude == nil {
                count += 1
            }
        }
        return count
    }

    private var accentColor: Color {
        colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
    }

    private var panelBackground: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : Color(.systemBackground)
    }

    // MARK: - Body
    var body: some View {
        ZStack(alignment: .top) {
            mapLayer

            if !isSplitMode {
                VStack(spacing: 10) {
                    topBar
                    scopeSelector
                    if unmappableCount > 0 {
                        unmappableNotice
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }

            if mappedItems.isEmpty && plan.wishPlaces.isEmpty {
                emptyOverlay
            }
        }
        .overlay(alignment: .bottom) {
            // 分割モードでは下の行程表が詳細の役目を持つので出さない
            if !isSplitMode, let selected = selectedGroup {
                detailPanel(selected)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let wish = selectedWishItem {
                MapFeatureInfoCard(item: wish, accent: themeManager.currentTheme.actionFill) {
                    withAnimation { selectedWishItem = nil }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let feature = selectedFeatureItem {
                MapFeatureInfoCard(item: feature, accent: themeManager.currentTheme.actionFill) {
                    withAnimation {
                        featureSelection = nil
                        selectedFeatureItem = nil
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .topTrailing) {
            // 分割モードは上のバーを出さないので、ここだけ単独で置く
            if isSplitMode {
                fitAllButton
                    .padding(12)
            }
        }
        // 行程表で選ばれた項目にピンを合わせる
        .onChange(of: linkedItemID?.wrappedValue) { _, itemID in
            guard isSplitMode, let itemID else { return }
            focusPin(forItemID: itemID)
        }
        // 行きたい場所の一覧で選んだら、その場所へ寄せて案内を出す
        .onChange(of: linkedWishID?.wrappedValue) { _, wishID in
            guard let wishID, let wish = plan.wishPlaces.first(where: { $0.id == wishID }) else { return }
            showWish(wish)
            withAnimation(.easeInOut(duration: 0.5)) {
                cameraPosition = .region(MKCoordinateRegion(
                    center: wish.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: Self.minimumSpan, longitudeDelta: Self.minimumSpan)))
            }
        }
        .onAppear { fitCameraToPins(animated: false) }
        .onChange(of: effectiveScope) { _, _ in
            selectedGroupID = nil
            fitCameraToPins(animated: true)
        }
        // 見る人を切り替えるとピンが変わるので、範囲も合わせ直す
        .onChange(of: memberFilter) { _, _ in
            selectedGroupID = nil
            fitCameraToPins(animated: true)
        }
        .mapNavigation($navigationTarget)
    }

    // MARK: - Map Layer
    private var mapLayer: some View {
        Map(position: $cameraPosition, selection: $featureSelection) {
            ForEach(routeSegments) { segment in
                // 測地線で引く。まっすぐ結ぶと、羽田 → ハワイが太平洋を渡らず
                // アジアとヨーロッパの側を回る線になる
                MapPolyline(coordinates: segment.coordinates, contourStyle: .geodesic)
                    .stroke(
                        segment.color.opacity(0.85),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [7, 7])
                    )
            }

            ForEach(pinGroups) { group in
                Annotation(group.displayTitle, coordinate: group.coordinate) {
                    pinView(group)
                }
            }

            // 行きたい場所（3.1）。日に関係なく、いつも ☆ で出す
            ForEach(plan.wishPlaces) { wish in
                Annotation(wish.name, coordinate: wish.coordinate) {
                    wishPin(wish)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .ignoresSafeArea()
        // 何もない所を押したら閉じる。施設を押したことは妨げない（simultaneous にする）
        .simultaneousGesture(TapGesture().onEnded {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                selectedGroupID = nil
            }
        })
        .onChange(of: featureSelection) { _, feature in
            guard let feature else {
                withAnimation { selectedFeatureItem = nil }
                return
            }
            selectedGroupID = nil
            selectedWishItem = nil
            Task {
                let item = await MapFeatureLookup.mapItem(for: feature)
                withAnimation { selectedFeatureItem = item }
            }
        }
        // 予定のピンを選んだら、施設の案内は閉じる（2つを同時に出さない）
        .onChange(of: selectedGroupID) { _, id in
            if id != nil {
                featureSelection = nil
                selectedFeatureItem = nil
                selectedWishItem = nil
            }
        }
    }

    /// 行きたい場所の ☆。予定の丸ピンより小さく、押すと名前と経路案内を出す
    private func wishPin(_ wish: WishPlace) -> some View {
        Button {
            showWish(wish)
        } label: {
            Image(systemName: "star.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Self.wishColor))
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("行きたい場所、\(wish.name)"))
    }

    /// 行きたい場所の色。日ごとの色と重ならない金色
    static let wishColor = Color(red: 0.93, green: 0.66, blue: 0.13)

    private func showWish(_ wish: WishPlace) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: wish.coordinate))
        item.name = wish.name
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            selectedGroupID = nil
            selectedWishItem = item
        }
    }

    /// 単独なら丸ピン、同一地点に複数あるならカプセル型に番号を並べる
    @ViewBuilder
    private func pinView(_ group: PinGroup) -> some View {
        // 分割モードでは行程表側の選択に合わせて光らせる
        let isSelected: Bool = {
            if isSplitMode, let itemID = linkedItemID?.wrappedValue {
                return group.items.contains { $0.item.id == itemID }
            }
            return selectedGroupID == group.id
        }()

        Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                selectedGroupID = group.id
                // 下の行程表の該当行へ知らせる
                if isSplitMode {
                    linkedItemID?.wrappedValue = group.items.first?.item.id
                }
            }
        } label: {
            Group {
                if group.isSingle, let only = group.items.first {
                    singlePinLabel(only)
                } else {
                    groupPinLabel(group)
                }
            }
            .scaleEffect(isSelected ? 1.2 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(pinAccessibilityLabel(group))
    }

    @ViewBuilder
    private func singlePinLabel(_ mapped: MappedScheduleItem) -> some View {
        let color = Self.dayColor(for: mapped.dayNumber)

        if mapped.isOnRoute {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 34, height: 34)
                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
                    .shadow(color: color.opacity(0.45), radius: 4, x: 0, y: 2)

                Text("\(mapped.order)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
        } else {
            // 経路に乗らない、特定の人の予定。番号の代わりに人と名前を出す
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .fill(Color(.systemBackground))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().stroke(color, lineWidth: 2.5))
                        .shadow(color: Color.black.opacity(0.2), radius: 3, x: 0, y: 2)
                    Image(systemName: "person.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(color)
                }
                if let label = participantLabels[mapped.item.id] {
                    Text(label)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(color))
                        .lineLimit(1)
                }
            }
        }
    }

    /// 番号。経路に乗らない予定は人のアイコンにする
    @ViewBuilder
    private func orderMark(_ mapped: MappedScheduleItem, size: CGFloat, color: Color) -> some View {
        if mapped.isOnRoute {
            Text("\(mapped.order)")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(color)
        } else {
            Image(systemName: "person.fill")
                .font(.system(size: size - 2, weight: .bold))
                .foregroundStyle(color)
        }
    }

    private func groupPinLabel(_ group: PinGroup) -> some View {
        // 番号が多いと横に伸びすぎるため、3件までを並べて残りは +N にまとめる
        let shown: [MappedScheduleItem] = Array(group.items.prefix(3))
        let overflow: Int = group.items.count - shown.count
        let isSameDay: Bool = group.isSameDay

        // 同じ日なら日の色で塗った上に白文字、日をまたぐなら白地に日ごとの色で番号を出す
        let fillColor: Color = isSameDay ? Self.dayColor(for: group.items[0].dayNumber) : Color(.systemBackground)
        let strokeColor: Color = isSameDay ? Color.white : Color.secondary.opacity(0.35)
        let separatorColor: Color = isSameDay ? Color.white.opacity(0.7) : Color.secondary
        let overflowColor: Color = isSameDay ? Color.white.opacity(0.85) : Color.secondary

        return HStack(spacing: 4) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, mapped in
                if index > 0 {
                    Text("・")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(separatorColor)
                }
                // 日をまたぐ場合は番号だけでは区別できないため日の色で塗り分ける
                orderMark(mapped, size: 15,
                          color: isSameDay ? Color.white : Self.dayColor(for: mapped.dayNumber))
            }

            if overflow > 0 {
                Text("+\(overflow)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(overflowColor)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Capsule().fill(fillColor))
        .overlay(Capsule().stroke(strokeColor, lineWidth: 2.5))
        .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 2)
    }

    private func pinAccessibilityLabel(_ group: PinGroup) -> String {
        if let only = group.items.first, group.isSingle {
            guard only.isOnRoute else {
                let who = participantLabels[only.item.id] ?? ""
                return String(localized: "\(who)の予定 \(only.item.title)")
            }
            return String(localized: "\(only.order)番目 \(only.item.title)")
        }
        return String(localized: "\(group.displayTitle) \(group.items.count)件の予定")
    }

    // MARK: - Top Bar
    /// 全体が入るところまで戻す。ピンを追ってずれた後に元の見え方へ戻せる
    private var fitAllButton: some View {
        Button(action: {
            selectedGroupID = nil
            if isSplitMode { linkedItemID?.wrappedValue = nil }
            fitCameraToPins(animated: true)
        }) {
            Image(systemName: "scope")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(accentColor)
                .frame(width: 36, height: 36)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel("全体を表示")
        .disabled(mappedItems.isEmpty)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if !isEmbedded {
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(accentColor)
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("閉じる")
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(plan.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(accentColor)
                    .lineLimit(1)
                Text("\(mappedItems.count)件の場所")
                    .font(.caption2)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }

            Spacer(minLength: 0)

            fitAllButton
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: AppRadius.large))
    }

    // MARK: - Scope Selector
    private var scopeSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // primary は白黒テーマだと白。選択すると白い丸に白い文字になって消える
                scopeChip(title: String(localized: "全日程"), scopeValue: .all, color: themeManager.currentTheme.actionFill)

                ForEach(1...tripDuration, id: \.self) { day in
                    scopeChip(title: "Day \(day)", scopeValue: .day(day), color: Self.dayColor(for: day))
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }

    private func scopeChip(title: String, scopeValue: Scope, color: Color) -> some View {
        let isSelected = scope == scopeValue

        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                scope = scopeValue
            }
        } label: {
            HStack(spacing: 5) {
                // 選択中は同じ色で塗った丸の上に乗るため、色分けの丸が消える
                Circle()
                    .fill(isSelected ? Color.white : color)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundColor(isSelected ? .white : accentColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule().fill(color)
                } else {
                    Capsule().fill(.ultraThinMaterial)
                }
            }
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Notices
    private var unmappableNotice: some View {
        HStack(spacing: 6) {
            Image(systemName: "mappin.slash")
                .font(.caption2)
            Text("場所未設定のため地図に表示できない予定が\(unmappableCount)件あります")
                .font(.caption2)
                .lineLimit(2)
        }
        .foregroundColor(themeManager.currentTheme.secondaryText)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: AppRadius.medium))
    }

    private var emptyOverlay: some View {
        VStack(spacing: 12) {
            Image(systemName: "mappin.slash")
                .font(.system(size: 40))
                .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.6))

            Text("表示できる場所がありません")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(accentColor)

            Text("スケジュールに場所を設定すると\nここに表示されます")
                .font(.caption)
                .foregroundColor(themeManager.currentTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 40)
        .frame(maxHeight: .infinity)
    }

    // MARK: - Detail Panel
    /// 同一地点の項目をすべて並べる。経路案内は座標が共通なのでパネルに1組だけ置く
    private func detailPanel(_ group: PinGroup) -> some View {
        let primaryColor = Self.dayColor(for: group.items[0].dayNumber)

        return VStack(spacing: 0) {
            Capsule()
                .fill(Color.secondary.opacity(0.3))
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 14)

            panelHeader(group)
                .padding(.horizontal, 20)

            if group.items.count > 3 {
                ScrollView {
                    panelItemList(group)
                }
                .frame(maxHeight: 220)
                .padding(.top, 12)
            } else {
                panelItemList(group)
                    .padding(.top, 12)
            }

            // 開くアプリはプロフィールの「経路案内のアプリ」に従う。
            // 以前は Apple マップと Google の2つを並べていたが、Google は
            // アプリが入っていないと押しても何も起きなかった
            Button(action: {
                navigationTarget = MapDestination(name: group.displayTitle, coordinate: group.coordinate)
            }) {
                Label("経路案内", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(primaryColor)
                    .foregroundStyle(.white)
                    .cornerRadius(AppRadius.medium)
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(panelBackground)
                .shadow(color: .black.opacity(0.12), radius: 20, x: 0, y: -4)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func panelHeader(_ group: PinGroup) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(group.displayTitle)
                    .font(.headline)
                    .foregroundColor(accentColor)
                    .lineLimit(2)

                if !group.isSingle {
                    Text("この場所に\(group.items.count)件の予定")
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
            }

            Spacer(minLength: 0)

            Button(action: {
                withAnimation { selectedGroupID = nil }
            }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundColor(Color(.systemGray3))
            }
            .accessibilityLabel("閉じる")
        }
    }

    private func panelItemList(_ group: PinGroup) -> some View {
        VStack(spacing: 8) {
            ForEach(group.items) { mapped in
                panelItemRow(mapped, showDayBadge: effectiveScope == .all || !group.isSameDay)
            }
        }
        .padding(.horizontal, 20)
    }

    private func panelItemRow(_ mapped: MappedScheduleItem, showDayBadge: Bool) -> some View {
        let color = Self.dayColor(for: mapped.dayNumber)
        let item = mapped.item

        return HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 28, height: 28)
                orderMark(mapped, size: 13, color: .white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(accentColor)
                    .lineLimit(1)

                // 全員の見方では、特定の人の予定に名前を添える
                if memberFilter == nil, let label = participantLabels[item.id] {
                    Label(label, systemImage: "person.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Self.dayColor(for: mapped.dayNumber))
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    if showDayBadge {
                        Text("Day \(mapped.dayNumber)")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(color)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(color.opacity(0.14), in: Capsule())
                    }

                    Text(item.timeRangeText)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(themeManager.currentTheme.secondaryText)

                    if let cost = item.cost, cost > 0 {
                        Text(formatCost(cost))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                }

                // 日程タブと同じく、メモは全部の行を出す
                if let notes = item.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: AppRadius.medium))
    }

    // MARK: - Camera
    /// 表示中のピンがすべて収まる範囲にカメラを合わせる
    /// 行程表で選ばれた項目のピンへ寄る
    private func focusPin(forItemID itemID: String) {
        guard let target = mappedItems.first(where: { $0.item.id == itemID }) else { return }

        selectedGroupID = pinGroups.first { group in
            group.items.contains { $0.item.id == itemID }
        }?.id

        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: target.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: Self.minimumSpan, longitudeDelta: Self.minimumSpan)
                )
            )
        }
    }

    private func fitCameraToPins(animated: Bool) {
        let items = mappedItems

        let region: MKCoordinateRegion
        if items.isEmpty, let fitted = MapRegionFitting.region(fitting: plan.wishPlaces.map(\.coordinate),
                                                                minimumSpan: Self.minimumSpan) {
            // 予定に場所が無くても、行きたい場所があればそこを映す
            region = fitted
        } else if items.isEmpty {
            let center = CLLocationCoordinate2D(
                latitude: plan.latitude ?? 36.2048,
                longitude: plan.longitude ?? 138.2529
            )
            let span = plan.latitude == nil
                ? MKCoordinateSpan(latitudeDelta: 10, longitudeDelta: 10)
                : MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            region = MKCoordinateRegion(center: center, span: span)
        } else if let fitted = MapRegionFitting.region(fitting: items.map(\.coordinate),
                                                           minimumSpan: Self.minimumSpan) {
            // 日付変更線をまたぐ旅行（羽田 → ハワイ）でも、ピンの入る側で囲む。
            // 経度の最小と最大の真ん中を取っていた頃は、大西洋が映っていた
            region = fitted
        } else {
            return
        }

        if animated {
            withAnimation(.easeInOut(duration: 0.5)) {
                cameraPosition = .region(region)
            }
        } else {
            cameraPosition = .region(region)
        }
    }

    // MARK: - Helpers
    private static func dayColor(for dayNumber: Int) -> Color {
        let index = max(dayNumber - 1, 0) % dayColors.count
        return dayColors[index]
    }

    /// 同一地点の判定キー。約1m相当（小数5桁）に丸めて誤差を吸収する
    private static func locationKey(_ coordinate: CLLocationCoordinate2D) -> String {
        let latitude = (coordinate.latitude * 100_000).rounded() / 100_000
        let longitude = (coordinate.longitude * 100_000).rounded() / 100_000
        return "\(latitude),\(longitude)"
    }

    /// 起きる順に並べる（詳細画面のタイムラインと同じ順序）
    private func sortedByTime(_ items: [ScheduleItem]) -> [ScheduleItem] {
        items.sorted(by: ScheduleItem.chronologically)
    }

    private func formatCost(_ cost: Double) -> String {
        plan.money(cost)
    }
}
