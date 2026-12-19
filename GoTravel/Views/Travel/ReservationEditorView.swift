import Foundation
import SwiftUI

/// 予約の追加・編集
struct ReservationEditorView: View {
    let planId: String
    @State var reservation: Reservation
    /// 共有メニューから取り込んだ予約。あれば開いたときに入力欄へ入れる（複数なら保存ごとに次を開く）
    var initialImports: [ImportedReservation] = []

    @EnvironmentObject var viewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.dismiss) private var dismiss

    /// 日時が決まっていない予約もあるので、入力するかどうかを選べるようにする
    @State private var hasDate = false
    @State private var date = Date()
    @State private var hasArrivalDate = false
    @State private var arrivalDate = Date()
    /// 日時をどこの時計で入れるか。飛行機は出発と到着で違う
    @State private var dateZone = ScheduleClock.referenceTimeZone
    /// 期間の終わり（チェックアウト・返却など）。時間帯は始まりと同じ（場所は1か所）
    @State private var hasEndDate = false
    @State private var endDate = Date()
    @State private var arrivalZone = ScheduleClock.referenceTimeZone
    /// 目的地の時間帯。日本と時差があるときだけ入る
    @State private var destinationTimeZone: TimeZone?

    @State private var showSchedulePicker = false
    /// 「予定から持ってくる」で選んだ予定（3.4）。保存すると、新しく作らずにこの予定を予約につなぐ
    /// （同じものが行程に2つ並ばないように）
    @State private var pickedScheduleItemID: String?
    /// 地図で場所を選んでいるところ（宿などの場所・出発地・到着地）
    @State private var placeTarget: PlaceTarget?

    private enum PlaceTarget: String, Identifiable {
        case main, departure, arrival
        var id: String { rawValue }
    }
    /// 保存と同時に行程へも入れるか。
    ///
    /// **既定はオフ。** 予約を控えただけのつもりの人の行程が、保存のたびに
    /// 勝手に増えるのは驚きが大きい。とくに前から入っている予約を
    /// 開いて閉じただけで増えるのは事故に近い。
    /// 行程に出したいかどうかは予約ごとに違うので、その都度選んでもらう
    @State private var addsToItinerary = false
    /// 乗り物の予約を、行程に「移動」の1件として出すか（3.8）。新しい予約は移動から始める
    @State private var itineraryAsMove = true

    // MARK: メールからの取り込み（Travory Pro）

    @ObservedObject private var proStore = ProStore.shared
    @State private var showsEmailImport = false
    @State private var showsProSheet = false
    /// メールから取り込んだときだけ入る。確かめてほしいこと（年を補った・時刻が無かった など）
    @State private var importNotes: [String]?
    /// 1通に複数の予約があったときの、まだ開いていない分。保存すると次を開く
    @State private var pendingImports: [ImportedReservation] = []
    /// 種類を自分で選んだか。選んでいれば、メールもその種類として読む。
    /// 開いた直後の「宿泊」は既定なだけなので、選んだことにしない
    @State private var hasChosenKind = false
    @State private var didApplyInitialImports = false
    /// 費用。外貨でも入れられる（`CurrencyCostFields`）
    @State private var costInput = CostInput()
    /// 費用のメモ（4.0）
    @State private var costNote = ""
    /// 払った人と割り勘する人（4.5）。別々に予約したときに「割り勘しない」を選べるように
    @State private var payer: String?
    /// 割り勘する人。空なら全員
    @State private var sharers: Set<String> = []
    /// 人ごとに決めた金額（費用の画面で決めたもの。ここでは変えずに残す）
    @State private var splitAmounts: [String: Double]?
    /// 開いたときの払った人と割り勘する人。変えていなければ保存で書き換えない（前からある旅行の精算を変えないように）
    @State private var loadedPayer: String?
    @State private var loadedSharers: Set<String> = []

    private var plan: TravelPlan? {
        viewModel.travelPlans.first(where: { $0.id == planId })
    }

    /// 追加のときだけ取り込みを出す。
    /// 編集中に出すと、入力済みの内容を上書きすることになって危ない
    private var isNewReservation: Bool {
        guard let plan else { return true }
        return !plan.reservations.contains { $0.id == reservation.id }
    }

    private var hasScheduleItems: Bool {
        plan?.daySchedules.contains { !$0.scheduleItems.isEmpty } ?? false
    }

    private var cardFill: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : themeManager.currentTheme.secondaryBackgroundLight
    }

    private var textColor: Color { ThemePreset.readableText(on: cardFill) }
    private var accent: Color { themeManager.currentTheme.actionFill }

    /// 白黒テーマは背景とカードの明るさがほぼ同じなので、必ず縁を引く
    private var cardStroke: Color { textColor.opacity(0.12) }

    private var canSave: Bool {
        if reservation.kind.usesRoute {
            // 名前の欄が無いので、便名か区間のどちらかが入っていればよい
            return !composedRouteTitle.isEmpty
        }
        return !reservation.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 経路のある予約の表示名。
    /// カードには区間が別に出るので、便名があればそれだけにして重複を避ける
    private var composedRouteTitle: String {
        let number = reservation.transportNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !number.isEmpty { return number }

        let from = reservation.departurePlace?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let to = reservation.arrivalPlace?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch (from.isEmpty, to.isEmpty) {
        case (false, false): return "\(from) → \(to)"
        case (false, true): return from
        case (true, false): return to
        case (true, true): return ""
        }
    }

    var body: some View {
        // iPad・Mac の広い画面では、入力欄を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
    }

    @ViewBuilder private var editorBody: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark
                    ? themeManager.currentTheme.backgroundDark
                    : themeManager.currentTheme.backgroundLight)
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        if let importNotes {
                            importNotesBanner(importNotes)
                        } else if isNewReservation && hasScheduleItems {
                            importFromScheduleButton
                        }
                        kindPicker
                        // 使える人には目立つ場所に出す。買っていない人は、入力のじゃまに
                        // ならないよう画面の下に1行だけ出す（下の proEmailHint）
                        if isNewReservation && importNotes == nil && proStore.isPurchased {
                            importFromEmailButton
                        }
                        // 経路のある予約は便名と区間が名前の代わりになる。
                        // 「ANA123」と「ANA123便 羽田→那覇」を二重に書かせない
                        if reservation.kind.usesRoute {
                            routeSection
                        } else {
                            field(label: String(localized: "予約の名前"), text: $reservation.title, placeholder: reservation.kind.placeholder)
                            locationRow
                            dateSection
                        }
                        numberField
                        optionalFields
                        addToItinerarySection
                        if isNewReservation && importNotes == nil && !proStore.isPurchased {
                            proEmailHint
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(isNewReservation ? String(localized: "予約を追加") : String(localized: "予約を編集"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("キャンセル") { dismiss() }
                        .foregroundColor(accent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { save() }
                        .foregroundColor(canSave ? accent : themeManager.currentTheme.secondaryText)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                load(reservation)
                hasChosenKind = !isNewReservation
                // 一度だけ入れる。画面がもう一度現れたときに、直した内容を上書きしないように
                if !initialImports.isEmpty && !didApplyInitialImports {
                    didApplyInitialImports = true
                    applyImport(initialImports)
                }
            }
            .task { await resolveDestinationTimeZone() }
            .sheet(isPresented: $showsEmailImport) {
                if let plan {
                    ReservationEmailImportView(plan: plan, kind: hasChosenKind ? reservation.kind : nil) { results in
                        applyImport(results)
                    }
                }
            }
            // 買えたら、そのまま取り込みを開く（使いたくて買ったので、探し直させない）
            .sheet(isPresented: $showsProSheet, onDismiss: {
                if proStore.isPurchased { showsEmailImport = true }
            }) {
                ProSheet(highlighted: nil, dismissesOnPurchase: true)
            }
            .fullScreenCover(item: $placeTarget) { target in
                MapPlaceSearchView(title: placeSearchTitle(target),
                                   startRegion: plan?.placeSearchRegion ?? TravelPlan.japanRegion,
                                   accent: accent) { picked in
                    apply(picked, to: target)
                }
            }
            .sheet(isPresented: $showSchedulePicker) {
                if let plan {
                    ScheduleItemPickerView(plan: plan) { item, dayDate in
                        apply(item: item, dayDate: dayDate)
                    }
                }
            }
        }
    }

    /// メールの読み取りは外れることがあるので、補ったところを先に伝える
    private func importNotesBanner(_ notes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("メールから読み取りました。内容を確かめてから保存してください", systemImage: "envelope.open")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textColor)
            if !pendingImports.isEmpty {
                Text("このメールには、あと\(pendingImports.count)件の予約があります。保存すると次の予約を開きます。")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(textColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(notes, id: \.self) { note in
                HStack(alignment: .top, spacing: 6) {
                    Text("・")
                    Text(note)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12))
                .foregroundColor(themeManager.currentTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(accent.opacity(0.12)))
    }

    /// 入力欄を予約の内容で埋める。開いたときと、メールから取り込んだときに使う
    private func load(_ reservation: Reservation) {
        self.reservation = reservation
        pickedScheduleItemID = nil
        hasDate = false
        hasArrivalDate = false
        hasEndDate = false
        if let existing = reservation.date {
            hasDate = true
            date = existing
        }
        if let existing = reservation.arrivalDate {
            hasArrivalDate = true
            arrivalDate = existing
        }
        // 日時がまだ無い予約は、住んでいる地域の時計で入れ始める（選んでいなければ日本時間。4.2）。
        // 日時の入った予約は、時間帯が無ければこれまでどおり日本時間で読む
        dateZone = reservation.date == nil && reservation.timeZoneIdentifier == nil
            ? ScheduleClock.referenceTimeZone : reservation.dateTimeZone
        arrivalZone = reservation.arrivalDate == nil && reservation.arrivalTimeZoneIdentifier == nil
            ? ScheduleClock.referenceTimeZone : reservation.arrivalTimeZone
        if let existing = reservation.endDate {
            hasEndDate = true
            endDate = existing
        }
        // いま行程に出ているかどうかを、そのままトグルの状態にする。
        // これをしないと、一度オンにしたものをオフに戻せない
        addsToItinerary = plan?.hasScheduleItems(forReservation: reservation.id) ?? false
        // 前に保存した予約は、今の行程の出し方のまま。選んでいなければ、行程に移動の1件があるかで決める
        // （3.7 までに作った乗り物の予約は、出発と到着の2件）
        if let chosen = reservation.itineraryAsMove {
            itineraryAsMove = chosen
        } else if !isNewReservation {
            itineraryAsMove = plan?.scheduleItems(forReservation: reservation.id)
                .contains { $0.reservationPart == ReservationPart.move.rawValue } ?? false
        }
        costInput = CostInput(cost: reservation.cost, foreign: reservation.foreignCost,
                              base: plan?.currencyCode ?? CurrencyCatalog.yen)
        costNote = reservation.costNote ?? ""
        let payment = plan?.payment(ofReservation: reservation)
        payer = payment?.paidBy
        sharers = Set(payment?.splitWith ?? [])
        splitAmounts = payment?.splitAmounts
        loadedPayer = payer
        loadedSharers = sharers
    }

    /// 予約確認メールから入れる。種類を選んでから押すと、その種類として読む
    private var importFromEmailButton: some View {
        Button {
            showsEmailImport = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "envelope.open")
                    .font(.system(size: 16))

                VStack(alignment: .leading, spacing: 2) {
                    Text(hasChosenKind ? String(localized: "\(reservation.kind.label)の予約メール・画像から取り込む") : String(localized: "予約メール・画像から取り込む"))
                        .font(.system(size: 15, weight: .semibold))
                    Text("確認メールやスクリーンショットから、読み取れた予約番号・日時・金額を入れます")
                        .font(.caption2)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            // 差し色を薄く敷いた上なので、読める濃さに寄せた差し色を使う
            .foregroundColor(themeManager.currentTheme.tintedLabel(on: cardFill))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    /// 買っていない人向けの案内。
    ///
    /// 予約を追加は無料で毎回使う画面なので、入力の途中（種類の下など）には出さない。
    /// 入力を終えた人の目に入る一番下に置き、そのぶん何ができるのかは伝える。
    /// **使える機能と同じ見た目にはしない。** 押すと売り場が開くのに使えそうに見えると、
    /// だまされた感じが出る。「Pro」と先に書き、塗りではなく縁だけのカードにする
    private var proEmailHint: some View {
        Button {
            showsProSheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "envelope.open.fill")
                    .font(.system(size: 18))
                    .foregroundColor(accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(accent.opacity(0.12)))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("確認メールやスクショから、予約の入力を手伝います")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(textColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("予約番号・日時・便名・金額を読み取って入力")
                        .font(.caption2)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                    Text("Travory Pro")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(Capsule().stroke(accent, lineWidth: 1))
                        .padding(.top, 2)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .stroke(accent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .accessibilityLabel("確認メールやスクリーンショットから、予約の入力を手伝います。Travory Pro の説明を開く")
    }

    /// 読み取った1件目を入力欄に入れ、残りは保存したあとに順に開く。
    /// メールに無かった項目は、先に書いてあった内容を残す
    private func applyImport(_ results: [ImportedReservation]) {
        guard var first = results.first else { return }
        let typed = reservation
        first.reservation.id = typed.id
        if first.reservation.title.isEmpty { first.reservation.title = typed.title }
        if first.reservation.confirmationNumber == nil { first.reservation.confirmationNumber = typed.confirmationNumber }
        first.reservation.note = typed.note
        first.reservation.linkURL = typed.linkURL
        // メールに金額が無ければ、先に入れていた費用を残す（メールの金額は円）
        if first.reservation.cost == nil {
            let typedCost = costInput.result
            first.reservation.cost = typedCost.cost
            first.reservation.foreignCost = typedCost.foreign
        }

        load(first.reservation)
        importNotes = first.notes
        pendingImports = Array(results.dropFirst())
        hasChosenKind = true
    }

    /// 行程に書いた飛行機や宿を、予約としても登録したい場面が多い。
    /// 打ち直さずに名前・日時・場所を持ってこられるようにする
    private var importFromScheduleButton: some View {
        Button {
            showSchedulePicker = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 16))

                VStack(alignment: .leading, spacing: 2) {
                    Text("日程から取り込む")
                        .font(.system(size: 15, weight: .semibold))
                    Text("タイムスケジュールに書いた予定から選べます")
                        .font(.caption2)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }
            // 差し色を薄く敷いた上なので、読める濃さに寄せた差し色を使う
            .foregroundColor(themeManager.currentTheme.tintedLabel(on: cardFill))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 行程にも追加する
    //
    // 逆向き（行程 → 予約）は取り込みボタンが担っていたが、予約から先に
    // 登録した人は行程にもう一度打ち直すことになっていた。
    // 予約と行程を1つのデータに統合はしない。時刻の決まっていない予約
    // （宿の予約番号だけ控える等）や、行程に出したくない予約があるため。

    /// 保存したときに行程へ入れる内容。時刻が無ければ空
    private var itineraryPreview: [ScheduleItem] {
        var draft = reservation
        draft.date = (hasDate || reservation.kind.usesRoute) ? date : nil
        draft.arrivalDate = hasArrivalDate ? arrivalDate : nil
        draft.timeZoneIdentifier = dateZone.identifier
        draft.arrivalTimeZoneIdentifier = arrivalZone.identifier
        draft.endDate = (draft.kind.usesPeriod && hasDate && hasEndDate) ? endDate : nil
        if draft.kind.usesRoute { draft.title = composedRouteTitle }
        draft.itineraryAsMove = draft.kind.usesRoute ? itineraryAsMove : nil
        return draft.itineraryItems()
    }

    /// 「「ホテル海風」（1日目）と「ホテル海風 チェックアウト」（3日目）」。
    /// 旅行の期間から外れて置けないものは書かない
    private var itineraryPreviewText: String {
        guard let plan else { return "" }
        return itineraryPreview.compactMap { item in
            plan.dayNumber(forDate: item.time, in: item.timeZone).map { String(localized: "「\(item.title)」（\($0)日目）") }
        }.joined(separator: String(localized: "と"))
    }

    /// 行程に置ける日か。旅行の期間から外れた日時だと置き場所が無い
    private var itineraryDayNumber: Int? {
        guard let plan, let first = itineraryPreview.first else { return nil }
        return plan.dayNumber(forDate: first.time, in: first.timeZone)
    }

    @ViewBuilder
    private var addToItinerarySection: some View {
        if itineraryPreview.isEmpty {
            EmptyView()
        } else if let dayNumber = itineraryDayNumber {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $addsToItinerary) {
                    Text("行程にも追加する")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textColor)
                }
                .tint(accent)

                // 乗り物は、移動の1件か、出発と到着の2件かを選べる（3.8、ご要望から）
                if addsToItinerary && reservation.kind.usesRoute {
                    Picker("行程での出し方", selection: $itineraryAsMove) {
                        Text("移動として1件").tag(true)
                        Text("出発と到着の2件").tag(false)
                    }
                    .pickerStyle(.segmented)
                }

                Text(addsToItinerary
                     ? String(localized: "タイムスケジュールに、\(itineraryPreviewText)が並びます。")
                       + String(localized: "行程の名前や場所・メモは日程タブで書き換えられ、予約を直しても残ります。予約を消すと、この予定も一緒に消えます。")
                     : String(localized: "オンにすると、\(dayNumber)日目のタイムスケジュールにも並びます。"))
                    .font(.system(size: 12))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(cardFill)
                    .overlay(RoundedRectangle(cornerRadius: AppRadius.large).stroke(cardStroke, lineWidth: 1))
            )
        } else {
            itineraryNote(icon: "exclamationmark.circle",
                          text: String(localized: "この日時は旅行の期間から外れているため、行程には追加できません"))
        }
    }

    private func itineraryNote(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13))
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundColor(themeManager.currentTheme.secondaryText)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.medium)
                .fill(themeManager.currentTheme.secondaryText.opacity(0.08))
        )
    }

    /// 予約番号だけは行程に無いので、そこへ入力を促す形で残す
    private func apply(item: ScheduleItem, dayDate: Date) {
        reservation.title = item.title
        // 移動の予定（3.4）は乗り物がはっきりしているので、名前から当てずにそれを使う
        reservation.kind = item.move.flatMap { Reservation.Kind(transportMode: $0.transportMode) }
            ?? Reservation.guessedKind(title: item.title, location: item.location)
        // 行程にある予定なので、保存したらその予定とつなぐ（`TravelPlan.link`）
        if item.reservationId == nil {
            pickedScheduleItemID = item.id
            addsToItinerary = true
        }

        // 予定の時刻はその日のものとして扱う。
        // 日付だけを日程側に合わせ、時刻は予定のものを使う。
        // **時:分は予定の時計で読む。** 現地時間の予定を端末の時計で読むと、
        // 取り込んだ予約の時刻が時差の分ずれる
        let day = Calendar.current.dateComponents([.year, .month, .day], from: dayDate)
        let time = ScheduleClock.calendar(in: item.timeZone).dateComponents([.hour, .minute], from: item.time)
        var merged = DateComponents()
        merged.year = day.year
        merged.month = day.month
        merged.day = day.day
        merged.hour = time.hour
        merged.minute = time.minute
        date = ScheduleClock.calendar(in: item.timeZone).date(from: merged) ?? item.time
        dateZone = item.timeZone
        hasDate = true

        // 予定の場所は、地図の位置ごと予約の場所にする（メモには入れない）。
        // 飛行機・新幹線では出発地として扱う
        var locationForNote = item.location
        if let place = TravelPlan.location(of: item, keepingAddressOf: nil) {
            if reservation.kind.usesRoute {
                reservation.departurePlace = place.name
                reservation.departureLocation = place
            } else {
                reservation.location = place
            }
            locationForNote = nil
        }

        // 残りはメモへ回す。すでに書いてある内容は消さない
        let existingNote = reservation.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pieces = [locationForNote, item.notes]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !existingNote.contains($0) }
        if !pieces.isEmpty {
            reservation.note = ([existingNote] + pieces)
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }

        if let link = item.linkURL, !link.isEmpty,
           (reservation.linkURL ?? "").isEmpty {
            reservation.linkURL = link
        }

        // 移動の予定（3.4）：到着地・到着の時刻・便・のりば・座席も持ってくる
        if let move = item.move, reservation.kind.usesRoute {
            reservation.transportNumber = move.line
            reservation.terminal = move.platform
            reservation.seat = move.seat
            reservation.departurePlace = move.from?.name
            reservation.departureLocation = move.from.map {
                ReservationLocation(name: $0.name, address: $0.address, latitude: $0.latitude, longitude: $0.longitude)
            }
            reservation.arrivalPlace = move.to?.name
            reservation.arrivalLocation = move.to.map {
                ReservationLocation(name: $0.name, address: $0.address, latitude: $0.latitude, longitude: $0.longitude)
            }
            if let endTime = item.endTime {
                // 出発を選んだ日に合わせたので、到着も同じだけずらす（かかる時間を保つ）
                arrivalDate = date.addingTimeInterval(endTime.timeIntervalSince(item.time))
                arrivalZone = item.endTimeZone
                hasArrivalDate = true
            }
            // 発着地はメモに回さない（上で入れた）
            if let place = move.from?.name, let note = reservation.note {
                reservation.note = note.components(separatedBy: "\n").filter { $0 != place }.joined(separator: "\n")
                if reservation.note?.isEmpty == true { reservation.note = nil }
            }
        }
    }

    // MARK: - 場所（地図）

    /// 宿・レストランなどの場所。地図で選んでおくと、行程の予定にもそのまま入る
    @ViewBuilder
    private var locationRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("場所")
                .font(.caption.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)

            if let location = reservation.location {
                HStack(spacing: 10) {
                    Image(systemName: location.latitude == nil ? "mappin" : "mappin.circle.fill")
                        .foregroundColor(accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(location.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(textColor)
                        if let address = location.address {
                            Text(address)
                                .font(.caption2)
                                .foregroundColor(themeManager.currentTheme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    Button("変更") { placeTarget = .main }
                        .font(.subheadline)
                        .foregroundColor(accent)
                    Button {
                        reservation.location = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                    .accessibilityLabel(Text("場所を消す"))
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
            } else {
                Button {
                    placeTarget = .main
                } label: {
                    Label("地図で場所を選ぶ", systemImage: "map")
                        .font(.subheadline)
                        .foregroundColor(accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 出発地・到着地。文字で入れても、右の地図のボタンで選んでもよい。
    /// 地図で選んだあとに文字を書き換えたら、位置は別の場所なので外す
    private func routePlaceField(label: String,
                                 text: WritableKeyPath<Reservation, String?>,
                                 location: WritableKeyPath<Reservation, ReservationLocation?>,
                                 target: PlaceTarget,
                                 placeholder: String) -> some View {
        let hasPoint = reservation[keyPath: location]?.latitude != nil
        return VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)

            HStack(spacing: 6) {
                TextField(placeholder, text: Binding(
                    get: { reservation[keyPath: text] ?? "" },
                    set: { newValue in
                        reservation[keyPath: text] = newValue
                        if reservation[keyPath: location]?.name != newValue {
                            reservation[keyPath: location] = nil
                        }
                    }
                ))
                .foregroundColor(textColor)
                .autocorrectionDisabled()

                Button {
                    placeTarget = target
                } label: {
                    Image(systemName: hasPoint ? "mappin.circle.fill" : "map")
                        .foregroundColor(accent)
                }
                .accessibilityLabel(Text("\(label)を地図で選ぶ"))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
        }
    }

    private func placeSearchTitle(_ target: PlaceTarget) -> String {
        switch target {
        case .main: return String(localized: "場所を選ぶ")
        case .departure: return String(localized: "出発地を選ぶ")
        case .arrival: return String(localized: "到着地を選ぶ")
        }
    }

    private func apply(_ picked: PickedPlace, to target: PlaceTarget) {
        let location = ReservationLocation(name: picked.name, address: picked.address,
                                           latitude: picked.latitude, longitude: picked.longitude)
        switch target {
        case .main:
            reservation.location = location
            // 名前がまだ無ければ、選んだ場所の名前を予約の名前にする（ホテルを選んだら、それが宿の名前）
            if reservation.title.trimmingCharacters(in: .whitespaces).isEmpty {
                reservation.title = picked.name
            }
        case .departure:
            reservation.departurePlace = picked.name
            reservation.departureLocation = location
        case .arrival:
            reservation.arrivalPlace = picked.name
            reservation.arrivalLocation = location
        }
    }

    private var kindPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("種類")
                .font(.caption.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Reservation.Kind.allCases) { kind in
                    ReservationKindButton(
                        kind: kind,
                        isSelected: reservation.kind == kind,
                        accent: accent,
                        fill: cardFill,
                        textColor: textColor
                    ) {
                        reservation.kind = kind
                        hasChosenKind = true
                    }
                }
            }
        }
    }

    /// 飛行機・新幹線の入力。空港や駅で見たいものを並べる
    private var routeSection: some View {
        VStack(spacing: 16) {
            field(label: reservation.kind.numberLabel,
                  text: binding(\.transportNumber),
                  placeholder: reservation.kind.numberPlaceholder)

            HStack(spacing: 12) {
                routePlaceField(label: String(localized: "出発"), text: \.departurePlace, location: \.departureLocation,
                                target: .departure, placeholder: reservation.kind.departurePlaceholder)
                routePlaceField(label: String(localized: "到着"), text: \.arrivalPlace, location: \.arrivalLocation,
                                target: .arrival, placeholder: reservation.kind.arrivalPlaceholder)
            }

            timeCard

            HStack(spacing: 12) {
                field(label: String(localized: "座席"), text: binding(\.seat),
                      placeholder: reservation.kind.seatPlaceholder)
                // 飛行機はターミナル、電車・バス・船はのりば・番線（3.4。行程の移動の「のりば・番線」と同じもの）
                field(label: reservation.kind.terminalLabel, text: binding(\.terminal),
                      placeholder: reservation.kind.terminalPlaceholder)
            }
        }
    }

    /// 出発と到着の時刻は1か所にまとめる。
    /// 汎用の「日時を設定する」と「到着時刻」が離れて2か所にあると、
    /// どちらが出発なのか分からない
    private var timeCard: some View {
        VStack(spacing: 10) {
            HStack {
                Text("出発時刻")
                    .font(.subheadline)
                    .foregroundColor(textColor)
                Spacer()
                DatePicker("", selection: $date)
                    .environment(\.timeZone, dateZone)
                    .datePickerStyle(.compact)
                    .labelsHidden()
            }
            zoneChooser(time: $date, zone: $dateZone)

            Divider()

            if hasArrivalDate {
                HStack {
                    Text("到着時刻")
                        .font(.subheadline)
                        .foregroundColor(textColor)
                    Spacer()
                    DatePicker("", selection: $arrivalDate)
                        .environment(\.timeZone, arrivalZone)
                        .datePickerStyle(.compact)
                        .labelsHidden()
                    Button {
                        hasArrivalDate = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("到着時刻を消す")
                }
                zoneChooser(time: $arrivalDate, zone: $arrivalZone)
            } else {
                Button {
                    // だいたいの目安として2時間後から始める。そのまま使う人は少ないが、
                    // 今の日時から始めると日付から直すことになって手間
                    arrivalDate = Calendar.current.date(byAdding: .hour, value: 2, to: date) ?? date
                    hasArrivalDate = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle")
                        Text("到着時刻を追加")
                    }
                    .font(.subheadline)
                    .foregroundColor(accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
    }

    private var isFlight: Bool { reservation.kind == .flight }

    // MARK: - どこの時計で入れるか

    /// 海外の旅行でだけ、現地時間・日本時間の切り替えを出す
    @ViewBuilder
    private func zoneChooser(time: Binding<Date>, zone: Binding<TimeZone>) -> some View {
        if let destinationTimeZone {
            LocalTimeZoneChooser(
                time: time,
                timeZone: zone,
                destination: destinationTimeZone,
                secondaryText: themeManager.currentTheme.secondaryText,
                showsDate: true
            )
        }
    }

    /// 目的地が海外なら切り替えを出し、新しい予約は現地の時計から始める。
    ///
    /// 飛行機・新幹線の出発だけは日本時間から始める。海外旅行で予約する便は
    /// 日本を出る便が多く、帰りの便は切り替えれば済む。
    /// 時:分は変えないので、開いた直後に入力欄の時刻が動いて見えることはない
    private func resolveDestinationTimeZone() async {
        guard destinationTimeZone == nil,
              let plan,
              let zone = await DestinationTimeZoneService.shared.timeZone(for: plan),
              ScheduleClock.isForeign(zone, at: plan.startDate) else { return }
        destinationTimeZone = zone

        // 行程から取り込んだ直後なら、予定の時計を引き継いでいるので触らない
        guard isNewReservation, !hasDate else { return }
        let departureZone = reservation.kind.usesRoute ? ScheduleClock.referenceTimeZone : zone
        date = ScheduleClock.keepingWallClock(date, from: dateZone, to: departureZone)
        dateZone = departureZone
        arrivalDate = ScheduleClock.keepingWallClock(arrivalDate, from: arrivalZone, to: zone)
        arrivalZone = zone
    }

    /// 任意項目は nil と空文字を行き来するので、まとめて扱えるようにする
    private func binding(_ keyPath: WritableKeyPath<Reservation, String?>) -> Binding<String> {
        Binding(
            get: { reservation[keyPath: keyPath] ?? "" },
            set: { reservation[keyPath: keyPath] = $0 }
        )
    }

    private var kind: Reservation.Kind { reservation.kind }

    private var dateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $hasDate) {
                // 宿泊ならチェックイン、レンタカーなら受け取り。期間の始まりになる
                Text(kind == .hotel || kind == .rentalCar || kind == .parking ? String(localized: "\(kind.startLabel)を設定する") : String(localized: "日時を設定する"))
                    .font(.subheadline)
                    .foregroundColor(textColor)
            }
            .tint(accent)

            if hasDate {
                DatePicker("", selection: $date)
                    .environment(\.timeZone, dateZone)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                zoneChooser(time: $date, zone: $dateZone)

                if kind.usesPeriod {
                    Divider()
                    endDateRow
                    Divider()
                    pinToggle
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
        // 始まりを現地時間・日本時間で切り替えたら、終わりも同じ時計に付け替える。
        // 付け替えないと、終わりの時:分だけ時差の分ずれて見える
        .onChange(of: dateZone) { oldZone, newZone in
            guard hasEndDate else { return }
            endDate = ScheduleClock.keepingWallClock(endDate, from: oldZone, to: newZone)
        }
    }

    /// 終わりの日時（チェックアウト・返却など）と、期間中に一番上に出すかどうか
    @ViewBuilder
    private var endDateRow: some View {
        if hasEndDate {
            HStack {
                Text(kind.endLabel)
                    .font(.subheadline)
                    .foregroundColor(textColor)
                Spacer()
                DatePicker("", selection: $endDate, in: date...)
                    .environment(\.timeZone, dateZone)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                Button {
                    hasEndDate = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(kind.endLabel)を消す")
            }
            if let period = periodText {
                Text(period)
                    .font(.caption)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
            }

        } else {
            Button {
                // 宿は翌日の 11:00（よくあるチェックアウト）、それ以外は同じ日の2時間後から始める
                let clock = ScheduleClock.calendar(in: dateZone)
                if kind == .hotel {
                    let nextDay = clock.date(byAdding: .day, value: 1, to: date) ?? date
                    endDate = clock.date(bySettingHour: 11, minute: 0, second: 0, of: nextDay) ?? nextDay
                } else {
                    endDate = clock.date(byAdding: .hour, value: 2, to: date) ?? date
                }
                hasEndDate = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle")
                    Text("\(kind.endLabel)を追加")
                }
                .font(.subheadline)
                .foregroundColor(accent)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

        }
    }

    /// 日程の一番上に出すか。初期値はオフで、選んだものだけ出す
    private var pinsDuringPeriodBinding: Binding<Bool> {
        Binding(
            get: { reservation.pinsDuringPeriod == true },
            // 外したときは nil に戻す（選んだことの無い予約と同じ形にする）
            set: { reservation.pinsDuringPeriod = $0 ? true : nil }
        )
    }

    /// 日程の一番上に出すかの切り替え。終わりの有無で、出る日の説明を変える
    private var pinToggle: some View {
        Toggle(isOn: pinsDuringPeriodBinding) {
            VStack(alignment: .leading, spacing: 2) {
                Text("日程の一番上に表示")
                    .font(.subheadline)
                    .foregroundColor(textColor)
                Text(hasEndDate
                     ? String(localized: "\(kind.startLabel)から\(kind.endLabel)までの毎日、予定より上に出します")
                     : String(localized: "\(kind.startLabel)の日に、予定より上に出します。\(kind.endLabel)を入れると期間中の毎日に出ます"))
                    .font(.caption)
                    .foregroundColor(themeManager.currentTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(accent)
    }

    /// 「3泊」「3日間」。予約の時計で日付を数える
    private var periodText: String? {
        var draft = reservation
        draft.date = date
        draft.endDate = endDate
        draft.timeZoneIdentifier = dateZone.identifier
        guard let count = draft.periodCount else { return nil }
        return kind == .hotel ? String(localized: "\(count)泊") : String(localized: "\(count)日間")
    }

    private var numberField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("予約番号")
                .font(.caption.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)

            TextField("例：ABC12345", text: Binding(
                get: { reservation.confirmationNumber ?? "" },
                set: { reservation.confirmationNumber = $0 }
            ))
            .font(.system(size: 17, design: .monospaced))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.characters)
            .foregroundColor(textColor)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))

            Text("旅行中に一番探すものなので、控えておくと安心です。")
                .font(.caption2)
                .foregroundColor(themeManager.currentTheme.secondaryText)
        }
    }

    /// 費用。行程にも追加すると、行程の予定の金額にも入る（同じ金額を2か所に打たずに済む）
    private var costField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("費用")
                .font(.caption.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)

            CurrencyCostFields(
                input: $costInput,
                tripRates: plan?.exchangeRates ?? [:],
                baseCurrency: plan?.currencyCode ?? CurrencyCatalog.yen,
                accent: accent,
                textColor: textColor,
                secondaryText: themeManager.currentTheme.secondaryText,
                fieldBackground: cardFill
            )

            // 費用のメモ（どのカードで払ったか・現金か・手数料込みか など。4.0）
            TextField("費用のメモ（例：〇〇カード・現金・手数料込み）", text: $costNote)
                .font(.subheadline)
                .foregroundColor(textColor)
                .padding(14)
                .background(cardFill)
                .cornerRadius(AppRadius.medium)

            Text("予算の画面の合計に入ります。行程にも追加すると、行程の予定の金額として並びます。")
                .font(.caption2)
                .foregroundColor(themeManager.currentTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }


    // MARK: - 払った人と割り勘（4.5）

    private var splitMembers: [String] {
        plan.map { TripSplitLedger.members(of: $0, myUserId: authVM.userId) } ?? []
    }

    private func memberName(_ id: String) -> String {
        plan?.splitMemberName(id, names: viewModel.memberNames(for: planId), myUserId: authVM.userId) ?? ""
    }

    /// 誰が払った？・誰の分？（費用の画面と同じ部品）。一緒に行く人がいるときだけ出す
    @ViewBuilder
    private var paymentField: some View {
        if splitMembers.count >= 2 {
            let total = costInput.result.cost
            CostPaymentPicker(
                payer: $payer,
                sharers: Binding(get: { sharers },
                                 set: { sharers = $0; splitAmounts = nil }),
                members: splitMembers,
                name: memberName,
                // 前からある旅行（4.4 までの計算）には「まだ払っていない」が無い
                allowsUnpaid: plan?.split.settlesPaidOnly == true,
                shareText: { member in
                    guard let total, total > 0, let plan else { return nil }
                    let shares = TripSplitLedger.shares(of: total, splitWith: sharers.isEmpty ? nil : Array(sharers),
                                                        splitAmounts: splitAmounts, members: splitMembers)
                    return shares[member].map {
                        TravelPlanTextExporter.currency(CurrencyCatalog.round($0, code: plan.currencyCode), code: plan.currencyCode)
                    }
                },
                ink: textColor,
                faint: themeManager.currentTheme.secondaryText,
                tint: accent,
                fill: cardFill
            )
            .padding(16)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
        }
    }

    private var optionalFields: some View {
        VStack(spacing: 16) {
            costField
            paymentField

            // 何行でも書ける。行程にも追加すると、予定のメモにもそのまま入る
            VStack(alignment: .leading, spacing: 8) {
                Text("メモ")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
                TextField("例：朝食付き / 駐車場は裏手（1泊1,000円）", text: Binding(
                    get: { reservation.note ?? "" },
                    set: { reservation.note = $0 }
                ), axis: .vertical)
                .lineLimit(2...8)
                .foregroundColor(textColor)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
            }

            field(label: String(localized: "リンク"), text: Binding(
                get: { reservation.linkURL ?? "" },
                set: { reservation.linkURL = $0 }
            ), placeholder: String(localized: "予約確認ページのURL"))
        }
    }

    private func field(label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(themeManager.currentTheme.secondaryText)

            TextField(placeholder, text: text)
                .foregroundColor(textColor)
                .autocorrectionDisabled()
                .padding(14)
                .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
        }
    }

    private func save() {
        guard let userId = authVM.userId,
              var plan = viewModel.travelPlans.first(where: { $0.id == planId }) else { return }

        var edited = reservation
        edited.title = edited.kind.usesRoute
            ? composedRouteTitle
            : edited.title.trimmingCharacters(in: .whitespacesAndNewlines)
        // 経路のある予約は時刻のトグルが無く、常に入力されている扱い
        edited.date = (hasDate || edited.kind.usesRoute) ? date : nil
        edited.arrivalDate = hasArrivalDate ? arrivalDate : nil
        edited.timeZoneIdentifier = edited.date == nil ? nil : dateZone.identifier
        edited.arrivalTimeZoneIdentifier = edited.arrivalDate == nil ? nil : arrivalZone.identifier
        // 終わりは、期間を持てる種類で始まりがあるときだけ残す
        edited.endDate = (edited.kind.usesPeriod && edited.date != nil && hasEndDate) ? endDate : nil
        if !edited.kind.usesPeriod { edited.pinsDuringPeriod = nil }
        edited.itineraryAsMove = edited.kind.usesRoute ? itineraryAsMove : nil

        // 種類を変えたときに、前の種類の入力が残らないようにする
        if !edited.kind.usesRoute {
            edited.transportNumber = nil
            edited.departurePlace = nil
            edited.arrivalPlace = nil
            edited.arrivalDate = nil
            edited.seat = nil
        }
        if !edited.kind.usesRoute { edited.terminal = nil }
        // 場所は、宿などなら1つ、飛行機・新幹線なら出発と到着。使わないほうは消す
        if edited.kind.usesRoute {
            edited.location = nil
        } else {
            edited.departureLocation = nil
            edited.arrivalLocation = nil
        }

        // 空欄は nil に寄せる。空文字が残ると「入力あり」と判定してしまう
        for keyPath in [\Reservation.transportNumber, \.departurePlace, \.arrivalPlace, \.seat, \.terminal] {
            let trimmed = edited[keyPath: keyPath]?.trimmingCharacters(in: .whitespacesAndNewlines)
            edited[keyPath: keyPath] = (trimmed?.isEmpty ?? true) ? nil : trimmed
        }
        edited.confirmationNumber = edited.confirmationNumber?.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.note = edited.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.linkURL = edited.linkURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let costs = costInput.result
        edited.cost = costs.cost
        edited.foreignCost = costs.foreign
        let trimmedCostNote = costNote.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.costNote = trimmedCostNote.isEmpty ? nil : trimmedCostNote

        // 直す前の予約。行程の側で名前やメモを書き換えたかどうかを見分けるのに使う
        let previous = plan.reservations.first { $0.id == edited.id }
        if let index = plan.reservations.firstIndex(where: { $0.id == edited.id }) {
            plan.reservations[index] = edited
        } else {
            plan.reservations.append(edited)
        }

        // 外貨のレートは旅行ごとに1つ（支払いだけのレートにしたものは除く）。この予約で入れたレートに、同じ通貨の費用をすべて揃える
        if let foreign = edited.foreignCost, let rate = foreign.rate, !foreign.hasCustomRate {
            plan.setExchangeRate(rate, for: foreign.currencyCode)
        }
        // 「予定から持ってくる」で選んだ予定は、新しく作らずにこの予約につなぐ（3.4）
        if addsToItinerary, let pickedScheduleItemID {
            plan.link(scheduleItemID: pickedScheduleItemID, to: edited)
        }
        // 行程との連動。オンなら行程の予定を予約に合わせる（日程タブで入れた場所やメモは残す）、
        // オフなら消す
        plan.syncScheduleItems(for: edited, previous: previous, isOn: addsToItinerary)
        // 払った人と割り勘は、予約と行程の予定の両方にそろえる（4.5）
        if splitMembers.count >= 2, payer != loadedPayer || sharers != loadedSharers {
            plan.setPayment(ofReservation: edited.id, paidBy: payer,
                            splitWith: SharedMembers.normalizedParticipants(sharers, members: splitMembers),
                            splitAmounts: splitAmounts)
        }

        viewModel.update(plan, userId: userId)

        // 1通のメールに残りの予約があれば、閉じずに次を開く
        if !pendingImports.isEmpty {
            let next = pendingImports.removeFirst()
            load(next.reservation)
            importNotes = next.notes
            return
        }
        dismiss()
    }
}

/// 種類の選択ボタン。色の出し分けを本体に書くと型チェックが重くなるため分ける
private struct ReservationKindButton: View {
    let kind: Reservation.Kind
    let isSelected: Bool
    let accent: Color
    let fill: Color
    let textColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: kind.icon)
                    .font(.system(size: 16))
                Text(kind.label)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundColor(isSelected ? accent : textColor)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(isSelected ? accent.opacity(0.16) : fill))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .stroke(isSelected ? accent : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }
}
