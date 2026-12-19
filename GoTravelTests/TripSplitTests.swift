import Testing
import Foundation
@testable import GoTravel

/// 割り勘（3.1）。誰がいくら払い、いくら分を使ったかから、受け渡しを出す
struct TripSplitTests {

    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func plan(items: [ScheduleItem] = [], shared: [String] = [], companions: [TripCompanion] = [],
                      expenses: [TripExpense] = []) -> TravelPlan {
        TravelPlan(title: "沖縄", startDate: start, endDate: start.addingTimeInterval(86_400 * 2), destination: "沖縄",
                   userId: "me",
                   daySchedules: [DaySchedule(dayNumber: 1, date: start, scheduleItems: items)],
                   isShared: !shared.isEmpty, sharedWith: shared,
                   split: TripSplit(companions: companions, expenses: expenses))
    }

    @Test("運転した人を外した費用と、全員の費用から、受け渡しを出す")
    func transfers() {
        let sakura = TripCompanion(id: "c-sakura", name: "さくら")
        let dad = TripCompanion(id: "c-dad", name: "父")
        let p = plan(items: [
            // 自分が払ったレンタカー 12,000円。運転した父の分は無し → 自分とさくらで 6,000円ずつ
            ScheduleItem(time: start, title: "レンタカー", cost: 12_000, paidBy: "me", splitWith: ["me", "c-sakura"]),
            // さくらが払った水族館 9,000円（全員）→ 3,000円ずつ
            ScheduleItem(time: start, title: "水族館", cost: 9_000, paidBy: "c-sakura"),
        ], companions: [sakura, dad])
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        #expect(members == ["me", "c-sakura", "c-dad"])
        let entries = TripSplitLedger.entries(of: p, myUserId: "me")
        let balances = TripSplitLedger.balances(entries: entries, settlements: p.split.expenses, members: members)
        // 自分: 12,000 払い、6,000 + 3,000 分 → +3,000 / さくら: 9,000 払い、6,000 + 3,000 分 → 0 / 父: 3,000 分 → -3,000
        #expect(balances.map(\.net) == [3_000, 0, -3_000])
        #expect(TripSplitLedger.transfers(from: balances) == [.init(from: "c-dad", to: "me", amount: 3_000)])
    }

    @Test("人ごとに金額を決めると、決めた人はその額、空欄の人は残りを同じ額ずつ")
    func shares() {
        let members = ["me", "a", "b"]
        // 9,000円のうち自分が 5,000円、残り 4,000円を a と b で 2,000円ずつ
        let s = TripSplitLedger.shares(of: 9_000, splitWith: nil, splitAmounts: ["me": 5_000], members: members)
        #expect(s == ["me": 5_000, "a": 2_000, "b": 2_000])
        // 割り勘する人から外れた人の額は使わない
        let t = TripSplitLedger.shares(of: 6_000, splitWith: ["me", "a"], splitAmounts: ["b": 1_000], members: members)
        #expect(t == ["me": 3_000, "a": 3_000])
        // 全員決めて合計が合わなければ、差を全員で同じ額ずつ（合計は費用と同じ）
        let u = TripSplitLedger.shares(of: 3_000, splitWith: nil, splitAmounts: ["me": 1_000, "a": 1_000, "b": 700],
                                       members: members)
        #expect(u.values.reduce(0, +) == 3_000)

        let p = plan(items: [ScheduleItem(time: start, title: "夕食", cost: 9_000, paidBy: "me")],
                     companions: [TripCompanion(id: "a", name: "A"), TripCompanion(id: "b", name: "B")])
        var q = p
        q.daySchedules[0].scheduleItems[0].splitAmounts = ["me": 5_000]
        let balances = TripSplitLedger.balances(entries: TripSplitLedger.entries(of: q, myUserId: "me"),
                                                settlements: [], members: members)
        #expect(TripSplitLedger.transfers(from: balances) == [.init(from: "a", to: "me", amount: 2_000),
                                                              .init(from: "b", to: "me", amount: 2_000)])
    }

    @Test("実際に使った金額を優先する")
    func prefersActual() {
        let p = plan(items: [ScheduleItem(time: start, title: "夕食", cost: 10_000, actualCost: 8_000)],
                     companions: [TripCompanion(id: "c-a", name: "A")])
        let entries = TripSplitLedger.entries(of: p, myUserId: "me")
        #expect(entries.map(\.amount) == [8_000])
        // 共有していない旅行では、払った人が無ければ自分
        #expect(entries.first?.paidBy == "me")
        let balances = TripSplitLedger.balances(entries: entries, settlements: [], members: ["me", "c-a"])
        #expect(TripSplitLedger.transfers(from: balances) == [.init(from: "c-a", to: "me", amount: 4_000)])
    }

    @Test("共有している旅行では、払ったのに払った人が無い費用は精算に入れない")
    func unassignedInSharedPlan() {
        var p = plan(items: [ScheduleItem(time: start, title: "宿", cost: 20_000)], shared: ["me", "u2"])
        p.daySchedules[0].scheduleItems[0].prepaid = true
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        let entries = TripSplitLedger.entries(of: p, myUserId: "me")
        #expect(TripSplitLedger.unassigned(entries, members: members).count == 1)
        let balances = TripSplitLedger.balances(entries: entries, settlements: [], members: members)
        #expect(TripSplitLedger.transfers(from: balances).isEmpty)
    }

    @Test("済ませた精算を記録すると、その受け渡しは消える。支出は合計に入る")
    func settlementsAndExpenses() {
        let water = TripExpense(title: "水", amount: 300, date: start, paidBy: "me")
        let p = plan(shared: ["me", "u2", "u3"], expenses: [water])
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        let entries = TripSplitLedger.entries(of: p, myUserId: "me")
        #expect(entries.first?.dayNumber == 1)
        var balances = TripSplitLedger.balances(entries: entries, settlements: [], members: members)
        let before = TripSplitLedger.transfers(from: balances)
        #expect(before.map(\.amount) == [100, 100])

        let settled = before.map { TripExpense.settlement(from: $0.from, to: $0.to, amount: $0.amount, date: start) }
        balances = TripSplitLedger.balances(entries: entries, settlements: settled, members: members)
        #expect(TripSplitLedger.transfers(from: balances).isEmpty)
        // 精算は費用に数えない
        var withSettlement = p
        withSettlement.split.expenses += settled
        #expect(TripSplitLedger.entries(of: withSettlement, myUserId: "me").count == 1)
    }

    @Test("割り切れない金額は円で四捨五入し、受け渡しの回数をなるべく減らす")
    func rounding() {
        let p = plan(items: [ScheduleItem(time: start, title: "タクシー", cost: 1_000, paidBy: "me")],
                     shared: ["me", "u2", "u3"])
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        let balances = TripSplitLedger.balances(entries: TripSplitLedger.entries(of: p, myUserId: "me"),
                                                settlements: [], members: members)
        let transfers = TripSplitLedger.transfers(from: balances)
        #expect(transfers.count == 2)
        #expect(transfers.allSatisfy { $0.to == "me" && $0.amount == 333 })
    }

    @Test("保存の形を行き来しても変わらない。何も無ければ書かない")
    func encoding() {
        #expect(TripSplit.encode(TripSplit()) == nil)
        let split = TripSplit(companions: [TripCompanion(id: "c-1", name: "父")],
                              expenses: [TripExpense(id: "e", title: "水", amount: 150, date: start, paidBy: "me",
                                                     splitWith: ["me", "c-1"])])
        #expect(TripSplit.decode(TripSplit.encode(split)) == split)
        #expect(TripSplit.decode(nil) == TripSplit())

        // 旅行の JSON（書き出し・バックアップ）にも載る
        let p = plan(companions: split.companions, expenses: split.expenses)
        let data = try! JSONEncoder().encode(p)
        let decoded = try! JSONDecoder().decode(TravelPlan.self, from: data)
        #expect(decoded.split == split)
    }

    @Test("共有した旅行で、相手が足した支出と自分が足した同行者が、どちらも残る")
    func sharedMerge() {
        var base = plan(shared: ["me", "u2"])
        base.updatedAt = start
        var local = base
        local.split.companions = [TripCompanion(id: "c-kid", name: "こども")]
        local.updatedAt = start.addingTimeInterval(10)
        var remote = base
        remote.split.expenses = [TripExpense(id: "e1", title: "水", amount: 200, date: start, paidBy: "u2")]
        remote.updatedAt = start.addingTimeInterval(20)

        let decision = SharedPlanMerge.decide(local: local, remote: remote, base: base, myUserId: "me")
        let merged = decision.takenPlan ?? decision.pushedPlan
        #expect(merged?.split.companions.map(\.id) == ["c-kid"])
        #expect(merged?.split.expenses.map(\.id) == ["e1"])
    }

    @Test("支払い済みにした費用と、現地で払う分を分けて足す。予算からは支払い済みを引いた額が現地で使える（4.2）")
    func paymentBreakdown() {
        var p = plan(items: [
            ScheduleItem(time: start, title: "ホテル", cost: 30_000, reservationId: "r-hotel"),
            ScheduleItem(time: start, title: "夕食", cost: 5_000, actualCost: 6_000),
            ScheduleItem(time: start, title: "水族館", cost: 2_000),
        ], expenses: [
            TripExpense(title: "前売り券", amount: 1_500, date: start, prepaid: true),
            TripExpense(title: "おみやげ", amount: 3_000, date: start),
            .settlement(from: "a", to: "me", amount: 999, date: start),
        ])
        var hotel = Reservation(id: "r-hotel", kind: .hotel, title: "ホテル", date: start)
        hotel.cost = 30_000
        hotel.prepaid = true
        var flight = Reservation(kind: .flight, title: "羽田 → 那覇")
        flight.cost = 20_000
        flight.prepaid = true
        p.reservations = [hotel, flight]
        p.split.budget = 80_000

        let breakdown = p.paymentBreakdown
        // ホテル（予約のものを使う）30,000 + 飛行機（行程に無い予約）20,000 + 前売り券 1,500
        #expect(breakdown.prepaid == 51_500)
        // 夕食は実際の 6,000、水族館 2,000、おみやげ 3,000。精算の受け渡しは入れない
        #expect(breakdown.onSite == 11_000)
        #expect(breakdown.hasPrepaid)
        #expect(breakdown.remainingForTrip(budget: p.split.budget) == 28_500)

        // 予定の側で決めたら、予約より予定のほうを使う
        p.daySchedules[0].scheduleItems[0].prepaid = false
        #expect(p.paymentBreakdown.prepaid == 21_500)

        // 何も支払い済みにしていなければ、分けて出さない
        #expect(!plan(items: [ScheduleItem(time: start, title: "夕食", cost: 5_000)]).paymentBreakdown.hasPrepaid)
    }

    @Test("支払い済みの印は保存して読み直しても残り、古いデータ（印なし）は現地で払う分になる")
    func prepaidRoundTrip() throws {
        var item = ScheduleItem(time: start, title: "ホテル", cost: 30_000)
        item.prepaid = true
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(ScheduleItem.self, from: data).prepaid == true)
        let old = try JSONEncoder().encode(ScheduleItem(time: start, title: "夕食", cost: 5_000))
        #expect(try JSONDecoder().decode(ScheduleItem.self, from: old).prepaid == nil)
    }

    // MARK: - 払ったものだけで、2人ずつ精算する（4.5）

    @Test("まだ払っていない予定は精算に入らない。払った人を選ぶ・実際の金額を入れる・支払い済みにすると入る")
    func onlyPaidEntriesSettle() {
        let a = TripCompanion(id: "c-a", name: "A")
        var p = plan(items: [ScheduleItem(time: start, title: "レンタカー", cost: 18_000)], companions: [a])
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        var entries = TripSplitLedger.entries(of: p, myUserId: "me")
        #expect(entries.map(\.isPaid) == [false])
        #expect(entries.first?.paidBy == nil)
        #expect(TripSplitLedger.pairDebts(entries: entries, settlements: [], members: members).isEmpty)
        #expect(TripSplitLedger.unassigned(entries, members: members).isEmpty)

        // 「払った」で A を選ぶ
        p.daySchedules[0].scheduleItems[0].paidBy = "c-a"
        entries = TripSplitLedger.entries(of: p, myUserId: "me")
        #expect(TripSplitLedger.pairDebts(entries: entries, settlements: [], members: members).map(\.amount) == [9_000])

        // 実際の金額を入れた予定・支払い済みの予定は、選んでいなくても払ったもの（自分払い）
        var q = plan(items: [ScheduleItem(time: start, title: "夕食", cost: 5_000, actualCost: 6_000),
                             ScheduleItem(time: start, title: "宿", cost: 20_000)], companions: [a])
        q.daySchedules[0].scheduleItems[1].prepaid = true
        let paid = TripSplitLedger.entries(of: q, myUserId: "me")
        #expect(paid.map(\.isPaid) == [true, true])
        #expect(paid.map(\.isPrepaid) == [false, true])
        #expect(paid.allSatisfy { $0.paidBy == "me" })
    }

    @Test("B が払ったホテル 60,000円を2人で分け、A が払った夕食 8,000円を差し引くと、A → B 26,000円。内訳も出す")
    func pairDebtWithDetails() {
        let b = TripCompanion(id: "c-b", name: "B")
        var hotel = ScheduleItem(time: start, title: "ホテル", cost: 60_000, paidBy: "c-b")
        hotel.prepaid = true
        let p = plan(items: [hotel], companions: [b],
                     expenses: [TripExpense(id: "e-dinner", title: "夕食", amount: 8_000, date: start, paidBy: "me")])
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        let entries = TripSplitLedger.entries(of: p, myUserId: "me")
        let debts = TripSplitLedger.pairDebts(entries: entries, settlements: [], members: members)
        #expect(debts.count == 1)
        let debt = debts[0]
        #expect(debt.from == "me" && debt.to == "c-b" && debt.amount == 26_000)
        #expect(debt.lines.map(\.title) == ["ホテル", "夕食"])
        #expect(debt.lines.map(\.amount) == [30_000, -4_000])
        #expect(debt.lines.map(\.kind) == [.owed, .offset])

        // 渡したら済みにする → 受け渡しは無くなる
        let settled = [TripExpense.settlement(from: "me", to: "c-b", amount: 26_000, date: start)]
        #expect(TripSplitLedger.pairDebts(entries: entries, settlements: settled, members: members).isEmpty)
        // 一部だけ渡したら、残りと、済ませた分が内訳に出る
        let partial = [TripExpense.settlement(from: "me", to: "c-b", amount: 6_000, date: start)]
        let rest = TripSplitLedger.pairDebts(entries: entries, settlements: partial, members: members)
        #expect(rest.map(\.amount) == [20_000])
        #expect(rest.first?.lines.last?.kind == .settled)
        #expect(rest.first?.lines.last?.amount == -6_000)
    }

    @Test("3人でも付け替えず、2人ずつの受け渡しを出す")
    func pairDebtsWithThreePeople() {
        // 自分が 9,000円（3人）、A が 3,000円（3人）を払った
        let p = plan(items: [ScheduleItem(time: start, title: "夕食", cost: 9_000, paidBy: "me"),
                             ScheduleItem(time: start, title: "カフェ", cost: 3_000, paidBy: "c-a")],
                     companions: [TripCompanion(id: "c-a", name: "A"), TripCompanion(id: "c-b", name: "B")])
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        let debts = TripSplitLedger.pairDebts(entries: TripSplitLedger.entries(of: p, myUserId: "me"),
                                              settlements: [], members: members)
        // A → 自分 2,000（3,000 − 1,000）、B → 自分 3,000、B → A 1,000
        #expect(debts.map(\.id) == ["c-b>me", "c-a>me", "c-b>c-a"])
        #expect(debts.map(\.amount) == [3_000, 2_000, 1_000])
    }

    @Test("割り勘しない費用（割り勘する人が払った人だけ）は、受け渡しに入らない")
    func personalCostIsNotSplit() {
        let p = plan(items: [ScheduleItem(time: start, title: "おみやげ", cost: 5_000, paidBy: "c-a", splitWith: ["c-a"]),
                             ScheduleItem(time: start, title: "夕食", cost: 6_000, paidBy: "me")],
                     companions: [TripCompanion(id: "c-a", name: "A")])
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        let debts = TripSplitLedger.pairDebts(entries: TripSplitLedger.entries(of: p, myUserId: "me"),
                                              settlements: [], members: members)
        #expect(debts.map(\.amount) == [3_000])
        #expect(debts.first?.lines.map(\.title) == ["夕食"])
    }

    @Test("予約の払った人と割り勘は、予約とその行程の予定にそろって入り、別々に予約した分は精算に入らない")
    func reservationPayment() {
        var p = plan(items: [ScheduleItem(time: start, title: "ANA 1便", cost: 20_000, reservationId: "r-me"),
                             ScheduleItem(time: start, title: "JAL 2便", cost: 22_000, reservationId: "r-a")],
                     companions: [TripCompanion(id: "c-a", name: "A")])
        p.reservations = [Reservation(id: "r-me", kind: .flight, title: "ANA 1便"),
                          Reservation(id: "r-a", kind: .flight, title: "JAL 2便")]
        // それぞれ自分の飛行機を予約して払った
        p.setPayment(ofReservation: "r-me", paidBy: "me", splitWith: ["me"], splitAmounts: nil)
        p.setPayment(ofReservation: "r-a", paidBy: "c-a", splitWith: ["c-a"], splitAmounts: nil)
        #expect(p.reservations.map(\.paidBy) == ["me", "c-a"])
        #expect(p.daySchedules[0].scheduleItems.map(\.splitWith) == [["me"], ["c-a"]])
        #expect(p.payment(ofReservation: p.reservations[1]).paidBy == "c-a")
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        #expect(TripSplitLedger.pairDebts(entries: TripSplitLedger.entries(of: p, myUserId: "me"),
                                          settlements: [], members: members).isEmpty)
    }

    @Test("4.4 までに保存した旅行は前の計算のまま：まだ払っていない予定も、自分が払ったことにして精算に入れる")
    func legacyPlanKeepsOldSettlement() throws {
        // 4.4 が保存した割り勘のデータ（settlesPaidOnly が無い）
        let json = #"{"companions":[{"id":"c-a","name":"A"}],"expenses":[]}"#
        let legacy = TripSplit.decode(json)
        #expect(legacy.settlesPaidOnly == nil)
        var p = plan(items: [ScheduleItem(time: start, title: "レンタカー", cost: 18_000)])
        p.split = legacy
        let members = TripSplitLedger.members(of: p, myUserId: "me")
        let entries = TripSplitLedger.entries(of: p, myUserId: "me")
        #expect(entries.map(\.isPaid) == [true])
        #expect(entries.first?.paidBy == "me")
        #expect(TripSplitLedger.pairDebts(entries: entries, settlements: [], members: members).map(\.amount) == [9_000])
        // 保存し直しても前の計算のまま（項目を書かない）
        #expect(TripSplit.decode(TripSplit.encode(legacy)).settlesPaidOnly == nil)

        // 新しく作った旅行と、割り勘のデータがまだ無い旅行は、払ったものだけ
        #expect(TripSplit().settlesPaidOnly == true)
        #expect(TripSplit.decode(nil).settlesPaidOnly == true)
        var q = p
        q.split.settlesPaidOnly = true
        #expect(TripSplitLedger.entries(of: q, myUserId: "me").map(\.isPaid) == [false])
        #expect(TripSplit.decode(TripSplit.encode(q.split)).settlesPaidOnly == true)
    }
}
