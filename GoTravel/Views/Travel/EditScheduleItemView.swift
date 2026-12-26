import Foundation
import SwiftUI
import MapKit

// タイムスケジュールの予定編集画面（AddScheduleItemViewと同じデザイン言語）
struct EditScheduleItemView: View {
    // MARK: - Properties
    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var viewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) var colorScheme

    let plan: TravelPlan
    let daySchedule: DaySchedule
    let item: ScheduleItem

    @State private var title: String
    @State private var notes: String
    @State private var time: Date
    /// 時刻をどこの時計で読むか。入れたときのものを引き継ぐ
    @State private var timeZone: TimeZone
    /// 「前日 17:00」のように、その日からずれた時刻か（`ScheduleItem.dayShift`）
    @State private var dayShift: Int?
    /// 目的地の時間帯。日本と時差があるときだけ入る
    @State private var destinationTimeZone: TimeZone?
    /// その日の一番上に固定するか
    @State private var isPinned: Bool
    /// 共有した旅行で、この予定に参加する人。空なら全員
    @State private var participants: Set<String>
    /// 予算と実際に使った金額。外貨でも入れられる（`CurrencyCostFields`）
    @State private var costInput: CostInput
    @State private var costNote: String
    @State private var hasEndTime: Bool
    /// 終わりを読む時計。nil なら始まりと同じ（飛行機などで着いた先の時計にするとき）
    @State private var endZone: TimeZone?
    @State private var endTime: Date
    @State private var linkURL: String
    @State private var showDeleteConfirmation = false
    /// 時間帯を変えたとき、この日のほかの予定も変えるか聞く（4.4）
    @State private var showsZoneFollowUp = false
    @State private var isMove: Bool
    @State private var moveInput: MoveInput
    /// 時間未定か（3.4）と、未定のときにすぐ前に来る予定
    @State private var isUndecided: Bool
    @State private var anchorID: String?
    /// 移動の予約番号（3.4）。つないだ予約があればその番号。入れると予約として残る
    @State private var confirmationNumber: String

    // Location
    @State private var place: ScheduleEditorPlace?

    // MARK: - Initialization
    init(plan: TravelPlan, daySchedule: DaySchedule, item: ScheduleItem) {
        self.plan = plan
        self.daySchedule = daySchedule
        self.item = item

        // 名前を自動で付けた移動（「梅田 → 京都」）は空で開く。発着地を直したら名前もついてくる
        _title = State(initialValue: item.hasDefaultMoveTitle ? "" : item.title)
        // 予約の出発・到着の予定は、場所が1か所の予定として直す（乗り物・便は予約の画面で）
        _isMove = State(initialValue: item.isSingleMove)
        _moveInput = State(initialValue: item.move.map(MoveInput.init) ?? MoveInput())
        _isUndecided = State(initialValue: item.hasUndecidedTime)
        _anchorID = State(initialValue: ScheduleUndecided.anchorID(of: item.id, in: daySchedule.scheduleItems))
        _confirmationNumber = State(initialValue: item.reservationId
            .flatMap { id in plan.reservations.first { $0.id == id }?.confirmationNumber } ?? "")
        _notes = State(initialValue: item.notes ?? "")
        // 未定の予定は、時間を決めるときに前の予定と同じ分から入れ始める
        _time = State(initialValue: item.hasUndecidedTime ? ScheduleUndecided.startingTime(for: item) : item.time)
        _timeZone = State(initialValue: item.timeZone)
        _dayShift = State(initialValue: item.dayShift)
        _isPinned = State(initialValue: item.isPinned == true)
        _participants = State(initialValue: Set(item.participantIds ?? []))
        _costInput = State(initialValue: CostInput(cost: item.cost, actualCost: item.actualCost, foreign: item.foreignCost, base: plan.currencyCode))
        _costNote = State(initialValue: item.costNote ?? "")
        _hasEndTime = State(initialValue: item.endTime != nil)
        _endTime = State(initialValue: item.endTime ?? item.time.addingTimeInterval(60 * 60))
        _endZone = State(initialValue: item.endTimeZoneIdentifier.map { ScheduleClock.timeZone(identifier: $0) })
        _linkURL = State(initialValue: item.linkURL ?? "")

        _place = State(initialValue: ScheduleEditorPlace(item: item))
    }

    // MARK: - Computed
    private var canSave: Bool { isMove || !title.trimmingCharacters(in: .whitespaces).isEmpty }

    /// 予約から作った予定か。時刻・場所は予約と同じものなので、移動・時間未定には切り替えない
    private var isFromReservation: Bool { item.reservationId != nil }

    /// 移動の予約番号の欄を出すか。予約のある乗り物（電車・バス・飛行機・船）で、時間が決まっているときだけ
    private var offersReservationNumber: Bool {
        isMove && !isUndecided && (isFromReservation || Reservation.Kind(transportMode: moveInput.mode) != nil)
    }

    /// その日のほかの予定（並んでいる順）。時間未定の「入れる位置」に使う
    private var otherDayItems: [ScheduleItem] {
        let day = currentPlan.daySchedules.first { $0.id == daySchedule.id } ?? daySchedule
        return day.scheduleItems
            .filter { $0.isPinned != true && $0.id != item.id }
            .sorted(by: ScheduleItem.chronologically)
    }

    private var style: ScheduleEditorStyle {
        ScheduleEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme)
    }
    private var travelColor: Color { style.tint }
    private var textColor: Color { style.text }
    private var fieldBg: Color { style.fieldBackground }

    /// 最新の旅行（外貨のレートを読むのに使う）
    private var currentPlan: TravelPlan {
        viewModel.travelPlans.first(where: { $0.id == plan.id }) ?? plan
    }

    // MARK: - Body
    var body: some View {
        // iPad・Mac の広い画面では、入力欄を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
    }

    @ViewBuilder private var editorBody: some View {
        ZStack {
            style.background

            VStack(spacing: 0) {
                ScheduleEditorHeader(title: String(localized: "予定を編集"), dayNumber: daySchedule.dayNumber,
                                     date: plan.date(forDay: daySchedule.dayNumber), style: style) { presentationMode.wrappedValue.dismiss() }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        if !isFromReservation {
                            ScheduleEntryKindPicker(isMove: $isMove.animation(.easeInOut(duration: 0.2)), tint: travelColor)
                                .padding(.bottom, 4)
                        }
                        ScheduleTitleSection(title: $title, isMove: isMove, defaultMoveTitle: moveInput.move.defaultTitle, style: style)
                        if isMove { moveSection }
                        timeSection
                        if !isMove {
                            ScheduleLocationSection(place: $place, searchRegion: plan.placeSearchRegion, style: style)
                                // 住所を保存していなかった予定は、緯度・経度から引いて出す（保存すると残る）
                                .task { await lookUpAddressIfMissing() }
                        }
                        optionalSection
                        attachmentSection
                        deleteRow
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }

                ScheduleEditorConfirmButton(title: String(localized: "保存"), icon: "checkmark.circle.fill", isEnabled: canSave,
                                            style: style) { saveScheduleItem() }
            }
        }
        .confirmationDialog(zoneFollowUpTitle, isPresented: $showsZoneFollowUp, titleVisibility: .visible) {
            Button("ほかの予定も変える") { saveScheduleItem(changingOtherZones: true) }
            Button("この予定だけ") { saveScheduleItem(changingOtherZones: false) }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(zoneFollowUpMessage)
        }
        .alert("予定を削除しますか？", isPresented: $showDeleteConfirmation) {
            Button("キャンセル", role: .cancel) { }
            Button("削除", role: .destructive) {
                deleteScheduleItem()
            }
        } message: {
            Text("この操作は取り消せません")
        }
    }

    // MARK: - Time Section
    private var timeSection: some View {
        ScheduleEditorCard(style: style) {
            VStack(alignment: .leading, spacing: 10) {
                ScheduleEditorLabel(text: String(localized: "時間"), icon: "clock.fill", style: style)
                if !isFromReservation && isPinned == false {
                    UndecidedTimeFields(
                        isUndecided: $isUndecided,
                        anchorID: $anchorID,
                        dayItems: otherDayItems,
                        tint: travelColor,
                        textColor: textColor,
                        secondaryText: themeManager.currentTheme.secondaryText,
                        fieldBackground: fieldBg
                    )
                }

                if !isUndecided {
                ScheduleTimeField(
                    time: $time,
                    timeZone: $timeZone,
                    place: place?.coordinate,
                    dayZone: daySchedule.timeZone,
                    destination: destinationTimeZone,
                    countsRecents: plan.hasForeignTimeZones,
                    tint: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    fieldBackground: fieldBg,
                    label: isMove ? String(localized: "出発") : String(localized: "時刻")
                )
                .task { await resolveDestinationTimeZone() }

                // 翌日（1）はスイッチで切り替える。時間帯を直してずれた前日などは知らせて戻せるようにする
                if dayShift == 1 || ((dayShift ?? 0) == 0 && NextDayToggle.isCandidate(time, in: timeZone)) {
                    NextDayToggle(
                        isOn: Binding(get: { dayShift == 1 }, set: { dayShift = $0 ? 1 : nil }),
                        time: time, timeZone: timeZone,
                        tint: travelColor, textColor: textColor,
                        secondaryText: themeManager.currentTheme.secondaryText, fieldBackground: fieldBg
                    )
                } else if let label = ScheduleItem.dayShiftLabel(dayShift) {
                    dayShiftNotice(label)
                }

                ScheduleEndTimeField(
                    hasEndTime: $hasEndTime,
                    endTime: $endTime,
                    startTime: time,
                    timeZone: timeZone,
                    tint: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    fieldBackground: fieldBg,
                    endZone: $endZone,
                    zoneChoices: ScheduleClock.zoneChoices(place: nil, day: daySchedule.timeZone, destination: destinationTimeZone,
                                                           current: .current, recents: RecentTimeZones.list(), at: time),
                    countsRecents: plan.hasForeignTimeZones,
                    label: isMove ? String(localized: "到着") : String(localized: "終了時刻")
                )
                // 現地時間・日本時間を切り替えたら、終わりも同じ時:分のまま付け替える。
                // 終わりを着いた先の時計で入れているときは、終わりはそのまま
                .onChange(of: timeZone) { oldZone, newZone in
                    if let zone = endZone, zone.identifier == newZone.identifier { endZone = nil; return }
                    guard endZone == nil else { return }
                    endTime = ScheduleClock.keepingWallClock(endTime, from: oldZone, to: newZone)
                }
                }

                // 共有していて2人以上のときだけ出る
                ParticipantPicker(
                    plan: plan,
                    selected: $participants,
                    tint: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    fieldBackground: fieldBg
                )

                // 固定した予定は時刻の並びから外れて、その日の一番上に出る（時間未定とは一緒にしない）
                if !isUndecided {
                Toggle(isOn: $isPinned) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("この日の一番上に固定")
                            .font(.subheadline)
                            .foregroundColor(textColor)
                        Text("集合場所など、その日ずっと気にしたい予定に")
                            .font(.caption)
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                }
                .tint(travelColor)
                .padding(14)
                .background(fieldBg)
                .cornerRadius(AppRadius.medium)
                }
            }
        }
    }

    // MARK: - Move Section（3.4）
    private var moveSection: some View {
        ScheduleEditorCard(style: style) {
            VStack(alignment: .leading, spacing: 10) {
                ScheduleEditorLabel(text: String(localized: "移動"), icon: moveInput.mode.systemImage, style: style)
                ScheduleMoveFields(
                    input: $moveInput,
                    searchRegion: plan.placeSearchRegion,
                    tint: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    fieldBackground: fieldBg
                )
                if offersReservationNumber {
                    ReservationNumberField(number: $confirmationNumber, isLinked: isFromReservation, tint: travelColor,
                                           textColor: textColor, secondaryText: themeManager.currentTheme.secondaryText,
                                           fieldBackground: fieldBg)
                }
            }
        }
    }

    // MARK: - Optional Section
    /// 添付（3.5）。足す・外すはその場で反映する
    private var attachmentSection: some View {
        ScheduleEditorCard(style: style) {
            ScheduleAttachmentsEditor(itemId: item.id,
                                      accent: travelColor,
                                      textColor: textColor,
                                      secondaryText: themeManager.currentTheme.secondaryText,
                                      fieldBackground: fieldBg)
        }
    }

    private var optionalSection: some View {
        ScheduleEditorCard(style: style) {
            VStack(alignment: .leading, spacing: 12) {
                ScheduleEditorLabel(text: String(localized: "その他（任意）"), icon: "ellipsis.circle", style: style)

                CurrencyCostFields(
                    input: $costInput,
                    showsActual: true,
                    tripRates: currentPlan.exchangeRates,
                    baseCurrency: currentPlan.currencyCode,
                    accent: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    successColor: themeManager.currentTheme.success,
                    fieldBackground: fieldBg
                )

                // 費用のメモ（「2人分」「駐車場代込み」など）。金額の横に出す
                TextField("費用のメモ（例：2人分・〇〇カード・手数料込み）", text: $costNote)
                    .font(.subheadline)
                    .foregroundColor(textColor)
                    .padding(14)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)

                if let diff = costDifference {
                    let unit = costInput.currencyCode
                    Text(diff > 0
                         ? String(localized: "予算より \(CurrencyCatalog.format(diff, code: unit)) 多く使いました")
                         : (diff < 0 ? String(localized: "予算より \(CurrencyCatalog.format(-diff, code: unit)) 少なく済みました") : String(localized: "予算どおりです")))
                        .font(.caption)
                        .foregroundColor(diff > 0 ? themeManager.currentTheme.error : themeManager.currentTheme.success)
                }

                Divider()

                ScheduleNotesAndLinkFields(notes: $notes, linkURL: $linkURL, style: style)
            }
        }
    }

    // MARK: - Delete Row
    private var deleteRow: some View {
        Button(action: { showDeleteConfirmation = true }) {
            HStack(spacing: 6) {
                Image(systemName: "trash")
                Text("この予定を削除")
            }
            .font(.subheadline.weight(.medium))
            .foregroundColor(themeManager.currentTheme.error)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(themeManager.currentTheme.error.opacity(0.08))
            )
        }
        // セクションが区切り線だけになったぶん、削除は少し離す
        .padding(.top, 24)
    }

    // MARK: - 時間帯を変えたとき（4.4）

    /// 時間帯を変えたか。時刻のない予定や、同じ時計の言いかえ（日本と東京など）は変えたうちに入れない
    private var changedZone: (from: TimeZone, to: TimeZone)? {
        guard !isUndecided, !ScheduleClock.showsSameTime(item.timeZone, timeZone, at: time) else { return nil }
        return (item.timeZone, timeZone)
    }

    /// 元の時間帯で入っている、この日のほかの予定
    private var otherItemsInOldZone: [ScheduleItem] {
        guard let change = changedZone else { return [] }
        return currentPlan.scheduleItems(onDay: daySchedule.dayNumber, shownIn: change.from, except: item.id)
    }

    private func zoneName(_ zone: TimeZone) -> String {
        ScheduleClock.isForeign(zone, at: time) ? ScheduleClock.cityName(of: zone) : ScheduleClock.referenceName
    }

    private var zoneFollowUpTitle: String {
        guard let change = changedZone else { return "" }
        return String(localized: "この日のほかの予定も\(zoneName(change.to))の時間帯にしますか？")
    }

    private var zoneFollowUpMessage: String {
        guard let change = changedZone else { return "" }
        return String(localized: "\(zoneName(change.from))の時間帯で入っている予定が\(otherItemsInOldZone.count)件あります。変える場合も、時刻の数字はそのままです。")
    }

    /// 保存。時間帯を変えていて、この日に元の時間帯の予定がほかにもあれば、先に変えるか聞く
    private func saveScheduleItem() {
        if changedZone != nil, !otherItemsInOldZone.isEmpty {
            showsZoneFollowUp = true
            return
        }
        saveScheduleItem(changingOtherZones: false)
    }

    private func saveScheduleItem(changingOtherZones: Bool) {
        guard let userId = authVM.userId else { return }

        let updatedItem = createUpdatedItem()
        var updatedPlan = updatePlanWithItem(updatedItem)
        if changingOtherZones, let change = changedZone {
            updatedPlan = updatedPlan.changingZone(ofItemsOnDay: daySchedule.dayNumber, from: change.from, to: change.to,
                                                   except: updatedItem.id)
        }
        // 外貨のレートは旅行ごとに1つ（支払いだけのレートにしたものは除く）。この予定で入れたレートに、同じ通貨の費用をすべて揃える
        if let foreign = updatedItem.foreignCost, let rate = foreign.rate, !foreign.hasCustomRate {
            updatedPlan.setExchangeRate(rate, for: foreign.currencyCode)
        }
        // 予約から作った予定なら、直した内容を予約にも戻す（時刻・場所・名前と、金額）。
        // どちらの画面で直しても、同じ予約は同じ内容に見えるようにする
        if let reservationId = updatedItem.reservationId {
            updatedPlan.syncReservationFromItinerary(editedItem: updatedItem, reservationId: reservationId)
            // 移動の予約番号（3.4）を行程の側から直したとき
            if updatedItem.isMove {
                updatedPlan.setConfirmationNumber(confirmationNumber, forReservation: reservationId)
            }
        } else if offersReservationNumber,
                  !confirmationNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // 移動に予約番号を入れたら、予約として残す（予約の一覧にも入り、この予定とつながる）
            updatedPlan.makeReservation(fromMoveItemID: updatedItem.id, confirmationNumber: confirmationNumber)
        }

        viewModel.update(updatedPlan, userId: userId)
        presentationMode.wrappedValue.dismiss()
    }

    /// 時間帯を直したときに日付をまたいだ予定の知らせ。その日の時刻に戻せる
    private func dayShiftNotice(_ label: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar.badge.clock")
                .foregroundColor(travelColor.opacity(0.8))
            Text("Day \(daySchedule.dayNumber) の\(label)の時刻として入っています")
                .font(.caption)
                .foregroundColor(themeManager.currentTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("この日にする") {
                withAnimation(.easeInOut(duration: 0.2)) { dayShift = nil }
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(travelColor)
        }
        .padding(12)
        .background(fieldBg)
        .cornerRadius(AppRadius.medium)
    }

    /// 目的地が海外なら、現地時間・日本時間の切り替えを出す。
    /// 予定がどちらの時計で入っているかは変えない
    private func resolveDestinationTimeZone() async {
        guard destinationTimeZone == nil,
              let zone = await DestinationTimeZoneService.shared.timeZone(for: plan),
              ScheduleClock.isForeign(zone, at: time) else { return }
        destinationTimeZone = zone
    }

    private func createUpdatedItem() -> ScheduleItem {
        let costs = costInput.result
        RecentTimeZones.record(timeZone)

        var updated = ScheduleItem(
            id: item.id,
            time: time,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            location: place?.name?.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: place?.latitude,
            longitude: place?.longitude,
            cost: costs.cost,
            actualCost: costs.actualCost,
            linkURL: linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : linkURL.trimmingCharacters(in: .whitespacesAndNewlines),
            // 予約から作った予定は、予約とのつながりを保つ。
            // 以前はここで落としていたため、編集すると予約側のトグルや削除が効かなくなっていた
            reservationId: item.reservationId,
            timeZoneIdentifier: timeZone.identifier,
            // 外したときは nil に戻す（固定したことの無い予定と同じ形にする）
            isPinned: isPinned ? true : nil,
            participantIds: SharedMembers.normalizedParticipants(participants, members: plan.sharedWith),
            foreignCost: costs.foreign,
            // 予約から作った予定のどの部分か（出発・到着など）を保つ
            reservationPart: item.reservationPart,
            costNote: costNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : costNote.trimmingCharacters(in: .whitespacesAndNewlines),
            endTime: hasEndTime && !isUndecided ? ScheduleItem.endTime(hourAndMinuteOf: endTime, after: time, in: timeZone, endZone: endZone) : nil,
            endTimeZoneIdentifier: hasEndTime && !isUndecided ? endZone?.identifier : nil,
            address: place?.address,
            // 「前日 17:00」のように日をまたいで直した予定は、そのずれを保つ
            dayShift: isUndecided ? nil : dayShift
        )
        // 移動（3.4）：名前が無ければ「梅田 → 京都」にし、場所には出発地を入れる。予定に戻したら外す
        if isMove {
            updated.apply(move: moveInput.move, title: title)
        }
        updated.isTimeUndecided = isUndecided ? true : nil
        // 予約の出発・到着の予定は、乗り物・便を残す（予約から来るもの）
        if item.isRouteLeg { updated.move = item.move }
        // この画面で直さない項目は、そのまま残す（割り勘で決めた払った人・割り勘する人・金額、次の予定までの移動手段）
        updated.paidBy = item.paidBy
        updated.splitWith = item.splitWith
        updated.splitAmounts = item.splitAmounts
        updated.prepaid = item.prepaid
        updated.transportToNext = item.transportToNext
        return updated
    }

    /// 実績 - 予算。どちらかが未入力なら比較しない
    private var costDifference: Double? {
        guard let budget = costInput.amount, let actual = costInput.actualAmount else { return nil }
        return actual - budget
    }

    private func updatePlanWithItem(_ updatedItem: ScheduleItem) -> TravelPlan {
        // viewModelから常に最新のplanを取得（古いスナップショットで他の変更を潰さない）
        var updatedPlan = viewModel.travelPlans.first(where: { $0.id == plan.id }) ?? plan

        if let dayIndex = updatedPlan.daySchedules.firstIndex(where: { $0.id == daySchedule.id }) {
            if updatedItem.hasUndecidedTime {
                // 時間未定（3.4）：選んだ予定のすぐ後ろに並ぶ位置を付け直す
                updatedPlan.daySchedules[dayIndex].scheduleItems = ScheduleUndecided.inserting(
                    updatedItem, after: anchorID, into: updatedPlan.daySchedules[dayIndex].scheduleItems)
            } else if let itemIndex = updatedPlan.daySchedules[dayIndex].scheduleItems.firstIndex(where: { $0.id == item.id }) {
                updatedPlan.daySchedules[dayIndex].scheduleItems[itemIndex] = updatedItem
            }
        }

        return updatedPlan
    }

    private func deleteScheduleItem() {
        guard let userId = authVM.userId else { return }

        var updatedPlan = viewModel.travelPlans.first(where: { $0.id == plan.id }) ?? plan
        if let dayIndex = updatedPlan.daySchedules.firstIndex(where: { $0.id == daySchedule.id }) {
            updatedPlan.daySchedules[dayIndex].scheduleItems.removeAll(where: { $0.id == item.id })
        }

        viewModel.update(updatedPlan, userId: userId)
        ScheduleAttachmentStore.shared.removeAll(for: [item.id])
        presentationMode.wrappedValue.dismiss()
    }

    /// 住所を持っていない予定（2.9 までに作ったもの）の住所を、緯度・経度から引く
    private func lookUpAddressIfMissing() async {
        guard let current = place, current.address == nil, let coordinate = current.coordinate else { return }
        let address = await AddressLookup.address(latitude: coordinate.latitude, longitude: coordinate.longitude)
        // 引いている間に場所を選び直していたら、上書きしない
        guard place == current else { return }
        place?.address = address
    }
}
