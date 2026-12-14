import Testing
import Foundation
@testable import GoTravel

/// 外貨の費用。円の金額はいつも「外貨 × 旅行のレート」になっていること
struct ForeignCostTests {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func date(_ day: Int, _ hour: Int) -> Date {
        ScheduleClock.calendar(in: tokyo).date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour))!
    }

    private func plan(items: [ScheduleItem] = [], reservations: [Reservation] = []) -> TravelPlan {
        var plan = TravelPlan(title: "ハワイ", startDate: date(6, 0), endDate: date(8, 0), destination: "ホノルル")
        plan.daySchedules = [DaySchedule(dayNumber: 1, date: date(6, 0), scheduleItems: items)]
        plan.reservations = reservations
        return plan
    }

    @Test("外貨はレートを掛けて円にする。レートが無ければ円は空")
    func convertsWithRate() {
        #expect(ForeignCost(currencyCode: "USD", rate: 150.5, amount: 12.5).baseAmount(in: "JPY") == 1881)   // 1881.25 → 1881
        #expect(ForeignCost(currencyCode: "USD", rate: nil, amount: 12.5).baseAmount(in: "JPY") == nil)
    }

    @Test("入力欄：円ならそのまま、外貨なら元の金額とレートを持ち、円に直した金額も出す")
    func costInputResult() {
        var input = CostInput()
        input.amountText = "12,000"
        #expect(input.result.cost == 12000)
        #expect(input.result.foreign == nil)

        input.currencyCode = "USD"
        input.amountText = "100"
        input.actualText = "８０"          // 全角でも読む
        input.rateText = "150"
        let result = input.result
        #expect(result.cost == 15000)
        #expect(result.actualCost == 12000)
        #expect(result.foreign == ForeignCost(currencyCode: "USD", rate: 150, amount: 100, actualAmount: 80))
    }

    @Test("保存されている外貨の費用は、外貨のまま入力欄に戻る")
    func costInputRoundTrip() {
        let foreign = ForeignCost(currencyCode: "EUR", rate: 162, amount: 9.5)
        let input = CostInput(cost: 1539, foreign: foreign)
        #expect(input.currencyCode == "EUR")
        #expect(input.amountText == "9.5")
        #expect(input.rateText == "162")
    }

    @Test("旅行のレートを変えると、同じ通貨の予定と予約がすべて円に直し直される。ほかの通貨は変わらない")
    func setExchangeRateUpdatesWholeTrip() {
        var trip = plan(
            items: [
                ScheduleItem(time: date(6, 12), title: "ランチ", cost: 3000, actualCost: 2700,
                             foreignCost: ForeignCost(currencyCode: "USD", rate: 150, amount: 20, actualAmount: 18)),
                ScheduleItem(time: date(6, 18), title: "ソウルの夕食", cost: 1100,
                             foreignCost: ForeignCost(currencyCode: "KRW", rate: 0.11, amount: 10000)),
                ScheduleItem(time: date(6, 20), title: "おみやげ", cost: 2000)
            ],
            reservations: [Reservation(kind: .ticket, title: "博物館", cost: 4500,
                                       foreignCost: ForeignCost(currencyCode: "USD", rate: 150, amount: 30))]
        )

        trip.setExchangeRate(140, for: "USD")

        let items = trip.daySchedules[0].scheduleItems
        #expect(items[0].cost == 2800)
        #expect(items[0].actualCost == 2520)
        #expect(items[0].foreignCost?.rate == 140)
        #expect(items[1].cost == 1100)            // ウォンは変わらない
        #expect(items[2].cost == 2000)            // 円の予定も変わらない
        #expect(trip.reservations[0].cost == 4200)
        #expect(trip.exchangeRate(for: "USD") == 140)
    }

    @Test("レートが未入力の通貨も、使っている通貨として出る（予算の画面で入れてもらうため）")
    func listsCurrenciesWithoutRate() {
        let trip = plan(items: [ScheduleItem(time: date(6, 12), title: "ランチ",
                                             foreignCost: ForeignCost(currencyCode: "THB", rate: nil, amount: 300))])
        #expect(trip.exchangeRates.keys.contains("THB"))
        #expect(trip.exchangeRate(for: "THB") == nil)
        #expect(trip.totalPlannedCost == 0)       // レートが無いあいだは合計に入らない
    }

    @Test("予約を行程にも追加すると、外貨の金額も予定に引き継がれる")
    func reservationForeignCostGoesToItinerary() {
        var trip = plan()
        let hotel = Reservation(kind: .hotel, title: "ホテル", date: date(6, 15),
                                timeZoneIdentifier: tokyo.identifier, cost: 30000,
                                foreignCost: ForeignCost(currencyCode: "USD", rate: 150, amount: 200))
        trip.reservations = [hotel]
        trip.syncScheduleItems(for: hotel, isOn: true)

        let item = trip.scheduleItems(forReservation: hotel.id).first
        #expect(item?.foreignCost?.amount == 200)
        #expect(item?.cost == 30000)
        #expect(trip.totalPlannedCost == 30000)   // 2重に数えない
    }

    @Test("通貨の表示は通貨の決まりに合わせる（ウォンは小数なし）")
    func formatsCurrency() {
        #expect(CurrencyCatalog.format(15000, code: "KRW").contains("15,000"))
        #expect(CurrencyCatalog.format(9.5, code: "EUR").contains("9.50"))
    }

    // MARK: 支払いだけのレート・メモ（4.0、ご要望から）

    @Test("支払いだけのレートにした費用は、旅行のレートを変えてもそのまま。旅行のレートにも数えない")
    func customRateIsKept() {
        var trip = plan(items: [
            ScheduleItem(time: date(6, 12), title: "ランチ", cost: 2000,
                         foreignCost: ForeignCost(currencyCode: "HKD", rate: 20, amount: 100)),
            ScheduleItem(time: date(6, 18), title: "カードで買い物", cost: 1950,
                         foreignCost: ForeignCost(currencyCode: "HKD", rate: 19.5, amount: 100, customRate: true)),
        ])
        #expect(trip.exchangeRate(for: "HKD") == 20)
        trip.setExchangeRate(21, for: "HKD")
        let items = trip.daySchedules[0].scheduleItems
        #expect(items[0].cost == 2100)
        #expect(items[1].cost == 1950)               // この支払いだけのレートのまま
        #expect(items[1].foreignCost?.rate == 19.5)
        #expect(trip.exchangeRate(for: "HKD") == 21)
    }

    @Test("支払いだけのレートしか無い通貨は、旅行のレートは未入力のまま")
    func customRateOnly() {
        let trip = plan(items: [ScheduleItem(time: date(6, 12), title: "両替所",
                                             foreignCost: ForeignCost(currencyCode: "HKD", rate: 19.8, amount: 50, customRate: true))])
        #expect(trip.exchangeRates.keys.contains("HKD"))
        #expect(trip.exchangeRate(for: "HKD") == nil)
    }

    @Test("入力欄：支払いだけのレートは保存して、また入力欄に戻る")
    func costInputCustomRate() {
        var input = CostInput()
        input.currencyCode = "HKD"
        input.amountText = "100"
        input.rateText = "19.5"
        input.customRate = true
        let foreign = input.result.foreign
        #expect(foreign?.hasCustomRate == true)
        #expect(input.result.cost == 1950)
        #expect(CostInput(cost: 1950, foreign: foreign).customRate)
        input.customRate = false
        #expect(input.result.foreign?.customRate == nil)
    }

    @Test("予約と支出のメモは保存して読み戻せる。前の版のデータ（メモなし）も読める")
    func memosRoundTrip() throws {
        var reservation = Reservation(kind: .hotel, title: "ホテル", cost: 30000)
        reservation.costNote = "〇〇カード"
        let decoded = try JSONDecoder().decode(Reservation.self, from: JSONEncoder().encode(reservation))
        #expect(decoded.costNote == "〇〇カード")

        let expense = TripExpense(title: "タクシー", amount: 1500, date: date(6, 12), note: "現金")
        let back = try JSONDecoder().decode(TripExpense.self, from: JSONEncoder().encode(expense))
        #expect(back.note == "現金")

        let old = #"{"id":"x","title":"水","amount":120,"date":0}"#
        #expect(try JSONDecoder().decode(TripExpense.self, from: Data(old.utf8)).note == nil)
    }
    @Test("支出も外貨で入れられる。旅行のレートにそろい、レートを直すと円の金額も直る（4.4、ご要望から）")
    func foreignExpense() throws {
        var trip = plan(items: [ScheduleItem(time: date(6, 10), title: "ランチ", cost: 3000,
                                             foreignCost: ForeignCost(currencyCode: "USD", rate: 150, amount: 20))])
        var input = CostInput(cost: nil, foreign: nil, base: trip.currencyCode)
        input.amountText = "12"
        input.select("USD", tripRates: trip.exchangeRates)
        #expect(input.rateText == "150")   // 前に入れたレートが入る
        let result = input.result
        var taxi = TripExpense(title: "タクシー", amount: result.cost ?? 0, date: date(6, 12), foreignCost: result.foreign)
        #expect(taxi.amount == 1800)
        trip.split.expenses = [taxi]
        #expect(trip.exchangeRates["USD"] == 150)

        trip.setExchangeRate(155, for: "USD")
        #expect(trip.split.expenses[0].amount == 1860)
        #expect(trip.daySchedules[0].scheduleItems[0].cost == 3100)

        // 保存して読み戻せる。前の版のデータ（外貨なし）も読める
        taxi = trip.split.expenses[0]
        let back = try JSONDecoder().decode(TripExpense.self, from: JSONEncoder().encode(taxi))
        #expect(back.foreignCost?.amount == 12)
        let old = #"{"id":"x","title":"水","amount":120,"date":0}"#
        #expect(try JSONDecoder().decode(TripExpense.self, from: Data(old.utf8)).foreignCost == nil)
    }

    @Test("レートの無い外貨の支出は 0 として合計に入れず、レートを入れると入る")
    func foreignExpenseWithoutRate() {
        var trip = plan()
        var expense = TripExpense(title: "屋台", amount: 0, date: date(6, 20),
                                  foreignCost: ForeignCost(currencyCode: "THB", rate: nil, amount: 200))
        expense.refreshAmount(in: trip.currencyCode)
        trip.split.expenses = [expense]
        #expect(trip.split.expenses[0].amount == 0)
        #expect(trip.exchangeRates.keys.contains("THB"))
        trip.setExchangeRate(4.2, for: "THB")
        #expect(trip.split.expenses[0].amount == 840)
    }
}
