import Foundation
import SwiftUI

/// 旅行の費用（費用のタブ）。
///
/// 3.1 で家計簿のような作りにした。色のグラデーションや影のカード、見出しごとのアイコンをやめ、
/// 1枚の紙に「合計 → 精算 → 日ごとの明細」を細い線で区切って並べる。主役は数字で、
/// 誰が払ったか・誰と割り勘するかは金額の下に小さく添えるだけにする（`docs/設計_割り勘.md`）
struct BudgetSummaryView: View {
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.colorScheme) var colorScheme
    @ObservedObject var themeManager = ThemeManager.shared
    @EnvironmentObject var travelPlanViewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel

    let plan: TravelPlan
    /// タブに埋め込むときは true。独自のヘッダーを出さない
    var isEmbedded: Bool = false

    /// 明細を閉じている日
    @State private var collapsedDays: Set<Int> = []
    /// 払った人・割り勘する人を直している費用（支出なら中身ごと直す）
    @State private var editing: CostEditTarget?
    @State private var showsCompanionPrompt = false
    @State private var companionName = ""
    @State private var renamingCompanion: TripCompanion?
    /// 計算する通貨を変えようとしているとき、その通貨（金額が入っていればレートを聞く。3.1）
    @State private var pendingCurrency: String?
    @State private var currencyRateText = ""
    /// 予算を決める・直す（4.1）
    @State private var showsBudgetPrompt = false
    @State private var budgetText = ""
    /// 支出か精算か（4.5）
    @State private var page: CostPage = .spending
    /// 何件か選んで、払った人をまとめて変えている（4.5）
    @State private var isSelecting = false
    @State private var selection: Set<String> = []
    /// 内訳を見ている受け渡し（4.5）
    @State private var detailDebt: TripSplitLedger.PairDebt?

    /// ViewModelから最新のプランを見る。直した結果を即座に反映するため
    private var currentPlan: TravelPlan {
        travelPlanViewModel.travelPlans.first(where: { $0.id == plan.id }) ?? plan
    }

    private var myUserId: String? { authVM.userId }

    // MARK: - 色（1枚の紙の上に置く）

    private var paper: Color {
        colorScheme == .dark
            ? themeManager.currentTheme.secondaryBackgroundDark
            : themeManager.currentTheme.secondaryBackgroundLight
    }
    private var ink: Color { ThemePreset.readableText(on: paper) }
    private var faint: Color { ink.opacity(0.58) }
    private var rule: Color { ink.opacity(0.1) }
    /// 押せる文字（「済みにする」「＋ 支出を足す」など）
    private var tint: Color {
        ThemePreset.readableTintEitherWay(themeManager.currentTheme.primary, on: paper, minimum: 4.0)
    }
    private var warning: Color { ThemePreset.readableTint(themeManager.currentTheme.error, on: paper) }

    // MARK: - 金額

    private var allItems: [ScheduleItem] { currentPlan.daySchedulesInRange.flatMap(\.scheduleItems) }

    /// 行程に出ていない予約の費用（宿の予約番号と金額だけ控えた人の分も入れる）
    private var outsideReservations: [Reservation] {
        currentPlan.reservations.filter { (($0.cost ?? 0) > 0 || $0.foreignCost != nil)
            && !currentPlan.hasScheduleItems(forReservation: $0.id) }
    }

    /// 予定に使わない支出（精算の受け渡しは除く）
    private var expenses: [TripExpense] { currentPlan.split.expenses.filter { !$0.settles } }
    private var settlements: [TripExpense] { currentPlan.split.expenses.filter(\.settles) }

    // MARK: - 割り勘

    private var memberNames: [String: String] { travelPlanViewModel.memberNames(for: currentPlan.id) }
    private var members: [String] { TripSplitLedger.members(of: currentPlan, myUserId: myUserId) }
    private var entries: [TripSplitLedger.Entry] { TripSplitLedger.entries(of: currentPlan, myUserId: myUserId) }

    private func name(_ id: String) -> String {
        currentPlan.splitMemberName(id, names: memberNames, myUserId: myUserId)
    }

    private var tripDays: Int {
        Calendar.current.dayDifference(from: currentPlan.startDate, to: currentPlan.endDate) + 1
    }

    // MARK: - Body

    var body: some View {
        Group {
            if isEmbedded {
                // 親がスクロールを持つので、ここでは入れ子にしない
                content
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 30)
            } else {
                VStack(spacing: 0) {
                    header
                    ScrollView(showsIndicators: false) {
                        content
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                            .padding(.bottom, 40)
                    }
                }
                .background(Color(.systemGroupedBackground).ignoresSafeArea())
                .navigationBarHidden(true)
            }
        }
        .sheet(item: $detailDebt) { debt in
            SettlementDetailSheet(debt: debt, name: name, money: money, color: memberColor,
                                  onSettle: { withAnimation { settle(debt) } })
        }
        .sheet(item: $editing) { target in
            CostSplitEditor(target: target, plan: currentPlan, members: members, myUserId: myUserId, name: name,
                            onSave: save, onDelete: delete)
        }
        .alert("一緒に行く人", isPresented: $showsCompanionPrompt) {
            TextField("名前（父・さくら など）", text: $companionName)
            Button("足す") { addCompanion() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("アプリを使っていない人も、名前だけで割り勘に入れられます。")
        }
        .alert(currencyAlertTitle, isPresented: Binding(get: { pendingCurrency != nil },
                                                      set: { if !$0 { pendingCurrency = nil } })) {
            TextField("レート", text: $currencyRateText)
                .keyboardType(.decimalPad)
            Button("変える") { commitCurrency() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(currencyAlertMessage)
        }
        .alert(budget == nil ? String(localized: "予算を決める") : String(localized: "予算を直す"), isPresented: $showsBudgetPrompt) {
            TextField(CurrencyCatalog.unitLabel(of: currentPlan.currencyCode), text: $budgetText)
                .keyboardType(.decimalPad)
            Button(String(localized: "決める")) { commitBudget() }
            if budget != nil {
                Button(String(localized: "予算をなくす"), role: .destructive) { updatePlan { $0.split.budget = nil } }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この旅行に使うつもりの金額です。使った金額と比べて、あといくら使えるかを出します。")
        }
        .alert("名前を変える", isPresented: Binding(get: { renamingCompanion != nil },
                                                set: { if !$0 { renamingCompanion = nil } })) {
            TextField("名前", text: $companionName)
            Button("変える") { renameCompanion() }
            Button("キャンセル", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            Button { presentationMode.wrappedValue.dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundColor(.primary)
                    .frame(width: 36, height: 36)
            }
            Spacer()
            VStack(spacing: 1) {
                Text("費用").font(.headline)
                Text(currentPlan.title).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// 費用の画面のページ（4.5）。「支出」と「精算」に分けて、1ページずつを短くする
    /// （「画面も操作もごちゃごちゃ」というご意見から）
    enum CostPage: Hashable {
        case spending
        case settlement
    }

    private var content: some View {
        VStack(spacing: 14) {
            Picker(String(localized: "表示"), selection: $page) {
                Text("支出").tag(CostPage.spending)
                Text("精算").tag(CostPage.settlement)
            }
            .pickerStyle(.segmented)

            if page == .spending {
                spendingPage
            } else {
                settlementPage
            }
        }
    }

    // MARK: - 計算する通貨（3.1）

    /// この旅行の金額を何の通貨で計算するか。海外に住んでいる人は、ユーロなどで合計・割り勘できる
    private var currencyRow: some View {
        HStack(spacing: 8) {
            Text("計算する通貨")
                .font(.footnote)
                .foregroundColor(faint)
            Spacer()
            Menu {
                ForEach(CurrencyCatalog.common, id: \.self) { code in
                    Button {
                        chooseCurrency(code)
                    } label: {
                        let title = "\(CurrencyCatalog.shortName(of: code))（\(code)）"
                        if code == currentPlan.currencyCode { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("\(CurrencyCatalog.shortName(of: currentPlan.currencyCode))（\(currentPlan.currencyCode)）")
                        .font(.footnote.weight(.semibold))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundColor(tint)
            }
            .accessibilityLabel(Text("計算する通貨：\(CurrencyCatalog.shortName(of: currentPlan.currencyCode))"))
        }
        .padding(.horizontal, 4)
    }

    private var currencyAlertTitle: String {
        guard let code = pendingCurrency else { return "" }
        return String(localized: "\(CurrencyCatalog.shortName(of: code))で計算する")
    }

    private var currencyAlertMessage: String {
        guard let code = pendingCurrency else { return "" }
        let current = currentPlan.currencyCode
        // 円に戻すときは「1 HKD が何円か」で聞く。「1 円が何 HKD か」で聞くと、
        // ふだんの向き（1 HKD = 20 円）の数字を入れてしまい、金額が 1/400 になっていた（ご報告から。3.8）
        let question = asksRateInverted
            ? String(localized: "1 \(current) が何円かを入れてください。")
            : String(localized: "1 \(code) が何\(CurrencyCatalog.unitLabel(of: current))かを入れてください。")
        return question
            + String(localized: "入っている金額を、このレートで\(CurrencyCatalog.shortName(of: code))に直します（入れた数字は残るので、あとからレートを直せます）。")
    }

    /// 円に戻すときは、今の通貨 1 単位が何円かで聞く
    private var asksRateInverted: Bool {
        pendingCurrency == CurrencyCatalog.yen
    }

    /// 前にその通貨で入れていた費用があれば、そのときのレートを入れておく
    /// （円 → 香港ドル → 円と戻すとき、行きと同じレートで戻せば金額も元に戻る）
    private func suggestedRateText(for code: String) -> String {
        guard let rate = currentPlan.exchangeRate(for: code), rate > 0 else { return "" }
        guard code == CurrencyCatalog.yen else { return CurrencyCatalog.editingText(rate) }
        return CurrencyCatalog.editingText((1 / rate * 1_000_000).rounded() / 1_000_000)
    }

    /// 金額が入っていなければすぐ変える。入っていれば、直すためのレートを聞く
    private func chooseCurrency(_ code: String) {
        guard code != currentPlan.currencyCode else { return }
        if currentPlan.hasAnyAmount {
            currencyRateText = suggestedRateText(for: code)
            pendingCurrency = code
        } else {
            applyCurrency(code, rate: nil)
        }
    }

    private func commitCurrency() {
        guard let code = pendingCurrency,
              let entered = CurrencyCatalog.parse(currencyRateText), entered > 0 else {
            pendingCurrency = nil
            return
        }
        // changeCurrency は「新しい通貨 1 単位が今の通貨でいくらか」で受け取る
        let rate = asksRateInverted ? 1 / entered : entered
        applyCurrency(code, rate: rate)
        pendingCurrency = nil
    }

    private func applyCurrency(_ code: String, rate: Double?) {
        updatePlan { $0.changeCurrency(to: code, rate: rate) }
        // 次に作る旅行も、この通貨から始める
        CurrencyCatalog.preferredTripCurrency = code
    }

    // MARK: - 支出のページ（4.5）

    /// 自分で決めた予算（4.1）。nil なら決めていない
    private var budget: Double? { currentPlan.split.budget }

    private var paidEntries: [TripSplitLedger.Entry] { entries.filter(\.isPaid) }
    /// 払ったものの合計
    private var paidTotal: Double { paidEntries.map(\.amount).reduce(0, +) }
    /// まだ払っていない予定・予約の合計（見込み）
    private var unpaidTotal: Double { entries.filter { !$0.isPaid }.map(\.amount).reduce(0, +) }

    private var spendingPage: some View {
        VStack(spacing: 14) {
            card { totalSection }

            Button { editing = .newExpense } label: {
                Label("支出を足す", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(ThemePreset.readableText(on: tint))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(tint))
            }
            .buttonStyle(.plain)

            if ledgerGroups.isEmpty {
                Text("予定や予約に金額を入れるか、「支出を足す」から入れると、ここに出ます。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            } else {
                card { ledgerSection }
            }

            if !foreignRates.isEmpty {
                card { exchangeRateSection }
            }
            currencyRow
        }
    }

    /// 1枚の紙
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous).fill(paper))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous).stroke(rule, lineWidth: 1))
    }

    /// 払った合計を大きく、まだ払っていない予定と予算を小さく
    private var totalSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("払った合計")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(faint)
                Spacer()
                Text("\(tripDays)日間").font(.footnote).foregroundColor(faint)
            }
            Text(money(paidTotal))
                .font(.system(size: 36, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: paidTotal))
                .animation(.snappy, value: paidTotal)
                .foregroundColor(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if unpaidTotal > 0 {
                HStack {
                    Text("まだ払っていない予定")
                    Spacer()
                    Text(money(unpaidTotal)).monospacedDigit()
                }
                .font(.footnote)
                .foregroundColor(faint)
            }
            if let budget {
                budgetLine(against: budget)
                    .padding(.top, 6)
                HStack {
                    Text("予算 \(money(budget))")
                    Spacer()
                    Text(budgetDifferenceText(budget))
                        .foregroundColor(paidTotal + unpaidTotal > budget ? warning : faint)
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundColor(faint)
            }
            budgetButton
        }
        .padding(.vertical, 18)
    }

    /// 予算を決める・直す（4.1）
    private var budgetButton: some View {
        Button {
            budgetText = budget.map { CurrencyCatalog.editingText($0) } ?? ""
            showsBudgetPrompt = true
        } label: {
            Text(budget == nil ? String(localized: "＋ 予算を決める") : String(localized: "予算を直す"))
                .font(.footnote.weight(.semibold))
                .foregroundColor(tint)
                .padding(.top, 4)
        }
        .buttonStyle(.plain)
    }

    /// 予算に対して、払った分（濃い線）と、まだ払っていない予定（薄い線）がどこまでか
    private func budgetLine(against reference: Double) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let paidRatio = min(paidTotal / max(reference, 1), 1)
            let allRatio = min((paidTotal + unpaidTotal) / max(reference, 1), 1)
            let over = paidTotal + unpaidTotal > reference
            ZStack(alignment: .leading) {
                Capsule().fill(rule)
                Capsule().fill((over ? warning : ink).opacity(0.3))
                    .frame(width: max(width * CGFloat(allRatio), 3))
                Capsule().fill(over ? warning : ink.opacity(0.75))
                    .frame(width: max(width * CGFloat(paidRatio), 3))
            }
        }
        .frame(height: 4)
    }

    /// 払った分とまだ払っていない予定を合わせて、予算まであといくらか
    private func budgetDifferenceText(_ budget: Double) -> String {
        let difference = paidTotal + unpaidTotal - budget
        if difference > 0 { return String(localized: "予算を \(money(difference)) 超えています") }
        if difference < 0 { return String(localized: "あと \(money(-difference))") }
        return String(localized: "予算どおり")
    }

    private func commitBudget() {
        let value = CurrencyCatalog.parse(budgetText)
        updatePlan { $0.split.budget = value.flatMap { $0 > 0 ? $0 : nil } }
    }

    // MARK: - 明細（支出のページ）

    private struct LedgerRow: Identifiable {
        var id: String
        var target: CostEditTarget
        var title: String
        var amount: Double?
        /// 予算と実際の額が違うときの予算
        var budget: Double?
        var foreignText: String?
        var missingRate: Bool
        var note: String?
        var paidBy: String?
        var splitWith: [String]?
        var splitAmounts: [String: Double]? = nil
        /// もう払ったか（4.5）
        var isPaid: Bool
        /// 出発前に払ったもの（4.2）
        var prepaid = false
        /// 「まだ払っていない」に戻せるか。実際の金額を入れた予定・支払い済み・足した支出は払ったもの
        var canUnpay: Bool
    }

    private struct LedgerGroup: Identifiable {
        var id: String
        var title: String
        var subtitle: String?
        var dayNumber: Int?
        var rows: [LedgerRow]
        var total: Double { rows.compactMap(\.amount).reduce(0, +) }
    }

    private func itemRow(_ item: ScheduleItem, fallback: String?) -> LedgerRow {
        let paid = TripSplitLedger.isPaid(item, in: currentPlan)
        let prepaid = currentPlan.isPrepaid(item)
        return LedgerRow(id: item.id, target: .scheduleItem(item.id), title: item.title,
                         amount: item.actualCost ?? item.cost,
                         budget: item.actualCost != nil && item.cost != nil && item.cost != item.actualCost ? item.cost : nil,
                         foreignText: Self.foreignText(item.foreignCost),
                         missingRate: item.foreignCost != nil && item.foreignCost?.rate == nil,
                         note: item.costNote ?? item.reservationId.flatMap { id in
                             currentPlan.reservations.first { $0.id == id }?.costNote },
                         paidBy: item.paidBy ?? (paid ? fallback : nil), splitWith: item.splitWith,
                         splitAmounts: item.splitAmounts, isPaid: paid, prepaid: prepaid,
                         canUnpay: paidOnly && item.actualCost == nil && !prepaid)
    }

    private func reservationRow(_ reservation: Reservation, fallback: String?) -> LedgerRow {
        let paid = TripSplitLedger.isPaid(reservation, in: currentPlan)
        return LedgerRow(id: reservation.id, target: .reservation(reservation.id),
                         title: reservation.title.isEmpty ? reservation.kind.label : reservation.title,
                         amount: reservation.cost, budget: nil,
                         foreignText: Self.foreignText(reservation.foreignCost),
                         missingRate: reservation.foreignCost != nil && reservation.foreignCost?.rate == nil,
                         note: reservation.costNote, paidBy: reservation.paidBy ?? (paid ? fallback : nil),
                         splitWith: reservation.splitWith, splitAmounts: reservation.splitAmounts,
                         isPaid: paid, prepaid: reservation.prepaid == true, canUnpay: paidOnly && reservation.prepaid != true)
    }

    private func expenseRow(_ expense: TripExpense) -> LedgerRow {
        LedgerRow(id: expense.id, target: .expense(expense), title: expense.title.isEmpty ? String(localized: "支出") : expense.title,
                  amount: expense.foreignCost?.rate == nil && expense.foreignCost != nil ? nil : expense.amount,
                  budget: nil, foreignText: Self.foreignText(expense.foreignCost),
                  missingRate: expense.foreignCost != nil && expense.foreignCost?.rate == nil,
                  note: expense.note,
                  paidBy: expense.paidBy ?? TripSplitLedger.defaultPayer(of: currentPlan, myUserId: myUserId),
                  splitWith: expense.splitWith, splitAmounts: expense.splitAmounts,
                  isPaid: true, prepaid: expense.prepaid == true, canUnpay: false)
    }

    /// 出発前に払ったもの → 日ごと → 行程に無い予約 → 旅行の前後
    private var ledgerGroups: [LedgerGroup] {
        let fallback = TripSplitLedger.defaultPayer(of: currentPlan, myUserId: myUserId)
        var prepaidRows: [LedgerRow] = []
        var groups: [LedgerGroup] = currentPlan.daySchedulesInRange.compactMap { day in
            var rows = day.scheduleItems
                .filter { ($0.cost ?? 0) > 0 || ($0.actualCost ?? 0) > 0 || $0.foreignCost != nil }
                .map { itemRow($0, fallback: fallback) }
            rows += expenses.filter { currentPlan.dayNumber(of: $0.date) == day.dayNumber }.map(expenseRow)
            prepaidRows += rows.filter(\.prepaid)
            rows.removeAll(where: \.prepaid)
            guard !rows.isEmpty else { return nil }
            return LedgerGroup(id: "day\(day.dayNumber)", title: formatDate(currentPlan.date(forDay: day.dayNumber)),
                               subtitle: "Day \(day.dayNumber)", dayNumber: day.dayNumber, rows: rows)
        }
        var reservations = outsideReservations.map { reservationRow($0, fallback: fallback) }
        prepaidRows += reservations.filter(\.prepaid)
        reservations.removeAll(where: \.prepaid)
        if !reservations.isEmpty {
            groups.append(LedgerGroup(id: "reservations", title: String(localized: "予約"), subtitle: String(localized: "行程に無いもの"),
                                      dayNumber: nil, rows: reservations))
        }
        var others = expenses.filter { currentPlan.dayNumber(of: $0.date) == nil }.map(expenseRow)
        prepaidRows += others.filter(\.prepaid)
        others.removeAll(where: \.prepaid)
        if !others.isEmpty {
            groups.append(LedgerGroup(id: "others", title: String(localized: "旅行の前後"), subtitle: nil, dayNumber: nil, rows: others))
        }
        if !prepaidRows.isEmpty {
            groups.insert(LedgerGroup(id: "prepaid", title: String(localized: "出発前に払ったもの"), subtitle: nil,
                                      dayNumber: nil, rows: prepaidRows), at: 0)
        }
        return groups
    }

    private var allRows: [LedgerRow] { ledgerGroups.flatMap(\.rows) }

    private var ledgerSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if members.count >= 2 { selectionBar }
            ForEach(Array(ledgerGroups.enumerated()), id: \.element.id) { index, group in
                if index > 0 || members.count >= 2 { thinRule }
                groupHeader(group)
                if !(group.dayNumber.map(collapsedDays.contains) ?? false) {
                    VStack(spacing: 0) {
                        ForEach(group.rows) { row in ledgerRow(row) }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }

    /// 何件か選んで、払った人をまとめて変える（4.5）
    private var selectionBar: some View {
        HStack(spacing: 12) {
            if isSelecting {
                Text("\(selection.count)件を選択中")
                    .font(.footnote)
                    .foregroundColor(faint)
                Spacer()
                Menu {
                    let targets = allRows.filter { selection.contains($0.id) }
                    payerChoices(current: nil, allowsUnpaid: paidOnly) { member in
                        withAnimation { setPayer(member, for: targets) }
                        finishSelecting()
                    }
                    splitChoices(personal: nil) { personal in
                        withAnimation { setPersonal(personal, for: targets) }
                        finishSelecting()
                    }
                } label: {
                    Text("まとめて変える")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(selection.isEmpty ? faint : tint)
                }
                .disabled(selection.isEmpty)
                Button("完了") { finishSelecting() }
                .font(.footnote.weight(.semibold))
                .foregroundColor(tint)
            } else {
                Text("丸を押すと、払った人や割り勘を変えられます")
                    .font(.footnote)
                    .foregroundColor(faint)
                Spacer()
                Button("選択") { isSelecting = true }
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(tint)
            }
        }
        .buttonStyle(.plain)
        .padding(.vertical, 12)
    }

    private func finishSelecting() {
        selection = []
        isSelecting = false
    }

    private func groupHeader(_ group: LedgerGroup) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(group.title).font(.subheadline.weight(.semibold)).foregroundColor(ink)
            if let subtitle = group.subtitle {
                Text(subtitle).font(.caption).foregroundColor(faint)
            }
            Spacer(minLength: 4)
            Text(money(group.total)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundColor(ink)
            if let day = group.dayNumber {
                Image(systemName: collapsedDays.contains(day) ? "chevron.right" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(faint)
                    .frame(width: 12)
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 6)
        // Button にすると横スワイプでも反応してしまうため onTapGesture を使う
        .contentShape(Rectangle())
        .onTapGesture {
            guard let day = group.dayNumber else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                if collapsedDays.contains(day) { collapsedDays.remove(day) } else { collapsedDays.insert(day) }
            }
        }
    }

    private func ledgerRow(_ row: LedgerRow) -> some View {
        HStack(alignment: .center, spacing: 10) {
            payerBadge(row)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.subheadline).foregroundColor(row.isPaid ? ink : faint).lineLimit(1)
                if let detail = detailText(row) {
                    Text(detail).font(.caption).foregroundColor(faint).lineLimit(2)
                }
                if row.missingRate {
                    Text("レートが入っていないので、合計に入っていません")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(warning)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.amount.map(money) ?? "－")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundColor(row.isPaid ? ink : faint)
                if let budget = row.budget {
                    Text("予算 \(money(budget))").font(.caption2).monospacedDigit().foregroundColor(faint)
                } else if !row.isPaid {
                    // 「予定」はここでは実際の金額ではない見込みの意味なので、英語では予定（Plans）と分ける
                    Text(String(localized: "budget.estimateLabel", defaultValue: "予定")).font(.caption2).foregroundColor(faint)
                }
            }
            if !row.isPaid && !isSelecting {
                payButton(row)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            if isSelecting {
                if selection.contains(row.id) { selection.remove(row.id) } else { selection.insert(row.id) }
            } else {
                editing = row.target
            }
        }
        .accessibilityElement(children: .contain)
        .modifier(ExpenseDeleteMenu(expense: isSelecting ? nil : row.target.expense, onEdit: { editing = row.target },
                                    onDelete: { id in withAnimation { delete(expenseId: id) } }))
    }

    /// 行の左の丸。払った人の頭文字（押すとその場で変えられる）。まだ払っていなければ空の丸
    @ViewBuilder
    private func payerBadge(_ row: LedgerRow) -> some View {
        if isSelecting {
            Image(systemName: selection.contains(row.id) ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 24))
                .foregroundColor(selection.contains(row.id) ? tint : faint)
                .frame(width: 32, height: 32)
        } else if members.count < 2 {
            // ひとりの旅行：払ったかどうかだけ。押すと切り替える
            Button {
                guard row.isPaid ? row.canUnpay : true else { return }
                withAnimation { setPayer(row.isPaid ? nil : members.first, for: [row]) }
            } label: {
                Image(systemName: row.isPaid ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 24))
                    .foregroundColor(row.isPaid ? tint : faint)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.isPaid ? String(localized: "払った") : String(localized: "まだ払っていない"))
        } else {
            Menu {
                payerChoices(current: row.isPaid ? row.paidBy : nil, allowsUnpaid: row.canUnpay && row.isPaid) { member in
                    withAnimation { setPayer(member, for: [row]) }
                }
                if row.isPaid, let payer = row.paidBy, members.contains(payer) {
                    splitChoices(personal: splitState(row)) { personal in
                        withAnimation { setPersonal(personal, for: [row]) }
                    }
                }
            } label: {
                memberCircle(row)
            }
            .accessibilityLabel(payerAccessibilityLabel(row))
        }
    }

    private func payerAccessibilityLabel(_ row: LedgerRow) -> String {
        guard row.isPaid else { return String(localized: "まだ払っていない") }
        guard let payer = row.paidBy, members.contains(payer) else { return String(localized: "払った人が決まっていない") }
        return String(localized: "\(name(payer))が払った")
    }

    @ViewBuilder
    private func memberCircle(_ row: LedgerRow) -> some View {
        if !row.isPaid {
            Circle()
                .strokeBorder(faint, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                .frame(width: 32, height: 32)
        } else if let payer = row.paidBy, members.contains(payer) {
            MemberInitial(name: name(payer), color: memberColor(payer))
        } else {
            Circle()
                .fill(warning.opacity(0.15))
                .overlay(Text("?").font(.subheadline.weight(.bold)).foregroundColor(warning))
                .frame(width: 32, height: 32)
        }
    }

    /// 払った人の選択肢。今の人にはチェック。「まだ払っていない」に戻せるものは、その選択肢も出す
    @ViewBuilder
    private func payerChoices(current: String?, allowsUnpaid: Bool, choose: @escaping (String?) -> Void) -> some View {
        Section(String(localized: "払った人")) {
            ForEach(members, id: \.self) { member in
                Button {
                    choose(member)
                } label: {
                    if member == current { Label(name(member), systemImage: "checkmark") } else { Text(name(member)) }
                }
            }
        }
        if allowsUnpaid {
            Button {
                choose(nil)
            } label: {
                Label("まだ払っていない", systemImage: "circle.dashed")
            }
        }
    }

    /// 割り勘するか（4.5）。はじめは全員で割り勘。払った人だけの費用は「割り勘しない」に変えられる
    /// （「割り勘が強制なのをやめたい」というご意見から）。
    /// `personal` は今の状態：true = 割り勘しない、false = 全員で割り勘、nil = どちらでもない（一部の人だけ・まとめて選んだとき）
    @ViewBuilder
    private func splitChoices(personal: Bool?, choose: @escaping (Bool) -> Void) -> some View {
        Section(String(localized: "割り勘")) {
            Button {
                choose(false)
            } label: {
                if personal == false { Label("全員で割り勘", systemImage: "checkmark") } else { Text("全員で割り勘") }
            }
            Button {
                choose(true)
            } label: {
                if personal == true { Label("割り勘しない", systemImage: "checkmark") } else { Text("割り勘しない") }
            }
        }
    }

    /// 払った人だけで持つ費用か（割り勘しない）
    private func isPersonal(_ row: LedgerRow) -> Bool {
        guard let payer = row.paidBy, row.splitAmounts?.isEmpty ?? true else { return false }
        return row.splitWith == [payer]
    }

    private func splitState(_ row: LedgerRow) -> Bool? {
        if isPersonal(row) { return true }
        let allShare = (row.splitAmounts?.isEmpty ?? true)
            && TripSplitLedger.sharers(of: row.splitWith, members: members).count == members.count
        return allShare ? false : nil
    }

    /// まだ払っていない予定の右の「払った」。押して払った人を選ぶと、払ったものになる
    @ViewBuilder
    private func payButton(_ row: LedgerRow) -> some View {
        let label = Text("払った")
            .font(.caption.weight(.semibold))
            .foregroundColor(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .overlay(Capsule().stroke(tint.opacity(0.5), lineWidth: 1))
        if members.count < 2 {
            Button { withAnimation { setPayer(members.first, for: [row]) } } label: { label }
                .buttonStyle(.plain)
        } else {
            Menu {
                payerChoices(current: nil, allowsUnpaid: false) { member in
                    withAnimation { setPayer(member, for: [row]) }
                }
            } label: { label }
        }
    }

    /// 人ごとの色（丸の色）。並び順で決める
    private func memberColor(_ member: String) -> Color {
        MemberInitial.color(for: member, in: members)
    }

    /// 「2人で分ける・1人 ¥30,000」「Aをのぞく」「支払い済み」、メモ、外貨
    private func detailText(_ row: LedgerRow) -> String? {
        var parts: [String] = []
        if members.count >= 2, isPersonal(row) {
            parts.append(String(localized: "割り勘しない"))
        } else if members.count >= 2, let amount = row.amount {
            parts.append(splitText(amount: amount, splitWith: row.splitWith, splitAmounts: row.splitAmounts))
        }
        if let note = row.note, !note.isEmpty { parts.append(note) }
        if let foreign = row.foreignText { parts.append(foreign) }
        return parts.isEmpty ? nil : parts.joined(separator: " ・ ")
    }

    private func splitText(amount: Double, splitWith: [String]?, splitAmounts: [String: Double]?) -> String {
        if let splitAmounts, !splitAmounts.isEmpty { return String(localized: "金額を決めて割り勘") }
        let sharers = TripSplitLedger.sharers(of: splitWith, members: members)
        let each = money(CurrencyCatalog.round(amount / Double(max(sharers.count, 1)), code: currentPlan.currencyCode))
        if sharers.count == members.count {
            return String(localized: "\(sharers.count)人で分ける・1人 \(each)")
        }
        let excluded = members.filter { !sharers.contains($0) }
        if excluded.count < sharers.count {
            let names = excluded.map(name).joined(separator: "・")
            return String(localized: "\(names)をのぞく・1人 \(each)")
        }
        let names = sharers.map(name).joined(separator: "・")
        return String(localized: "\(names)で分ける・1人 \(each)")
    }

    // MARK: - 精算のページ（4.5）

    private var unit: Double { CurrencyCatalog.minimumUnit(of: currentPlan.currencyCode) }

    /// 払ったものだけで精算するか（4.5）。前からある旅行は false（4.4 までと同じ計算。`TripSplit.settlesPaidOnly`）
    private var paidOnly: Bool { currentPlan.split.settlesPaidOnly == true }

    private var debts: [TripSplitLedger.PairDebt] {
        // 前からある3人以上の旅行は、4.4 までと同じ「回数を減らした受け渡し」のまま出す。
        // 2人ずつに変えると、4.4 で済ませた精算と組が合わず、済んだのに受け渡しが残って見えるため。
        // （2人なら組は1つなので、どちらで出しても同じ額）
        if !paidOnly && members.count >= 3 {
            let balances = TripSplitLedger.balances(entries: entries, settlements: settlements, members: members)
            return TripSplitLedger.transfers(from: balances, unit: unit).map {
                TripSplitLedger.PairDebt(from: $0.from, to: $0.to, amount: $0.amount, lines: [])
            }
        }
        return TripSplitLedger.pairDebts(entries: entries, settlements: settlements, members: members, unit: unit)
    }

    private var settlementPage: some View {
        VStack(spacing: 14) {
            if members.count < 2 {
                card {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle(String(localized: "割り勘"))
                        Text("一緒に行く人を足すと、誰が誰にいくら払えばよいかを出します。")
                            .font(.subheadline)
                            .foregroundColor(ink)
                            .fixedSize(horizontal: false, vertical: true)
                        addCompanionButton
                    }
                    .padding(.vertical, 18)
                }
            } else {
                let unassignedRows = allRows.filter { row in
                    row.isPaid && !(row.paidBy.map(members.contains) ?? false)
                }
                if !unassignedRows.isEmpty {
                    card {
                        VStack(alignment: .leading, spacing: 0) {
                            Label(String(localized: "払った人が決まっていない費用が \(unassignedRows.count)件あります"),
                                  systemImage: "exclamationmark.circle")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(warning)
                                .padding(.top, 14)
                            Text("左の丸を押して選ぶと、精算に入ります。")
                                .font(.caption)
                                .foregroundColor(faint)
                                .padding(.bottom, 4)
                            ForEach(unassignedRows) { row in ledgerRow(row) }
                        }
                        .padding(.bottom, 8)
                    }
                }
                card { debtsSection }
                card { perPersonSection }
                card { membersSection }
                if !paidOnly {
                    card { paidOnlySwitch }
                }
                if unpaidTotal > 0 {
                    Text("まだ払っていない予定（\(money(unpaidTotal))）は、精算に入りません。「支出」で「払った」を押すと入ります。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    /// 前からある旅行で、新しい計算（払ったものだけで精算）に切り替える。はじめはオフ（4.4 までと同じ）
    private var paidOnlySwitch: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { paidOnly },
                                 set: { on in withAnimation { updatePlan { $0.split.settlesPaidOnly = on ? true : nil } } })) {
                Text("払ったものだけで精算する")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(ink)
            }
            .tint(tint)
            Text("オンにすると、まだ払っていない予定は精算に入らず、「支出」で「払った」を押したものだけで計算します。")
                .font(.caption)
                .foregroundColor(faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 16)
    }

    private var debtsSection: some View {
        let debts = debts
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle(String(localized: "誰が誰に払うか"))
                Spacer()
                // 受け渡しを文字にして、LINE などで同行者に送る
                if !paidEntries.isEmpty {
                    ShareLink(item: settlementText(debts: debts)) {
                        Label("送る", systemImage: "square.and.arrow.up")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(tint)
                    }
                }
            }
            if debts.isEmpty {
                Text(paidEntries.isEmpty ? String(localized: "払ったものを入れると、ここに受け渡しが出ます。") : String(localized: "精算はいりません。"))
                    .font(.subheadline)
                    .foregroundColor(faint)
            } else {
                VStack(spacing: 10) {
                    ForEach(debts) { debt in debtRow(debt) }
                }
            }
            if !settlements.isEmpty { settledList }
        }
        .padding(.vertical, 18)
    }

    /// 受け渡し1つ。押すと内訳の画面を開く
    private func debtRow(_ debt: TripSplitLedger.PairDebt) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                MemberInitial(name: name(debt.from), color: memberColor(debt.from), size: 24)
                Text(name(debt.from)).font(.subheadline.weight(.semibold)).foregroundColor(ink).lineLimit(1)
                Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundColor(faint)
                MemberInitial(name: name(debt.to), color: memberColor(debt.to), size: 24)
                Text(name(debt.to)).font(.subheadline.weight(.semibold)).foregroundColor(ink).lineLimit(1)
                Spacer(minLength: 4)
                Text(money(debt.amount))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundColor(ink)
            }
            HStack {
                if !debt.lines.isEmpty {
                    Text("内訳を見る")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(tint)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundColor(tint)
                }
                Spacer()
                Button("済みにする") { withAnimation { settle(debt) } }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(tint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .overlay(Capsule().stroke(tint.opacity(0.5), lineWidth: 1))
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(name(debt.from))から\(name(debt.to))への\(money(debt.amount))を済みにする")
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous).fill(rule.opacity(0.6)))
        .contentShape(Rectangle())
        .onTapGesture { if !debt.lines.isEmpty { detailDebt = debt } }
        .accessibilityAddTraits(.isButton)
    }

    /// 送る精算の文：受け渡しと、それぞれの内訳
    private func settlementText(debts: [TripSplitLedger.PairDebt]) -> String {
        var lines = [String(localized: "\(currentPlan.title)（\(TravelPlanTextExporter.dateString(currentPlan.startDate))〜\(TravelPlanTextExporter.dateString(currentPlan.endDate))）の精算"), ""]
        if debts.isEmpty {
            lines.append(String(localized: "精算はいりません。"))
        }
        for debt in debts {
            lines.append("\(name(debt.from)) → \(name(debt.to))　\(money(debt.amount))")
            for line in debt.lines {
                lines.append("　\(lineTitle(line))　\(signedMoney(line.amount))")
            }
            lines.append("")
        }
        if !settlements.isEmpty {
            lines.append(String(localized: "済み"))
            lines += settlements.map {
                "\(name($0.paidBy ?? "")) → \(name($0.splitWith?.first ?? ""))　\(money($0.amount))"
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func lineTitle(_ line: TripSplitLedger.PairLine) -> String {
        switch line.kind {
        case .owed, .offset:
            return String(localized: "\(line.title)（\(name(line.paidBy))払い \(money(line.total))）")
        case .settled:
            return String(localized: "済ませた精算")
        }
    }

    private func signedMoney(_ amount: Double) -> String {
        amount < 0 ? "−" + money(-amount) : money(amount)
    }

    /// 済ませた受け渡し。「取り消す」で、まだ済んでいないことに戻す
    private var settledList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("済み").font(.caption.weight(.semibold)).foregroundColor(faint)
            ForEach(settlements) { settlement in
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").font(.caption2.weight(.bold))
                    Text("\(name(settlement.paidBy ?? "")) → \(name(settlement.splitWith?.first ?? ""))")
                    Spacer()
                    Text(money(settlement.amount)).monospacedDigit()
                    Button("取り消す") {
                        withAnimation { delete(expenseId: settlement.id) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(tint)
                    .padding(.leading, 6)
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(name(settlement.paidBy ?? ""))から\(name(settlement.splitWith?.first ?? ""))への精算の「済み」を取り消す")
                }
                .font(.caption)
                .foregroundColor(faint)
            }
        }
        .padding(.top, 4)
    }

    /// ひとりずつ：払った額・負担する額・差し引き
    private var perPersonSection: some View {
        let balances = TripSplitLedger.balances(entries: entries, settlements: [], members: members)
        return VStack(spacing: 8) {
            HStack {
                sectionTitle(String(localized: "ひとりずつ"))
                Spacer()
                Text("払った").frame(width: 78, alignment: .trailing)
                Text("負担").frame(width: 78, alignment: .trailing)
            }
            .font(.caption2.weight(.semibold))
            .foregroundColor(faint)
            ForEach(balances, id: \.member) { balance in
                HStack(spacing: 8) {
                    MemberInitial(name: name(balance.member), color: memberColor(balance.member), size: 22)
                    Text(name(balance.member)).lineLimit(1)
                    Spacer()
                    Text(money(balance.paid)).frame(width: 78, alignment: .trailing)
                    Text(money(balance.share)).frame(width: 78, alignment: .trailing)
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundColor(ink)
            }
        }
        .padding(.vertical, 18)
    }

    private var membersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(String(localized: "一緒に行く人"))
            membersRow
            if !currentPlan.split.companions.isEmpty {
                Text("名前を長押しすると、名前を変えたり外したりできます。")
                    .font(.caption2)
                    .foregroundColor(faint)
            }
        }
        .padding(.vertical, 18)
    }

    /// 割り勘に入る人。同行者は長押しで名前を変えたり外したりできる
    private var membersRow: some View {
        ChipFlowLayout(spacing: 6) {
            ForEach(members, id: \.self) { member in
                let companion = currentPlan.split.companions.first { $0.id == member }
                HStack(spacing: 6) {
                    MemberInitial(name: name(member), color: memberColor(member), size: 20)
                    Text(name(member))
                        .font(.caption)
                        .foregroundColor(ink)
                }
                .padding(.leading, 4)
                .padding(.trailing, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(rule))
                .contextMenu {
                    if let companion {
                        Button("名前を変える", systemImage: "pencil") {
                            companionName = companion.name
                            renamingCompanion = companion
                        }
                        Button("割り勘から外す", systemImage: "person.badge.minus", role: .destructive) {
                            removeCompanion(companion)
                        }
                    }
                }
            }
            addCompanionButton
        }
    }

    private var addCompanionButton: some View {
        Button {
            companionName = ""
            showsCompanionPrompt = true
        } label: {
            Label("一緒に行く人", systemImage: "plus")
                .font(.caption.weight(.semibold))
                .foregroundColor(tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .overlay(Capsule().stroke(tint.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var thinRule: some View {
        Rectangle().fill(rule).frame(height: 1)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundColor(faint)
    }

    // MARK: - 外貨のレート

    /// この旅行で使っている外貨（円は除く）。通貨コード順
    private var foreignRates: [(code: String, rate: Double?)] {
        currentPlan.exchangeRates
            .filter { $0.key != currentPlan.currencyCode }
            .map { (code: $0.key, rate: $0.value) }
            .sorted { $0.code < $1.code }
    }

    /// 旅行ごとのレート。ここで直すと、その通貨の費用がすべて円に直し直される
    private var exchangeRateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(String(localized: "為替レート")).padding(.top, 16)
            ForEach(foreignRates, id: \.code) { entry in
                ExchangeRateRow(code: entry.code, rate: entry.rate, baseCurrency: currentPlan.currencyCode,
                                textColor: ink, secondaryText: faint,
                                errorColor: warning) { newRate in
                    updatePlan { $0.setExchangeRate(newRate, for: entry.code) }
                }
            }
            Text("両替したときのレートを入れてください。その通貨の費用は、すべてこのレートで\(CurrencyCatalog.shortName(of: currentPlan.currencyCode))に直して合計します。")
                .font(.caption2)
                .foregroundColor(faint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
        }
    }

    // MARK: - 保存

    private func updatePlan(_ change: (inout TravelPlan) -> Void) {
        guard let userId = myUserId else { return }
        var updated = currentPlan
        change(&updated)
        travelPlanViewModel.update(updated, userId: userId)
    }

    private func save(_ result: CostSplitEditor.Result) {
        updatePlan { plan in
            switch result {
            case .assignment(let target, let paidBy, let splitWith, let splitAmounts, let prepaid):
                switch target {
                case .scheduleItem(let id):
                    for d in plan.daySchedules.indices {
                        if let i = plan.daySchedules[d].scheduleItems.firstIndex(where: { $0.id == id }) {
                            plan.daySchedules[d].scheduleItems[i].paidBy = paidBy
                            plan.daySchedules[d].scheduleItems[i].splitWith = splitWith
                            plan.daySchedules[d].scheduleItems[i].splitAmounts = splitAmounts
                            // 予約から作った予定は、予約の側にも入れる（宿の2泊分の予定などがそろうように）
                            if let reservationId = plan.daySchedules[d].scheduleItems[i].reservationId,
                               let r = plan.reservations.firstIndex(where: { $0.id == reservationId }) {
                                plan.reservations[r].prepaid = prepaid
                                plan.daySchedules[d].scheduleItems[i].prepaid = nil
                                // 払った人と割り勘も、予約とその予定すべてにそろえる（4.5）
                                plan.setPayment(ofReservation: reservationId, paidBy: paidBy, splitWith: splitWith,
                                                splitAmounts: splitAmounts)
                            } else {
                                plan.daySchedules[d].scheduleItems[i].prepaid = prepaid
                            }
                        }
                    }
                case .reservation(let id):
                    if let i = plan.reservations.firstIndex(where: { $0.id == id }) {
                        plan.reservations[i].paidBy = paidBy
                        plan.reservations[i].splitWith = splitWith
                        plan.reservations[i].splitAmounts = splitAmounts
                        plan.reservations[i].prepaid = prepaid
                    }
                case .expense, .newExpense:
                    break
                }
            case .expense(let expense):
                if let i = plan.split.expenses.firstIndex(where: { $0.id == expense.id }) {
                    plan.split.expenses[i] = expense
                } else {
                    plan.split.expenses.append(expense)
                }
                // 外貨で入れたら、同じ旅行の同じ通貨をこのレートにそろえる（予定で入れたときと同じ。4.4）
                if let foreign = expense.foreignCost, let rate = foreign.rate, !foreign.hasCustomRate {
                    plan.setExchangeRate(rate, for: foreign.currencyCode)
                }
            }
        }
    }

    private func delete(expenseId: String) {
        updatePlan { $0.split.expenses.removeAll { $0.id == expenseId } }
    }

    private func settle(_ debt: TripSplitLedger.PairDebt) {
        updatePlan {
            $0.split.expenses.append(.settlement(from: debt.from, to: debt.to, amount: debt.amount, date: Date()))
        }
    }

    /// 払った人を変える（4.5）。nil なら「まだ払っていない」（予定・予約だけ。足した支出は払った人を外さない）
    /// 割り勘しない費用は、払った人を変えると、新しく払った人だけの費用になる
    private func setPayer(_ member: String?, for rows: [LedgerRow]) {
        modifyCosts(rows) { row, paidBy, splitWith, _ in
            if case .expense = row.target, member == nil { return }
            let personal = isPersonal(row)
            paidBy = member
            if personal { splitWith = member.map { [$0] } }
        }
    }

    /// 割り勘しない（払った人だけで持つ）か、全員で割り勘にするか（4.5）。
    /// 割り勘しないは「割り勘する人＝払った人だけ」として持つので、保存の形は変わらず、前のバージョンでも同じ精算になる
    private func setPersonal(_ personal: Bool, for rows: [LedgerRow]) {
        let targets = personal ? rows.filter { $0.isPaid && ($0.paidBy.map(members.contains) ?? false) } : rows
        modifyCosts(targets) { row, _, splitWith, splitAmounts in
            splitWith = personal ? row.paidBy.map { [$0] } : nil
            splitAmounts = nil
        }
    }

    /// 予定・予約・支出の、払った人と割り勘を書き換える
    private func modifyCosts(_ rows: [LedgerRow],
                             _ change: (LedgerRow, inout String?, inout [String]?, inout [String: Double]?) -> Void) {
        updatePlan { plan in
            for row in rows {
                switch row.target {
                case .scheduleItem(let id):
                    for d in plan.daySchedules.indices {
                        if let i = plan.daySchedules[d].scheduleItems.firstIndex(where: { $0.id == id }) {
                            var item = plan.daySchedules[d].scheduleItems[i]
                            change(row, &item.paidBy, &item.splitWith, &item.splitAmounts)
                            plan.daySchedules[d].scheduleItems[i] = item
                            // 予約から作った予定なら、予約の側（予約確認の画面）にもそろえる
                            if let reservationId = item.reservationId {
                                plan.setPayment(ofReservation: reservationId, paidBy: item.paidBy,
                                                splitWith: item.splitWith, splitAmounts: item.splitAmounts)
                            }
                        }
                    }
                case .reservation(let id):
                    if let i = plan.reservations.firstIndex(where: { $0.id == id }) {
                        var reservation = plan.reservations[i]
                        change(row, &reservation.paidBy, &reservation.splitWith, &reservation.splitAmounts)
                        plan.reservations[i] = reservation
                    }
                case .expense(let expense):
                    if let i = plan.split.expenses.firstIndex(where: { $0.id == expense.id }) {
                        var updated = plan.split.expenses[i]
                        change(row, &updated.paidBy, &updated.splitWith, &updated.splitAmounts)
                        plan.split.expenses[i] = updated
                    }
                case .newExpense:
                    break
                }
            }
        }
    }

    private func addCompanion() {
        let trimmed = companionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updatePlan { $0.split.companions.append(TripCompanion(name: trimmed)) }
    }

    private func renameCompanion() {
        let trimmed = companionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let companion = renamingCompanion, !trimmed.isEmpty else { return }
        updatePlan { plan in
            if let i = plan.split.companions.firstIndex(where: { $0.id == companion.id }) {
                plan.split.companions[i].name = trimmed
            }
        }
        renamingCompanion = nil
    }

    /// 同行者を外す。その人が払った費用は「払った人が未定」に、その人が負担していた分は残りの人で分ける
    private func removeCompanion(_ companion: TripCompanion) {
        updatePlan { $0.split.companions.removeAll { $0.id == companion.id } }
    }

    // MARK: - Helpers

    /// 外貨の元の金額の書き方。実績があれば実績、無ければ予算
    private static func foreignText(_ foreign: ForeignCost?) -> String? {
        guard let foreign, let amount = foreign.actualAmount ?? foreign.amount else { return nil }
        let text = CurrencyCatalog.format(amount, code: foreign.currencyCode)
        // この支払いだけのレートなら、そのレートも書く（4.0）
        guard foreign.hasCustomRate, let rate = foreign.rate else { return text }
        return "\(text)（1\(foreign.currencyCode)=\(CurrencyCatalog.editingText(rate))）"
    }

    /// この旅行の通貨での書き方（"¥12,000" / "€95.50"。3.1）
    private func money(_ amount: Double) -> String {
        currentPlan.money(amount)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter.japanese
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        return formatter.string(from: date)
    }
}

// MARK: - 受け渡しの内訳（4.5）

/// 「A → B ¥26,000」の内訳。2人のあいだの費用を1件ずつ、相手の分を足し、差し引きを出す
/// （「誰が誰にいくら払わないといけないのか、詳細つきで見たい」というご要望から）
private struct SettlementDetailSheet: View {
    let debt: TripSplitLedger.PairDebt
    let name: (String) -> String
    let money: (Double) -> String
    let color: (String) -> Color
    let onSettle: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var owed: [TripSplitLedger.PairLine] { debt.lines.filter { $0.kind == .owed } }
    private var offset: [TripSplitLedger.PairLine] { debt.lines.filter { $0.kind == .offset } }
    private var settled: [TripSplitLedger.PairLine] { debt.lines.filter { $0.kind == .settled } }

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private var style: AppEditorStyle { AppEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme) }

    var body: some View {
        AppEditorScaffold(title: String(localized: "内訳"), actionTitle: String(localized: "済みにする"),
                          onClose: { dismiss() },
                          onAction: {
                              onSettle()
                              dismiss()
                          }) {
            AppEditorSection {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        person(debt.from)
                        Image(systemName: "arrow.right").font(.headline).foregroundColor(style.secondary)
                        person(debt.to)
                    }
                    Text("\(name(debt.from))が\(name(debt.to))に払う")
                        .font(.subheadline)
                        .foregroundColor(style.secondary)
                    Text(money(debt.amount))
                        .font(.system(size: 36, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(style.text)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            if !owed.isEmpty {
                AppEditorSection(title: String(localized: "\(name(debt.to))が払ったもの（\(name(debt.from))の分）"),
                                 icon: "arrow.down.left.circle.fill") {
                    linesCard(owed)
                }
            }
            if !offset.isEmpty {
                AppEditorSection(title: String(localized: "\(name(debt.from))が払ったもの（\(name(debt.to))の分を差し引く）"),
                                 icon: "arrow.up.right.circle.fill") {
                    linesCard(offset)
                }
            }
            if !settled.isEmpty {
                AppEditorSection(title: String(localized: "済ませた精算"), icon: "checkmark.circle.fill") {
                    VStack(spacing: 0) {
                        ForEach(settled) { line in
                            HStack {
                                Text(line.amount < 0 ? String(localized: "渡した") : String(localized: "受け取った"))
                                Spacer()
                                Text(signed(line.amount)).monospacedDigit()
                            }
                            .font(.subheadline)
                            .foregroundColor(style.text)
                            .padding(14)
                        }
                    }
                    .background(style.field)
                    .cornerRadius(AppRadius.medium)
                }
            }
            AppEditorSection(showsRule: false) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("差し引き").font(.headline)
                        Spacer()
                        Text(money(debt.amount)).font(.headline).monospacedDigit()
                    }
                    .foregroundColor(style.text)
                    .padding(14)
                    .background(style.accent.opacity(0.12))
                    .cornerRadius(AppRadius.medium)
                    Text("金額は、1人分を通貨のいちばん小さい単位で四捨五入しています。")
                        .font(.caption)
                        .foregroundColor(style.secondary)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func person(_ member: String) -> some View {
        VStack(spacing: 4) {
            MemberInitial(name: name(member), color: color(member), size: 48)
            Text(name(member)).font(.caption.weight(.semibold)).foregroundColor(style.text).lineLimit(1)
        }
    }

    private func linesCard(_ lines: [TripSplitLedger.PairLine]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                if index > 0 { Rectangle().fill(style.rule).frame(height: 1).padding(.leading, 14) }
                lineRow(line).padding(14)
            }
        }
        .background(style.field)
        .cornerRadius(AppRadius.medium)
    }

    private func lineRow(_ line: TripSplitLedger.PairLine) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title.isEmpty ? String(localized: "支出") : line.title)
                    .font(.subheadline)
                    .foregroundColor(style.text)
                Text("\(money(line.total)) のうち")
                    .font(.caption)
                    .foregroundColor(style.secondary)
            }
            Spacer()
            Text(signed(line.amount))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(line.amount < 0 ? style.secondary : style.text)
        }
    }

    private func signed(_ amount: Double) -> String {
        amount < 0 ? "−" + money(-amount) : money(amount)
    }
}

// MARK: - 直す費用

/// 費用の画面で押したもの
/// 足した支出は、長押しでも消せる（押して開く画面のいちばん下まで行かなくてよいように。ご意見から。4.3）。
/// 予定・予約の費用は、それぞれの画面で消すので出さない
private struct ExpenseDeleteMenu: ViewModifier {
    let expense: TripExpense?
    let onEdit: () -> Void
    let onDelete: (String) -> Void

    func body(content: Content) -> some View {
        if let expense {
            content
                .contextMenu {
                    Button(action: onEdit) { Label("編集", systemImage: "pencil") }
                    Button(role: .destructive) { onDelete(expense.id) } label: { Label("この支出を削除", systemImage: "trash") }
                }
                .accessibilityAction(named: Text("この支出を削除")) { onDelete(expense.id) }
        } else {
            content
        }
    }
}

enum CostEditTarget: Identifiable, Hashable {
    case scheduleItem(String)
    case reservation(String)
    case expense(TripExpense)
    case newExpense

    var id: String {
        switch self {
        case .scheduleItem(let id): return "item-\(id)"
        case .reservation(let id): return "reservation-\(id)"
        case .expense(let expense): return "expense-\(expense.id)"
        case .newExpense: return "new-expense"
        }
    }

    /// 足した支出のとき、その支出
    var expense: TripExpense? {
        if case .expense(let expense) = self { return expense }
        return nil
    }
}

extension TripExpense: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// 払った人と割り勘する人を選ぶ。支出なら、何に・いくら・いつも直せる
private struct CostSplitEditor: View {
    enum Result {
        case assignment(CostEditTarget, paidBy: String?, splitWith: [String]?, splitAmounts: [String: Double]?, prepaid: Bool?)
        case expense(TripExpense)
    }

    let target: CostEditTarget
    let plan: TravelPlan
    let members: [String]
    let myUserId: String?
    let name: (String) -> String
    let onSave: (Result) -> Void
    let onDelete: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    /// 支出の金額。旅行の通貨でも外貨でも入れられる（4.4。ご要望から）
    @State private var costInput = CostInput()
    /// 支出のメモ（4.0）
    @State private var note = ""
    @State private var date = Date()
    @State private var payer: String?
    @State private var sharers: Set<String> = []
    /// 人ごとに金額を決めるか（決めなければ均等）
    @State private var byAmount = false
    /// 人ごとの金額の入力（空なら、残りを同じ額ずつ）
    @State private var amountTexts: [String: String] = [:]
    /// もう払ってあるか（4.2）
    @State private var prepaid = false
    @FocusState private var amountFocused: Bool

    private var isExpense: Bool {
        switch target {
        case .expense, .newExpense: return true
        default: return false
        }
    }

    private var existingExpense: TripExpense? {
        if case .expense(let expense) = target { return expense }
        return nil
    }

    /// 選んでいる費用の名前と金額（予定・予約のとき）
    private var summary: (title: String, amount: Double?) {
        switch target {
        case .scheduleItem(let id):
            let item = plan.daySchedules.flatMap(\.scheduleItems).first { $0.id == id }
            return (item?.title ?? "", item.flatMap { $0.actualCost ?? $0.cost })
        case .reservation(let id):
            let reservation = plan.reservations.first { $0.id == id }
            return (reservation?.title ?? "", reservation?.cost)
        default:
            return ("", nil)
        }
    }

    /// 入れた金額（選んだ通貨で）
    private var enteredAmount: Double? { costInput.amount.flatMap { $0 > 0 ? $0 : nil } }

    /// 旅行の通貨での金額。外貨でレートが無ければ nil
    private var amount: Double? { enteredAmount == nil ? nil : costInput.result.cost }

    private var tripRates: [String: Double?] { plan.exchangeRates }

    /// 分ける元の金額
    private var total: Double? { isExpense ? amount : summary.amount }

    /// 金額を決めた人の額（チェックの付いた人だけ）
    private var fixedAmounts: [String: Double] {
        var result: [String: Double] = [:]
        for member in chosenSharers {
            if let value = amountTexts[member].flatMap(CurrencyCatalog.parse) { result[member] = value }
        }
        return result
    }

    /// 金額を決めていない人の、1人あたり
    private var restShare: Double? {
        guard let total else { return nil }
        let rest = chosenSharers.filter { fixedAmounts[$0] == nil }
        guard !rest.isEmpty else { return nil }
        return max(total - fixedAmounts.values.reduce(0, +), 0) / Double(rest.count)
    }

    /// 決めた額が合っていない理由（合っていれば nil）
    private var amountProblem: String? {
        guard byAmount, let total else { return nil }
        let fixedTotal = fixedAmounts.values.reduce(0, +)
        if fixedTotal > total + 0.5 {
            return String(localized: "決めた額が \(TravelPlanTextExporter.currency(fixedTotal - total, code: plan.currencyCode)) 多すぎます")
        }
        if fixedAmounts.count == chosenSharers.count, abs(fixedTotal - total) >= 0.5 {
            return String(localized: "全員の額の合計が \(TravelPlanTextExporter.currency(total - fixedTotal, code: plan.currencyCode)) 足りません")
        }
        return nil
    }

    private var canSave: Bool { (!isExpense || enteredAmount != nil) && amountProblem == nil }

    // MARK: 色（アプリのほかの編集画面と同じ）

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private var style: AppEditorStyle { AppEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme) }
    private var ink: Color { style.text }
    private var faint: Color { style.secondary }
    private var fieldFill: Color { style.field }
    private var tint: Color { style.accent }
    private var warning: Color { style.error }

    private func money(_ value: Double) -> String {
        TravelPlanTextExporter.currency(CurrencyCatalog.round(value, code: plan.currencyCode), code: plan.currencyCode)
    }

    /// 1人分（いまの選び方で）
    private var previewShares: [String: Double] {
        guard let total else { return [:] }
        return TripSplitLedger.shares(of: total, splitWith: sharers.isEmpty ? nil : Array(sharers),
                                      splitAmounts: byAmount ? fixedAmounts : nil, members: members)
    }

    var body: some View {
        AppEditorScaffold(
            title: isExpense ? (existingExpense == nil ? String(localized: "支出を足す") : String(localized: "支出"))
                : (members.count >= 2 ? String(localized: "割り勘") : String(localized: "支払い")),
            canAct: canSave,
            onClose: { dismiss() },
            onAction: { save() }
        ) {
            if isExpense {
                expenseFields
            } else {
                AppEditorSection { costHeader }
            }

            if members.count >= 2 {
                AppEditorSection {
                    CostPaymentPicker(payer: $payer, sharers: $sharers, members: members, name: name,
                                      allowsUnpaid: !isExpense && plan.split.settlesPaidOnly == true,
                                      shareText: { member in previewShares[member].map(money) },
                                      ink: ink, faint: faint, tint: tint, fill: fieldFill)
                    amountSection
                }
            }

            AppEditorSection(title: String(localized: "いつ払う？"), icon: "creditcard.fill",
                             showsRule: existingExpense != nil) {
                paymentTimingSection
            }

            if let existingExpense {
                Button(role: .destructive) {
                    onDelete(existingExpense.id)
                    dismiss()
                } label: {
                    Label("この支出を削除", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(warning)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear(perform: load)
        .presentationDetents([.large])
    }

    /// 入力欄の地と枠（アプリのほかの編集画面と同じ）
    private func fieldBox<V: View>(_ view: V) -> some View {
        view
            .padding(14)
            .background(fieldFill)
            .cornerRadius(AppRadius.medium)
            .overlay(RoundedRectangle(cornerRadius: AppRadius.medium).stroke(tint.opacity(0.3), lineWidth: 1.5))
    }

    /// 予定・予約：名前と金額を大きく
    private var costHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.title)
                .font(.headline)
                .foregroundColor(ink)
                .lineLimit(2)
            if let amount = summary.amount {
                Text(money(amount))
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(ink)
            }
        }
    }

    /// 支出：何に・いくら・いつ・メモ
    @ViewBuilder
    private var expenseFields: some View {
        AppEditorSection(title: String(localized: "何に"), icon: "pencil") {
            fieldBox(TextField("何に（水・お土産 など）", text: $title).foregroundColor(ink))
        }
        AppEditorSection(title: String(localized: "金額"), icon: plan.usesYen ? "yensign.circle.fill" : "banknote.fill") {
            fieldBox(HStack {
                TextField("金額", text: $costInput.amountText)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundColor(ink)
                    .keyboardType(CurrencyCatalog.fractionDigits(of: costInput.currencyCode) == 0 ? .numberPad : .decimalPad)
                    .focused($amountFocused)
                currencyMenu
            })
            if costInput.isForeign {
                fieldBox(VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("1 \(costInput.currencyCode) =").foregroundColor(ink)
                        TextField("レート", text: $costInput.rateText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .foregroundColor(ink)
                        Text(CurrencyCatalog.unitLabel(of: plan.currencyCode)).foregroundColor(faint)
                    }
                    Toggle("この支払いだけ別のレート",
                           isOn: Binding(get: { costInput.customRate },
                                         set: { costInput.setCustomRate($0, tripRates: tripRates) }))
                        .foregroundColor(ink)
                        .tint(tint)
                })
                .font(.subheadline)
                Text(foreignNote).font(.caption).foregroundColor(faint)
            }
        }
        AppEditorSection(title: String(localized: "日"), icon: "calendar") {
            HStack {
                DatePicker("", selection: $date, displayedComponents: .date)
                    .colorMultiply(tint)
                    .labelsHidden()
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(fieldFill)
            .cornerRadius(AppRadius.medium)
        }
        AppEditorSection(title: String(localized: "メモ"), icon: "note.text") {
            fieldBox(TextField("メモ（例：〇〇カード・現金・手数料込み）", text: $note).foregroundColor(ink))
        }
    }

    /// 人ごとに金額を決める（開いたときだけ欄を出す）
    @ViewBuilder
    private var amountSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy) {
                    byAmount.toggle()
                    if !byAmount { amountTexts = [:] }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(byAmount ? String(localized: "同じ額ずつに戻す") : String(localized: "人ごとに金額を決める"))
                    Image(systemName: byAmount ? "arrow.uturn.backward" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                }
                .font(.footnote.weight(.semibold))
                .foregroundColor(tint)
            }
            .buttonStyle(.plain)
            if byAmount {
                VStack(spacing: 0) {
                    ForEach(members.filter { chosenSharers.contains($0) }, id: \.self) { member in
                        HStack(spacing: 10) {
                            MemberInitial(name: name(member), color: MemberInitial.color(for: member, in: members), size: 26)
                            Text(name(member)).foregroundColor(ink).lineLimit(1)
                            Spacer()
                            Text(CurrencyCatalog.symbol(of: plan.currencyCode)).foregroundColor(faint)
                            TextField(restShare.map { CurrencyCatalog.editingText(CurrencyCatalog.round($0, code: plan.currencyCode)) } ?? "0",
                                      text: Binding(get: { amountTexts[member] ?? "" },
                                                    set: { amountTexts[member] = $0 }))
                                .keyboardType(plan.usesYen ? .numberPad : .decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .foregroundColor(ink)
                                .frame(maxWidth: 110)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }
                .background(fieldFill)
                .cornerRadius(AppRadius.medium)
                .overlay(RoundedRectangle(cornerRadius: AppRadius.medium).stroke(tint.opacity(0.3), lineWidth: 1.5))
                Text(amountProblem ?? String(localized: "空欄の人は、残りを同じ額ずつ分けます。"))
                    .font(.caption)
                    .foregroundColor(amountProblem == nil ? faint : warning)
            }
        }
    }

    /// 支払い：現地で払う／出発前に払った
    private var paymentTimingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                timingChip(String(localized: "現地で払う"), isOn: !prepaid) { prepaid = false }
                timingChip(String(localized: "出発前に払った"), isOn: prepaid) {
                    prepaid = true
                    // 出発前に払ったなら払ったもの。払った人が決まっていなければ自分にする
                    if payer == nil, members.count >= 2 {
                        payer = members.first { $0 == myUserId } ?? members.first
                    }
                }
            }
        }
    }

    private func timingChip(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(isOn ? ThemePreset.readableText(on: tint) : ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(isOn ? tint : fieldFill))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// 金額の右の通貨。押すと選べる（現地の通貨で払った支出を、そのまま入れられるように。4.4）
    private var currencyMenu: some View {
        Menu {
            ForEach(CostInput.currencyChoices(base: plan.currencyCode, tripRates: tripRates), id: \.self) { code in
                Button {
                    costInput.select(code, tripRates: tripRates)
                } label: {
                    let title = "\(CurrencyCatalog.shortName(of: code))（\(code)）"
                    if code == costInput.currencyCode {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(CurrencyCatalog.unitLabel(of: costInput.currencyCode))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(tint.opacity(0.12)))
        }
        .accessibilityLabel(Text("通貨：\(CurrencyCatalog.name(of: costInput.currencyCode))"))
    }

    /// 外貨で入れたときの、旅行の通貨に直した額とレートの説明
    private var foreignNote: String {
        let baseName = CurrencyCatalog.shortName(of: plan.currencyCode)
        guard costInput.rate != nil else {
            return String(localized: "レートを入れると、\(baseName)に直して合計に入ります。両替したときのレートを入れてください。")
        }
        let converted = amount.map { String(localized: "\(CurrencyCatalog.money($0, code: plan.currencyCode))として合計に入ります。") } ?? ""
        if costInput.customRate {
            return converted + String(localized: "この支払いだけ、このレートで\(baseName)に直します。")
        }
        return converted + String(localized: "この旅行の \(costInput.currencyCode) は、すべてこのレートで\(baseName)に直します。")
    }

    /// 今チェックが付いている人（何も選んでいなければ全員）
    private var chosenSharers: Set<String> { sharers.isEmpty ? Set(members) : sharers }

    /// 保存してある選択をそのまま出す（選んでいなければ何も付けない）
    private func load() {
        switch target {
        case .scheduleItem(let id):
            let item = plan.daySchedules.flatMap(\.scheduleItems).first { $0.id == id }
            payer = item?.paidBy
            sharers = Set(item?.splitWith ?? [])
            loadAmounts(item?.splitAmounts)
            prepaid = item.map(plan.isPrepaid) ?? false
        case .reservation(let id):
            let reservation = plan.reservations.first { $0.id == id }
            payer = reservation?.paidBy
            sharers = Set(reservation?.splitWith ?? [])
            loadAmounts(reservation?.splitAmounts)
            prepaid = reservation?.prepaid == true
        case .expense(let expense):
            title = expense.title
            costInput = CostInput(cost: expense.amount, foreign: expense.foreignCost, base: plan.currencyCode)
            note = expense.note ?? ""
            date = expense.date
            payer = expense.paidBy
            sharers = Set(expense.splitWith ?? [])
            loadAmounts(expense.splitAmounts)
            prepaid = expense.prepaid == true
        case .newExpense:
            // 旅行中なら今日、そうでなければ旅行の初日
            let today = Date()
            date = plan.dayNumber(of: today) != nil ? today : plan.startDate
            payer = members.first { $0 == myUserId } ?? members.first
            costInput = CostInput(cost: nil, foreign: nil, base: plan.currencyCode)
            amountFocused = true
        }
    }

    private func loadAmounts(_ amounts: [String: Double]?) {
        guard let amounts, !amounts.isEmpty else { return }
        byAmount = true
        amountTexts = amounts.mapValues { CurrencyCatalog.editingText($0) }
    }

    private func save() {
        let splitWith = SharedMembers.normalizedParticipants(sharers, members: members)
        // 均等なら持たない。金額を決めた人がいなければ均等と同じ
        let splitAmounts: [String: Double]? = byAmount && !fixedAmounts.isEmpty ? fixedAmounts : nil
        let trimmedNote: String? = {
            let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }()
        switch target {
        case .scheduleItem, .reservation:
            onSave(.assignment(target, paidBy: payer, splitWith: splitWith, splitAmounts: splitAmounts, prepaid: prepaid ? true : nil))
        case .expense(let expense):
            var updated = expense
            updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            // 外貨でレートが無ければ 0（合計に入れず、レートが無いと出す）
            updated.amount = amount ?? 0
            updated.foreignCost = costInput.result.foreign
            updated.date = date
            updated.paidBy = payer
            updated.splitWith = splitWith
            updated.splitAmounts = splitAmounts
            updated.note = trimmedNote
            updated.prepaid = prepaid ? true : nil
            onSave(.expense(updated))
        case .newExpense:
            guard enteredAmount != nil else { return }
            onSave(.expense(TripExpense(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                        amount: amount ?? 0, date: date, paidBy: payer, splitWith: splitWith,
                                        splitAmounts: splitAmounts, note: trimmedNote, prepaid: prepaid ? true : nil,
                                        foreignCost: costInput.result.foreign)))
        }
        dismiss()
    }
}

/// 名前の札を、幅に合わせて折り返して並べる
private struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 為替レートの1行。打ち終わったとき（確定・フォーカスが外れたとき）だけ保存する。
/// 1文字ごとに保存すると、そのたびに旅行全体を書き直して共有にも送ってしまう
private struct ExchangeRateRow: View {
    let code: String
    let rate: Double?
    /// 旅行の通貨（「1 USD = 150 円」の「円」）
    let baseCurrency: String
    let textColor: Color
    let secondaryText: Color
    let errorColor: Color
    let onCommit: (Double?) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("1 \(code) =")
                .font(.subheadline)
                .foregroundColor(textColor)
            TextField("未入力", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(textColor)
                .frame(maxWidth: 100)
            Text(CurrencyCatalog.unitLabel(of: baseCurrency))
                .font(.subheadline)
                .foregroundColor(secondaryText)
            Spacer(minLength: 4)
            Text(CurrencyCatalog.name(of: code))
                .font(.caption)
                .foregroundColor(rate == nil ? errorColor : secondaryText)
                .lineLimit(1)
        }
        .onAppear { text = CurrencyCatalog.editingText(rate) }
        .onChange(of: rate) { _, newValue in
            if !isFocused { text = CurrencyCatalog.editingText(newValue) }
        }
        .onChange(of: isFocused) { _, focused in
            guard !focused else { return }
            let newRate = CurrencyCatalog.parse(text).flatMap { $0 > 0 ? $0 : nil }
            if newRate != rate { onCommit(newRate) }
        }
        // 数字のキーボードには確定のキーが無いので、上に「完了」を出す
        .toolbar {
            if isFocused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { isFocused = false }
                }
            }
        }
    }
}
