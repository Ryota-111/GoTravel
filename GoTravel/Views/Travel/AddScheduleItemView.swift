import Foundation
import SwiftUI
import MapKit

struct AddScheduleItemView: View {
    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var viewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) var colorScheme

    let plan: TravelPlan
    let dayNumber: Int
    /// 行きたい場所から「予定に入れる」で開いたとき、その場所を入れておく（3.1）
    var prefillPlace: WishPlace? = nil

    @State private var title = ""
    @State private var time = Date()
    /// 日付をまたぐ予定（翌日の時刻）にするか（3.2）
    @State private var isNextDay = false
    /// 時刻をどこの時計で入れるか。海外の旅行では現地の時計から始める
    @State private var timeZone: TimeZone = .current
    /// 目的地の時間帯。日本と時差があるときだけ入る
    @State private var destinationTimeZone: TimeZone?
    /// 入れ始める時計を決めたか（その日の時間帯か、目的地か）
    @State private var didSetInitialZone = false
    /// 共有した旅行で、この予定に参加する人。空なら全員
    @State private var participants: Set<String> = []
    /// 費用。外貨でも入れられる（`CurrencyCostFields`）
    @State private var costInput = CostInput()
    @State private var costNote = ""
    @State private var hasEndTime = false
    /// 終わりを読む時計。nil なら始まりと同じ（飛行機などで着いた先の時計にするとき）
    @State private var endZone: TimeZone?
    @State private var endTime = Date()
    @State private var notes = ""
    @State private var linkURL = ""
    /// これから作る予定の id。添付（3.5）は保存より先に足すので、先に決めておく
    @State private var draftItemId = UUID().uuidString
    @State private var didAddItem = false
    @State private var isMove = false
    @State private var moveInput = MoveInput()
    /// 時間未定にするか（3.4）。未定のときは時刻の代わりに「入れる位置」を選ぶ
    @State private var isUndecided = false
    /// 未定の予定のすぐ前に来る予定。nil ならいちばん前。はじめはその日のいちばん後ろ
    @State private var anchorID: String?
    @State private var didSetAnchor = false
    /// 移動の予約番号（3.4）。入れると予約として残る
    @State private var confirmationNumber = ""

    // Location
    /// 旅程の文章から取り込む（4.0）。入れた件数（入れたら、この画面も閉じる）
    @State private var showsItineraryImport = false
    @State private var importedCount = 0
    /// 読み取りは Travory Pro（予約メールの読み取りと同じ）。買えたらそのまま取り込みを開く
    @ObservedObject private var proStore = ProStore.shared
    /// 「AI と一緒に作る」（4.0）。貼った AI の返事は、閉じたあと取り込みの画面に渡す
    @State private var showsAIAssist = false
    @State private var aiReply: String?
    @State private var place: ScheduleEditorPlace?

    // MARK: - Computed
    var dayDate: Date {
        Calendar.current.date(byAdding: .day, value: dayNumber - 1, to: plan.startDate) ?? plan.startDate
    }

    /// 移動は名前が無くても足せる（「梅田 → 京都」を名前にする）
    private var canAdd: Bool { isMove || !title.trimmingCharacters(in: .whitespaces).isEmpty }

    /// その日の予定（並んでいる順）。時間未定の「入れる位置」に使う
    private var dayItems: [ScheduleItem] {
        currentPlan.timelineScheduleItems(onDay: dayNumber)
    }

    private var style: ScheduleEditorStyle {
        ScheduleEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme)
    }
    private var travelColor: Color { style.tint }
    private var textColor: Color { style.text }
    private var fieldBg: Color { style.fieldBackground }

    // MARK: - Body
    var body: some View {
        // iPad・Mac の広い画面では、入力欄を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
            // 作らずに閉じたら、この画面で足した添付を片付ける（どの予定にも付かないまま残るため）
            .onDisappear {
                if !didAddItem {
                    ScheduleAttachmentStore.shared.removeAll(for: [draftItemId])
                }
            }
    }

    @ViewBuilder private var editorBody: some View {
        ZStack {
            style.background

            VStack(spacing: 0) {
                ScheduleEditorHeader(title: String(localized: "予定を追加"), dayNumber: dayNumber,
                                     date: dayDate, style: style) { presentationMode.wrappedValue.dismiss() }

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 旅程の取り込みの入口はこれ1つ（AI に頼むのも、もうある返事を貼るのもここから）
                        aiAssistButton
                            .padding(.bottom, 12)
                        ScheduleEntryKindPicker(isMove: $isMove.animation(.easeInOut(duration: 0.2)), tint: travelColor)
                            .padding(.bottom, 4)
                        ScheduleTitleSection(title: $title, isMove: isMove, defaultMoveTitle: moveInput.move.defaultTitle, style: style)
                        if isMove { moveSection }
                        timeSection
                        if !isMove {
                            ScheduleLocationSection(place: $place, searchRegion: plan.placeSearchRegion, style: style)
                        }
                        optionalSection
                        attachmentSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }

                ScheduleEditorConfirmButton(title: String(localized: "追加"), icon: "plus.circle.fill", isEnabled: canAdd,
                                            style: style, action: addScheduleItem)
            }
        }
        .sheet(isPresented: $showsItineraryImport, onDismiss: {
            // 取り込んだら、予定を1つ足す画面も閉じる（日程に戻って入った予定を見られるように）
            if importedCount > 0 { presentationMode.wrappedValue.dismiss() }
        }) {
            ItineraryImportView(plan: plan, defaultDay: dayNumber,
                                initialText: aiReply.flatMap { $0.isEmpty ? nil : $0 }) { count in importedCount = count }
                .environmentObject(viewModel)
                .environmentObject(authVM)
        }
        .sheet(isPresented: $showsAIAssist, onDismiss: {
            // 返事を貼ったら、取り込みの画面へ。読み取りは端末の中だけで済み、お金がかからないので無料（4.0.1）
            guard aiReply != nil else { return }
            showsItineraryImport = true
        }) {
            AIPlanAssistView(plan: plan) { reply in aiReply = reply }
        }
        .onAppear(perform: applyPrefill)
        .onAppear {
            guard !didSetAnchor else { return }
            didSetAnchor = true
            anchorID = dayItems.last?.id
        }
    }

    // MARK: - 旅程の文章から取り込む（4.0）

    /// ChatGPT などで作った旅程の文章から、まとめて予定を入れる。
    /// 「ChatGPT で組んだ予定を反映できるようにしてほしい」とご要望をいただいた
    /// 条件を選んで ChatGPT や Claude に貼るお願いの文を作り、返事を取り込む（4.0）。
    /// お願いの文を作るのも、返事の取り込みも無料（4.0.1 から）
    private var aiAssistButton: some View {
        Button {
            aiReply = nil
            showsAIAssist = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16))
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI と一緒に作る")
                        .scaledFont(15, weight: .semibold)
                    Text("条件を選んで AI に頼み、返事を貼るだけで日ごとの予定に入れられます")
                        .font(.caption2)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            .foregroundColor(themeManager.currentTheme.tintedLabel(on: fieldBg))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(travelColor.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Time Section
    private var timeSection: some View {
        ScheduleEditorCard(style: style) {
            VStack(alignment: .leading, spacing: 10) {
                ScheduleEditorLabel(text: String(localized: "時間"), icon: "clock.fill", style: style)
                UndecidedTimeFields(
                    isUndecided: $isUndecided,
                    anchorID: $anchorID,
                    dayItems: dayItems,
                    tint: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    fieldBackground: fieldBg
                )

                if !isUndecided {
                ScheduleTimeField(
                    time: $time,
                    timeZone: $timeZone,
                    place: place?.coordinate,
                    dayZone: dayTimeZone,
                    destination: destinationTimeZone,
                    countsRecents: plan.hasForeignTimeZones,
                    tint: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    fieldBackground: fieldBg,
                    label: isMove ? String(localized: "出発") : String(localized: "時刻")
                )
                .task { await resolveDestinationTimeZone() }

                if isNextDay || NextDayToggle.isCandidate(time, in: timeZone) {
                    NextDayToggle(isOn: $isNextDay, time: time, timeZone: timeZone, tint: travelColor, textColor: textColor,
                                  secondaryText: themeManager.currentTheme.secondaryText, fieldBackground: fieldBg)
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
                    zoneChoices: ScheduleClock.zoneChoices(place: nil, day: dayTimeZone, destination: destinationTimeZone,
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
                // 予約のある乗り物で、時間が決まっているときだけ
                if !isUndecided, Reservation.Kind(transportMode: moveInput.mode) != nil {
                    ReservationNumberField(number: $confirmationNumber, isLinked: false, tint: travelColor,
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
            ScheduleAttachmentsEditor(itemId: draftItemId,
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
                    tripRates: currentPlan.exchangeRates,
                    baseCurrency: currentPlan.currencyCode,
                    accent: travelColor,
                    textColor: textColor,
                    secondaryText: themeManager.currentTheme.secondaryText,
                    fieldBackground: fieldBg
                )
                .onAppear(perform: preselectTripCurrency)

                // 費用のメモ（「2人分」「駐車場代込み」など）。金額の横に出す
                TextField("費用のメモ（例：2人分・〇〇カード・手数料込み）", text: $costNote)
                    .font(.subheadline)
                    .foregroundColor(textColor)
                    .padding(14)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)

                Divider()

                ScheduleNotesAndLinkFields(notes: $notes, linkURL: $linkURL, style: style)
            }
        }
    }

    /// その日の時間帯（決めてあれば）
    private var dayTimeZone: TimeZone? {
        (viewModel.travelPlans.first(where: { $0.id == plan.id }) ?? plan).dayTimeZone(dayNumber)
    }

    /// 入れ始める時計を決める。その日の時間帯を決めてあればそれ、無ければ目的地が海外なら現地の時計。
    /// 時:分は変えないので、開いた直後に入力欄の時刻が動いて見えることはない
    private func resolveDestinationTimeZone() async {
        if !didSetInitialZone, let dayZone = dayTimeZone {
            didSetInitialZone = true
            time = ScheduleClock.keepingWallClock(time, from: timeZone, to: dayZone)
            timeZone = dayZone
        }
        guard destinationTimeZone == nil,
              let zone = await DestinationTimeZoneService.shared.timeZone(for: plan),
              ScheduleClock.isForeign(zone, at: dayDate) else { return }
        destinationTimeZone = zone
        guard !didSetInitialZone else { return }
        didSetInitialZone = true
        time = ScheduleClock.keepingWallClock(time, from: timeZone, to: zone)
        timeZone = zone
    }

    // MARK: - Add Action（即時保存）
    private func addScheduleItem() {
        guard let userId = authVM.userId else { return }

        // viewModelから常に最新のplanを取得（古いスナップショットを使わない）
        let basePlan = viewModel.travelPlans.first(where: { $0.id == plan.id }) ?? plan
        let costs = costInput.result
        RecentTimeZones.record(timeZone)

        var newItem = ScheduleItem(
            time: time,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            location: place?.name,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: place?.latitude,
            longitude: place?.longitude,
            cost: costs.cost,
            linkURL: linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : linkURL.trimmingCharacters(in: .whitespacesAndNewlines),
            timeZoneIdentifier: timeZone.identifier,
            participantIds: SharedMembers.normalizedParticipants(participants, members: basePlan.sharedWith),
            foreignCost: costs.foreign,
            costNote: costNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : costNote.trimmingCharacters(in: .whitespacesAndNewlines),
            endTime: hasEndTime && !isUndecided ? ScheduleItem.endTime(hourAndMinuteOf: endTime, after: time, in: timeZone, endZone: endZone) : nil,
            endTimeZoneIdentifier: hasEndTime && !isUndecided ? endZone?.identifier : nil,
            address: place?.address,
            // 日付をまたぐ予定は、その日の最後に「翌日 0:30」と並べる（3.2）
            dayShift: isNextDay && !isUndecided ? 1 : nil,
            // 割り勘（3.1）：共有した旅行で金額を入れたら、入れた人が払ったことにする（費用の画面で直せる）
            paidBy: basePlan.isShared && (costs.cost ?? 0) > 0 ? userId : nil
        )
        newItem.id = draftItemId
        // 移動（3.4）：名前が無ければ「梅田 → 京都」にし、場所には出発地を入れる
        if isMove {
            newItem.apply(move: moveInput.move, title: title)
        }

        var updatedPlan = basePlan
        if updatedPlan.daySchedules.firstIndex(where: { $0.dayNumber == dayNumber }) == nil {
            updatedPlan.daySchedules.append(DaySchedule(dayNumber: dayNumber, date: dayDate, scheduleItems: []))
            updatedPlan.daySchedules.sort { $0.dayNumber < $1.dayNumber }
        }
        if let dayIndex = updatedPlan.daySchedules.firstIndex(where: { $0.dayNumber == dayNumber }) {
            if isUndecided {
                // 時間未定（3.4）：選んだ予定のすぐ後ろに並ぶ位置を付けて入れる
                updatedPlan.daySchedules[dayIndex].scheduleItems = ScheduleUndecided.inserting(
                    newItem, after: anchorID, into: updatedPlan.daySchedules[dayIndex].scheduleItems)
            } else {
                updatedPlan.daySchedules[dayIndex].scheduleItems.append(newItem)
            }
        }

        // 外貨のレートは旅行ごとに1つ（支払いだけのレートにしたものは除く）。この予定で入れたレートに、同じ通貨の費用をすべて揃える
        if let foreign = newItem.foreignCost, let rate = foreign.rate, !foreign.hasCustomRate {
            updatedPlan.setExchangeRate(rate, for: foreign.currencyCode)
        }
        // 移動に予約番号を入れたら、予約としても残す（予約の一覧に入り、この予定とつながる）
        if isMove, !isUndecided, !confirmationNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updatedPlan.makeReservation(fromMoveItemID: newItem.id, confirmationNumber: confirmationNumber)
        }

        viewModel.update(updatedPlan, userId: userId)
        didAddItem = true
        presentationMode.wrappedValue.dismiss()
    }

    /// 最新の旅行（外貨のレートを読むのに使う）
    private var currentPlan: TravelPlan {
        viewModel.travelPlans.first(where: { $0.id == plan.id }) ?? plan
    }

    /// この旅行で外貨を1種類だけ使っていれば、最初からその通貨にしておく。
    /// 海外旅行では現地の通貨で続けて入れることが多く、毎回選び直すのは手間
    private func preselectTripCurrency() {
        costInput.adopt(baseCurrency: currentPlan.currencyCode)
        guard !costInput.isForeign, costInput.amountText.isEmpty else { return }
        let foreign = currentPlan.exchangeRates.filter { $0.key != currentPlan.currencyCode }
        guard foreign.count == 1, let (code, rate) = foreign.first else { return }
        costInput.currencyCode = code
        costInput.rateText = CurrencyCatalog.editingText(rate)
    }

    /// 保存済みの場所を行き先として設定する。
    /// 次回から検索履歴にも出るよう履歴にも記録しておく
    /// 行きたい場所の名前・場所・リンクを入れておく（開き直しても入れ直さない）
    private func applyPrefill() {
        guard let wish = prefillPlace, place == nil else { return }
        place = ScheduleEditorPlace(name: wish.name, coordinate: wish.coordinate, address: wish.address)
        if title.isEmpty { title = wish.name }
        if linkURL.isEmpty, let link = wish.linkURL { linkURL = link }
    }
}
