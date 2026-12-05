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
    /// 「移動」の予定にするか（3.4）。乗り物・出発地・到着地・便を入れる
    /// タイトルを一度でも書き換えたか（空の赤い枠は、書き換えてから出す）
    @State private var titleTouched = false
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
    @StateObject private var locationHistory = LocationHistoryManager.shared
    @State private var showLocationMethodSheet = false
    /// 旅程の文章から取り込む（4.0）。入れた件数（入れたら、この画面も閉じる）
    @State private var showsItineraryImport = false
    @State private var importedCount = 0
    /// 読み取りは Travory Pro（予約メールの読み取りと同じ）。買えたらそのまま取り込みを開く
    @ObservedObject private var proStore = ProStore.shared
    /// 「AI と一緒に作る」（4.0）。貼った AI の返事は、閉じたあと取り込みの画面に渡す
    @State private var showsAIAssist = false
    @State private var aiReply: String?
    @State private var showLocationPicker = false
    @State private var showHistoryPicker = false
    @State private var showSavedPlacePicker = false
    @State private var selectedLocation: MKMapItem?
    @State private var selectedCoordinate: CLLocationCoordinate2D?
    @State private var selectedAddress: String?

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

    private var travelColor: Color {
        switch themeManager.currentTheme.type {
        case .whiteBlack: return .black
        default: return themeManager.currentTheme.primary
        }
    }

    private var textColor: Color {
        colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
    }

    private var fieldBg: Color {
        colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight
    }

    private var bgGradient: some View {
        LinearGradient(
            gradient: Gradient(colors: colorScheme == .dark
                ? [themeManager.currentTheme.backgroundDark, themeManager.currentTheme.secondaryBackgroundDark]
                : [themeManager.currentTheme.backgroundLight, themeManager.currentTheme.secondaryBackgroundLight]),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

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
            bgGradient

            VStack(spacing: 0) {
                headerView

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 旅程の取り込みの入口はこれ1つ（AI に頼むのも、もうある返事を貼るのもここから）
                        aiAssistButton
                            .padding(.bottom, 12)
                        ScheduleEntryKindPicker(isMove: $isMove.animation(.easeInOut(duration: 0.2)), tint: travelColor)
                            .padding(.bottom, 4)
                        titleSection
                        if isMove { moveSection }
                        timeSection
                        if !isMove { locationSection }
                        optionalSection
                        attachmentSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }

                addButton
            }
        }
        .sheet(isPresented: $showLocationMethodSheet) {
            locationMethodSheet
                .presentationDetents([.height(300)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showHistoryPicker) {
            locationHistoryPickerView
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
        .sheet(isPresented: $showSavedPlacePicker) {
            SavedPlacePickerView(accentColor: travelColor) { place in
                applySavedPlace(place)
            }
            .environmentObject(authVM)
        }
        // 地図で探す。地図に出ている施設を押しても、長押しでピンを立てても選べる（`MapPlaceSearchView`）
        .fullScreenCover(isPresented: $showLocationPicker) {
            MapPlaceSearchView(title: String(localized: "地図から検索"), startRegion: plan.placeSearchRegion, accent: travelColor) { picked in
                applyPickedPlace(picked)
            }
        }
    }

    // MARK: - Header
    private var headerView: some View {
        HStack {
            Button(action: { presentationMode.wrappedValue.dismiss() }) {
                Image(systemName: "xmark")
                    .foregroundColor(textColor)
                    .imageScale(.medium)
                    .padding(8)
                    .background(textColor.opacity(0.1))
                    .clipShape(Circle())
            }

            Spacer()

            VStack(spacing: 2) {
                Text("予定を追加")
                    .font(.headline)
                    .foregroundColor(textColor)
                Text("Day \(dayNumber) · \(formattedDayDate)")
                    .font(.caption)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }

            Spacer()

            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(travelColor.opacity(0.15))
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
                        .font(.system(size: 15, weight: .semibold))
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

    // MARK: - Title Section
    private var titleSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(isMove ? String(localized: "名前（任意）") : String(localized: "タイトル"), icon: "text.alignleft")
                TextField(isMove ? String(localized: "例：\(moveInput.move.defaultTitle)") : String(localized: "例：浅草寺観光、ランチ"), text: $title)
                    .font(.body)
                    .foregroundColor(textColor)
                    .padding(14)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(
                                titleTouched && title.isEmpty && !isMove
                                    ? themeManager.currentTheme.error.opacity(0.4)
                                    : travelColor.opacity(0.3),
                                lineWidth: 1.5
                            )
                    )
                    // 開いたときから赤くすると、間違えたように見える。一度入れてから消したときだけ赤くする（3.8）
                    .onChange(of: title) { _, _ in titleTouched = true }
            }
        }
    }

    // MARK: - Time Section
    private var timeSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(String(localized: "時間"), icon: "clock.fill")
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
                    place: selectedCoordinate,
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
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(String(localized: "移動"), icon: moveInput.mode.systemImage)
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

    // MARK: - Location Section
    private var locationSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(String(localized: "場所（任意）"), icon: "mappin.circle.fill")

                if let selected = selectedLocation {
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundColor(travelColor)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selected.name ?? String(localized: "場所"))
                                .font(.subheadline.weight(.medium))
                                .foregroundColor(textColor)
                            // 保存する住所だけを出す（`ScheduleItem.address` の注意）
                            if let address = selectedAddress {
                                Text(address)
                                    .font(.caption)
                                    .foregroundColor(themeManager.currentTheme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Button(action: {
                            selectedLocation = nil
                            selectedCoordinate = nil
                            selectedAddress = nil
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(themeManager.currentTheme.secondaryText)
                        }
                    }
                    .padding(14)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)
                } else {
                    Button(action: { showLocationMethodSheet = true }) {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(travelColor.opacity(0.7))
                                .frame(width: 24)
                            Text("場所を検索")
                                .font(.subheadline)
                                .foregroundColor(themeManager.currentTheme.secondaryText)
                            Spacer()
                            if !locationHistory.history.isEmpty {
                                Text("\(locationHistory.history.count)件の履歴")
                                    .font(.caption2)
                                    .foregroundColor(travelColor.opacity(0.7))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(travelColor.opacity(0.08))
                                    .clipShape(Capsule())
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.5))
                        }
                        .padding(14)
                        .background(fieldBg)
                        .cornerRadius(AppRadius.medium)
                        .overlay(RoundedRectangle(cornerRadius: AppRadius.medium).stroke(travelColor.opacity(0.2), lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - Optional Section
    /// 添付（3.5）。足す・外すはその場で反映する
    private var attachmentSection: some View {
        sectionCard {
            ScheduleAttachmentsEditor(itemId: draftItemId,
                                      accent: travelColor,
                                      textColor: textColor,
                                      secondaryText: themeManager.currentTheme.secondaryText,
                                      fieldBackground: fieldBg)
        }
    }

    private var optionalSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel(String(localized: "その他（任意）"), icon: "ellipsis.circle")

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

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "note.text")
                            .foregroundColor(travelColor.opacity(0.7))
                            .frame(width: 24)
                        Text("メモ")
                            .font(.subheadline)
                            .foregroundColor(textColor)
                    }
                    ZStack(alignment: .topLeading) {
                        if notes.isEmpty {
                            Text("メモを入力…")
                                .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.5))
                                .font(.body)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                        }
                        TextEditor(text: $notes)
                        .resetFormMargins()
                            .font(.body)
                            .frame(minHeight: 80)
                            .foregroundColor(textColor)
                            .scrollContentBackground(.hidden)
                    }
                    .padding(12)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)
                }

                Divider()

                HStack(spacing: 12) {
                    Image(systemName: "link")
                        .foregroundColor(travelColor.opacity(0.7))
                        .frame(width: 24)
                    TextField("https://example.com", text: $linkURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .foregroundColor(textColor)
                }
                .padding(14)
                .background(fieldBg)
                .cornerRadius(AppRadius.medium)
            }
        }
    }

    // MARK: - Add Button
    private var addButton: some View {
        Button(action: addScheduleItem) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                Text("追加")
            }
            .font(.headline.weight(.bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(canAdd ? travelColor : themeManager.currentTheme.secondaryText)
                    .shadow(color: travelColor.opacity(canAdd ? 0.4 : 0), radius: 8, x: 0, y: 4)
            )
            .animation(.easeInOut(duration: 0.2), value: canAdd)
        }
        .disabled(!canAdd)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 32)
        .background(.ultraThinMaterial)
    }

    // MARK: - Helper Views
    @ViewBuilder
    /// 1区切り。
    ///
    /// 以前はセクションごとに影付きのカードを敷いていたが、中の入力欄も箱を持つため
    /// 箱が二重になっていた。面を塗るのはやめて薄い区切り線だけにする。
    /// 予定計画の編集画面（`PlanDetailView.editSection`）と同じ組み
    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)

            Rectangle()
                .fill(themeManager.currentTheme.secondaryText.opacity(0.15))
                .frame(height: 1)
        }
    }

    private func sectionLabel(_ text: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundColor(travelColor)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(textColor)
        }
    }

    private var formattedDayDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        formatter.locale = AppLanguage.locale
        return formatter.string(from: dayDate)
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
            location: selectedLocation?.name,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: selectedCoordinate?.latitude,
            longitude: selectedCoordinate?.longitude,
            cost: costs.cost,
            linkURL: linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : linkURL.trimmingCharacters(in: .whitespacesAndNewlines),
            timeZoneIdentifier: timeZone.identifier,
            participantIds: SharedMembers.normalizedParticipants(participants, members: basePlan.sharedWith),
            foreignCost: costs.foreign,
            costNote: costNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : costNote.trimmingCharacters(in: .whitespacesAndNewlines),
            endTime: hasEndTime && !isUndecided ? ScheduleItem.endTime(hourAndMinuteOf: endTime, after: time, in: timeZone, endZone: endZone) : nil,
            endTimeZoneIdentifier: hasEndTime && !isUndecided ? endZone?.identifier : nil,
            address: selectedLocation == nil ? nil : selectedAddress,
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

    // MARK: - Location Method Sheet（選択方法）
    private var locationMethodSheet: some View {
        VStack(spacing: 0) {
            Text("場所の選択方法")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)
                .padding(.top, 8)
                .padding(.bottom, 16)

            VStack(spacing: 10) {
                methodOptionButton(
                    icon: "clock.arrow.circlepath",
                    title: String(localized: "検索履歴から"),
                    subtitle: locationHistory.history.isEmpty ? String(localized: "履歴はまだありません") : String(localized: "最近選んだ\(locationHistory.history.count)件の場所"),
                    color: travelColor,
                    disabled: locationHistory.history.isEmpty
                ) {
                    showLocationMethodSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showHistoryPicker = true
                    }
                }

                methodOptionButton(
                    icon: "mappin.and.ellipse",
                    title: String(localized: "保存した場所から"),
                    subtitle: String(localized: "「場所保存」に貯めた場所を使う"),
                    color: travelColor,
                    disabled: false
                ) {
                    showLocationMethodSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showSavedPlacePicker = true
                    }
                }

                methodOptionButton(
                    icon: "map.fill",
                    title: String(localized: "地図から検索"),
                    subtitle: String(localized: "キーワードで場所を検索して選択"),
                    color: travelColor,
                    disabled: false
                ) {
                    showLocationMethodSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        showLocationPicker = true
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 20)
        .background(
            colorScheme == .dark
                ? themeManager.currentTheme.secondaryBackgroundDark
                : themeManager.currentTheme.backgroundLight
        )
    }

    private func methodOptionButton(icon: String, title: String, subtitle: String, color: Color, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppRadius.medium)
                        .fill(color.opacity(disabled ? 0.06 : 0.12))
                        .frame(width: 46, height: 46)
                    Image(systemName: icon)
                        .font(.system(size: 20))
                        .foregroundColor(disabled ? themeManager.currentTheme.secondaryText : color)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(disabled ? themeManager.currentTheme.secondaryText : (colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1))
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.4))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(colorScheme == .dark
                          ? themeManager.currentTheme.secondaryBackgroundDark
                          : themeManager.currentTheme.secondaryBackgroundLight)
                    .shadow(color: themeManager.currentTheme.effectiveShadow, radius: 4, x: 0, y: 2)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    // MARK: - History Picker
    private var locationHistoryPickerView: some View {
        NavigationView {
            ZStack {
                (colorScheme == .dark
                    ? themeManager.currentTheme.backgroundDark
                    : themeManager.currentTheme.backgroundLight)
                .ignoresSafeArea()

                if locationHistory.history.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 44))
                            .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.4))
                        Text("検索履歴がありません")
                            .font(.subheadline)
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                } else {
                    List {
                        ForEach(locationHistory.history) { item in
                            Button(action: {
                                applyHistoryItem(item)
                                showHistoryPicker = false
                            }) {
                                HStack(spacing: 14) {
                                    ZStack {
                                        Circle()
                                            .fill(travelColor.opacity(0.12))
                                            .frame(width: 38, height: 38)
                                        Image(systemName: "mappin.circle.fill")
                                            .foregroundColor(travelColor)
                                            .font(.system(size: 18))
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1)
                                        if let address = item.address {
                                            Text(address)
                                                .font(.caption)
                                                .foregroundColor(themeManager.currentTheme.secondaryText)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(travelColor)
                                        .opacity(0)
                                }
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .onDelete { indexSet in
                            indexSet.forEach { locationHistory.delete(locationHistory.history[$0]) }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("検索履歴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("閉じる") { showHistoryPicker = false }
                        .foregroundColor(travelColor)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !locationHistory.history.isEmpty {
                        Button("履歴を削除") { locationHistory.clear() }
                            .foregroundColor(themeManager.currentTheme.error)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    /// 保存済みの場所を行き先として設定する。
    /// 次回から検索履歴にも出るよう履歴にも記録しておく
    /// 行きたい場所の名前・場所・リンクを入れておく（開き直しても入れ直さない）
    private func applyPrefill() {
        guard let wish = prefillPlace, selectedLocation == nil else { return }
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: wish.coordinate))
        mapItem.name = wish.name
        selectedLocation = mapItem
        selectedCoordinate = wish.coordinate
        selectedAddress = wish.address
        if title.isEmpty { title = wish.name }
        if linkURL.isEmpty, let link = wish.linkURL { linkURL = link }
    }

    private func applySavedPlace(_ place: VisitedPlace) {
        let coordinate = place.coordinate
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        mapItem.name = place.title

        selectedLocation = mapItem
        selectedCoordinate = coordinate
        selectedAddress = place.address

        locationHistory.add(
            name: place.title,
            address: place.address,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }

    private func applyHistoryItem(_ item: LocationHistoryManager.LocationHistoryItem) {
        let coord = CLLocationCoordinate2D(latitude: item.latitude, longitude: item.longitude)
        let placemark = MKPlacemark(coordinate: coord)
        let mapItem = MKMapItem(placemark: placemark)
        mapItem.name = item.name
        selectedLocation = mapItem
        selectedCoordinate = coord
        selectedAddress = item.address
    }

    /// 地図で選んだ場所を、この予定の場所にする
    private func applyPickedPlace(_ picked: PickedPlace) {
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: picked.coordinate))
        mapItem.name = picked.name
        selectedLocation = mapItem
        selectedCoordinate = picked.coordinate
        selectedAddress = picked.address
    }
}
