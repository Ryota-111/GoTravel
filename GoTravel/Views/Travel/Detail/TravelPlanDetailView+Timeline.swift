import Foundation
import SwiftUI
import WeatherKit
import MapKit
import CoreLocation
import UIKit

// 旅行計画の詳細のうち、予定1件の行（タイムライン）（4.4.1 で `TravelPlanDetailView.swift` から分けた。中身は同じ）
extension TravelPlanDetailView {

    /// 移動の予定の中身（3.4）。1行目に乗り物と便・のりば・座席、2行目に発着地と「案内」。
    /// 名前が自動の「梅田 → 京都」なら、発着地は名前と同じなので出さない（案内だけ残す）
    @ViewBuilder
    func moveSummary(_ move: ScheduleMove, item: ScheduleItem) -> some View {
        HStack(spacing: 5) {
            Image(systemName: move.transportMode.systemImage)
                .font(.system(size: 11, weight: .semibold))
            Text(move.detailText ?? move.transportMode.title)
                .scaledFont(12, weight: .semibold)
                .lineLimit(2)
        }
        .foregroundColor(scheduleAccentColor)
        .accessibilityElement(children: .combine)

        // 予約の出発・到着の予定は、場所の行（その予定の1か所と「案内」）を今までどおり出す
        let route = item.hasDefaultMoveTitle || item.isRouteLeg ? nil : move.routeText
        if !item.isRouteLeg, route != nil || move.navigationPlace != nil {
            HStack(spacing: 4) {
                if let route {
                    Text(route)
                        .scaledFont(12)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                if let place = move.navigationPlace, let lat = place.latitude, let lng = place.longitude {
                    Button(action: {
                        navigationTarget = MapDestination(name: place.name,
                                                          coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng))
                    }) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(.system(size: 10))
                            Text("案内")
                                .scaledFont(11, weight: .semibold)
                        }
                        .foregroundColor(themeManager.currentTheme.info)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(themeManager.currentTheme.info.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(place.name)へ案内")
                }
            }
        }
    }

    /// 予定の場所の、iOS の場所カードを開く。名前で施設を探し、見つからなければ座標だけのカードにする
    /// 経路案内を Google マップにしている人には、Google マップでその場所のページを開く（3.8）
    func openPlaceCard(for item: ScheduleItem) {
        guard let latitude = item.latitude, let longitude = item.longitude,
              resolvingPlaceItemID == nil else { return }
        // Google マップ・NAVER Map（4.4）にしている人は、そのアプリで場所のページを開く
        let destination = MapDestination(name: item.location ?? item.title,
                                         coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        if let url = MapNavigator.placeURL(for: destination, in: MapNavigator.preference) {
            UIApplication.shared.open(url)
            return
        }
        resolvingPlaceItemID = item.id
        Task {
            let found = await PlaceCardResolver.mapItem(
                name: item.location ?? item.title,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            )
            resolvingPlaceItemID = nil
            placeCardItem = found
        }
    }

    func deleteScheduleItem(_ item: ScheduleItem, from plan: TravelPlan) {
        var updatedPlan = plan
        // 予定が入っている日から消す。前の日から続く予定（3.3）は、選んでいる日とは違う日に入っている
        for dayIndex in updatedPlan.daySchedules.indices {
            updatedPlan.daySchedules[dayIndex].scheduleItems.removeAll { $0.id == item.id }
        }
        if let userId = authVM.userId {
            viewModel.update(updatedPlan, userId: userId)
            ScheduleAttachmentStore.shared.removeAll(for: [item.id])
        }
    }

    /// タイムラインの1行の状態。
    /// 過ぎた・次の1件・これから、の3つは**その日が今日のときだけ**意味を持つ。
    /// 明日の日程を開いているときに「次の1件」を光らせると嘘になるので、
    /// 今日以外は全部 `flat` にする
    enum TimelineRowState {
        case past, now, future, flat
    }

    /// 次に控えている1件の位置。今日でなければ nil
    func nextItemIndex(in items: [ScheduleItem], dayDate: Date) -> Int? {
        guard Calendar.current.isDateInToday(dayDate) else { return nil }

        let now = Date()

        // 項目の時刻は日付を持たないため、時刻だけで比べる。
        // **予定ごとの時計で比べる。** パリの予定をパリの今と比べないと、
        // 日本時間の今と比べて「次の1件」が8時間ずれる
        // 時間未定の予定（3.4）は「いま」にしない。
        // 始まっていて終わっていない予定を「いま」にする（4.4。以前は次に始まる予定だった）
        return ScheduleNowPointer.currentIndex(items.map { item in
            let shift = (item.dayShift ?? 0) * 24 * 60
            let start = item.minutesOfDay + shift
            return ScheduleNowPointer.Slot(
                start: item.hasUndecidedTime ? nil : start,
                end: item.endTime.map { ScheduleClock.minutesOfDay($0, in: item.timeZone) + shift },
                now: ScheduleClock.minutesOfDay(now, in: item.timeZone))
        })
    }

    func rowState(index: Int, nowIndex: Int?) -> TimelineRowState {
        guard let nowIndex else { return .flat }
        if index < nowIndex { return .past }
        if index == nowIndex { return .now }
        return .future
    }

    /// - Parameter arrival: 前の日に始まって、この日に着く予定として出す（3.3）。時刻の列は着く時刻にする
    func timelineItemView(item: ScheduleItem, isLast: Bool, plan: TravelPlan, state: TimelineRowState,
                                  arrival: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 0) {
            // 時刻は塗りつぶさず、等幅で右に揃える。
            // カプセルで塗ると1行ごとに色の面ができて、レールが読めなくなる
            VStack(alignment: .trailing, spacing: 1) {
              if arrival, let endTime = item.endTime {
                // 「前日 22:00〜」の下に、着く時刻を大きく出す
                Text("\(item.endDayOffset == 1 ? "前日" : "\(item.endDayOffset)日前") \(item.timeText)〜")
                    .scaledFont(9, weight: .bold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(ScheduleClock.timeText(endTime, in: item.endTimeZone))
                    .scaledFont(13, weight: .bold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let label = item.arrivalZoneLabel {
                    Text(label)
                        .scaledFont(9, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
              } else {
                // 時間帯を直して日付をまたいだ予定（「前日 17:00」）
                if let shift = item.dayShiftLabel {
                    Text(shift)
                        .scaledFont(9, weight: .bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Text(item.timeText)
                    .scaledFont(13, weight: .bold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                // 時差をまたぐ移動は、それぞれの時刻がどこの時計かを添える（「パリ発」「ドーハ着」）
                if let departure = item.departureZoneLabel {
                    Text(departure)
                        .scaledFont(9, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                // 終わりの時刻があれば、始まりの下に小さく添える（次の予定までの間が分かる）
                if let endText = item.endTimeColumnText {
                    Text(endText)
                        .scaledFont(11, weight: .semibold)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .opacity(0.75)
                }
                if let arrival = item.arrivalZoneLabel {
                    Text(arrival)
                        .scaledFont(9, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                // 見ている人の時計と違う予定だけ、どこの時刻かを添える
                if !item.crossesTimeZones, let zoneLabel = item.zoneLabel(destination: destinationTimeZone) {
                    Text(zoneLabel)
                        .scaledFont(9, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
              }
            }
            .foregroundColor(state == .past
                             ? themeManager.currentTheme.secondaryText.opacity(0.6)
                             : themeManager.currentTheme.secondaryText)
            .frame(width: 46, alignment: .trailing)
            .padding(.top, 1)

            // レール。点と点をつなぎ、過ぎた区間だけ色が入る
            VStack(spacing: 0) {
                timelineDot(state: state)

                // 次の予定までの移動手段を決めていれば、ここから線の種類を変える（3.2）
                if !isLast {
                    TransportRailSegment(
                        // 着く予定の「次の予定までの移動手段」は、始まった日の次の予定へのものなので使わない
                        mode: arrival ? nil : item.timelineTransportMode,
                        tint: scheduleAccentColor,
                        railColor: state == .past
                            ? scheduleAccentColor.opacity(0.4)
                            : themeManager.currentTheme.secondaryText.opacity(0.18),
                        isPast: state == .past
                    )
                }
            }
            .frame(width: 12)
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .padding(.top, 3)

            // 次に控えている1件だけ面を起こして、タイムラインの視点にする
            HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title)
                    .scaledFont(16, weight: state == .now ? .bold : .semibold)
                    .foregroundColor(state == .past ? themeManager.currentTheme.secondaryText : accentColor)

                // 移動（3.4）：乗り物と便・のりば・座席。名前を自分で付けたときは発着地も
                if let move = item.move {
                    moveSummary(move, item: item)
                }

                // 全員の時間軸を見ているときだけ、全員のものでない予定に参加する人を添える
                if memberFilter == nil, let label = participantLabel(item, plan: plan) {
                    Label(label, systemImage: "person.fill")
                        .scaledFont(11, weight: .semibold)
                        .foregroundColor(scheduleAccentColor)
                        .lineLimit(1)
                }

                if !item.isSingleMove, let location = item.location, !location.isEmpty {
                    HStack(spacing: 4) {
                        if item.latitude != nil && item.longitude != nil {
                            // 場所の名前を押すと場所カード（写真・営業時間など。3.3）。
                            // 行を押しても開くが、それだけでは押せることが分からないので、名前をリンクの形にする
                            Button(action: { openPlaceCard(for: item) }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "mappin.circle.fill")
                                        .font(.system(size: 12))
                                    Text(location)
                                        .scaledFont(13, weight: .semibold)
                                        .lineLimit(1)
                                    if resolvingPlaceItemID == item.id {
                                        ProgressView()
                                            .controlSize(.mini)
                                    } else {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                }
                                .foregroundColor(scheduleAccentColor)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(location)
                            .accessibilityHint("押すと、場所の写真や営業時間を見られます")

                            Spacer()
                            Button(action: {
                                if let lat = item.latitude, let lng = item.longitude {
                                    navigationTarget = MapDestination(
                                        name: item.location ?? item.title,
                                        coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)
                                    )
                                }
                            }) {
                                HStack(spacing: 3) {
                                    Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                        .font(.system(size: 10))
                                    Text("案内")
                                        .scaledFont(11, weight: .semibold)
                                }
                                .foregroundColor(themeManager.currentTheme.info)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(themeManager.currentTheme.info.opacity(0.12))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.borderless)
                        } else {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(scheduleAccentColor.opacity(0.7))
                            Text(location)
                                .scaledFont(12)
                                .foregroundColor(themeManager.currentTheme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                }

                // 実績が入っているときは予算と並べる。
                // 金額が2つ並ぶので、どちらか分かるよう「予算」と明示する
                if (item.cost ?? 0) > 0 || item.actualCost != nil || item.costNote != nil {
                    HStack(spacing: 10) {
                        if let cost = item.cost, cost > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: plan.usesYen ? "yensign.circle" : "banknote")
                                    .font(.system(size: 11))
                                Text(item.actualCost == nil ? plan.money(cost) : String(localized: "予算 \(plan.money(cost))"))
                                    .scaledFont(12)
                            }
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                        }

                        if let actualCost = item.actualCost {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                Text("実績 \(plan.money(actualCost))")
                                    .scaledFont(12, weight: .semibold)
                            }
                            .foregroundColor(themeManager.currentTheme.info)
                        }

                        if let costNote = item.costNote {
                            Text(costNote)
                                .scaledFont(12)
                                .foregroundColor(themeManager.currentTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // メモは全部の行を出す。駐車場や集合場所のように、何行かに分けて
                // 書いた情報を現地で見るため（2行で切っていたら続きが見えなかった）
                if let notes = item.notes, !notes.isEmpty {
                    Text(notes)
                        .scaledFont(12)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // 入力できるのに表示先が無く、開く手段がなかったため追加
                if let linkURL = item.linkURL {
                    LinkChip(rawURL: linkURL, tint: themeManager.currentTheme.info)
                }

                // 添付（3.5）。押すとその場で開く
                ScheduleAttachmentChips(itemId: item.id, tint: themeManager.currentTheme.info)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 場所カード（3.3）は、場所の名前とピンを押したときだけ開く（行のどこを押しても開くと、
            // スクロールしようとして触れただけで開いてしまうため。3.4）

            // 編集・削除メニュー。選択中はチェックに替える
            if isSelectingItems {
                let isSelected = selectedItemIDs.contains(item.id)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundColor(isSelected
                                     ? themeManager.currentTheme.error
                                     : themeManager.currentTheme.secondaryText.opacity(0.5))
                    .padding(.top, 13)
                    .accessibilityLabel(isSelected ? String(localized: "選択中") : String(localized: "未選択"))
            } else {
            Menu {
                Button {
                    editingItem = item
                } label: {
                    Label("編集", systemImage: "pencil")
                }
                // その日ずっと気にしたい予定（集合場所など）を、時刻の並びから外して上に出す。
                // 前の日から続く予定は、固定すると始まった日のほうに付くので出さない
                if !arrival {
                    Button {
                        togglePin(item, in: plan)
                    } label: {
                        Label("一番上に固定", systemImage: "pin")
                    }
                }
                // 行けなかった場所を次の日に回す（3.5、ご要望から）。予約から作った予定は予約の画面で直す
                if !arrival && item.canMoveToAnotherDay {
                    moveToDayMenu(itemIDs: [item.id], plan: plan)
                }
                // 「線だけ」にした区間は間の行に印が無いので、ここからも選び直せるようにする（4.3）
                if !arrival && !isLast && item.showsPlainTimelineLine {
                    Menu {
                        TransportMenuContent(selected: nil, isPlainLine: true,
                                             onSelectLine: plainLineAction(after: item, in: plan)) { mode in
                            setTransport(mode, after: item, in: plan)
                        }
                    } label: {
                        Label("次の予定までの移動手段", systemImage: "arrow.down")
                    }
                }
                // 同じ中身を何度も入れずに済むように（3.8、ご要望から）
                if !arrival {
                    duplicateMenu(item: item, plan: plan)
                }
                // 日程の場所を、そのまま場所保存の「行きたい」「行った」に（3.9、ご要望から）
                if !arrival {
                    saveToPlacesMenu(item: item, plan: plan)
                }
                Button(role: .destructive) {
                    deleteScheduleItem(item, from: plan)
                } label: {
                    Label("削除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 18))
                    .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.5))
                    .padding(.top, 14)
            }
            }
            }
            .padding(.horizontal, state == .now ? 12 : 0)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous)
                    .fill(state == .now ? AnyShapeStyle(timelineCardSurface) : AnyShapeStyle(Color.clear))
                    .shadow(
                        color: state == .now && colorScheme != .dark ? Color.black.opacity(0.08) : .clear,
                        radius: 13,
                        x: 0,
                        y: 5
                    )
            )
        }
        .padding(.horizontal, 4)
    }
}
