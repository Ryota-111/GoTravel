import Foundation

// MARK: - 支払い済みと現地で払う分（4.2）
//
// 「全体の予算の中で、もう払った分と現地で払う分を分けて合計を出してほしい。どれくらいお金を持って行けば
// 足りるか分かる」というご要望（2026-12-10）から。費用ごとに `prepaid` を持ち、予算の画面で2つの合計を出す。
// 金額の取り方は予算の画面の明細と同じ（実際に使った金額があればそれ、無ければ予定の金額）

/// 支払い済みと現地で払う分の合計
struct TripPaymentBreakdown: Equatable {
    /// もう払った分
    var prepaid: Double = 0
    /// 現地で払う分（支払い済みにしていないもの）
    var onSite: Double = 0
    /// 支払い済みにした費用があるか。無ければ分けて出さない（使っていない人には今までどおりの画面）
    var hasPrepaid = false

    /// 予算から支払い済みを引いた、現地で使える額。予算が無ければ nil
    func remainingForTrip(budget: Double?) -> Double? {
        budget.map { $0 - prepaid }
    }
}

extension TravelPlan {

    /// 予約から作った予定は、予定の側で決めていなければ予約のものを使う
    func isPrepaid(_ item: ScheduleItem) -> Bool {
        if let prepaid = item.prepaid { return prepaid }
        guard let reservationId = item.reservationId else { return false }
        return reservations.first { $0.id == reservationId }?.prepaid == true
    }

    /// 予算の画面の明細と同じものを、支払い済みと現地で払う分に分けて足す
    var paymentBreakdown: TripPaymentBreakdown {
        var result = TripPaymentBreakdown()
        func add(_ amount: Double?, prepaid: Bool) {
            guard let amount, amount > 0 else { return }
            if prepaid {
                result.prepaid += amount
                result.hasPrepaid = true
            } else {
                result.onSite += amount
            }
        }
        for item in daySchedulesInRange.flatMap(\.scheduleItems) {
            add(item.actualCost ?? item.cost, prepaid: isPrepaid(item))
        }
        for reservation in reservations where !hasScheduleItems(forReservation: reservation.id) {
            add(reservation.cost, prepaid: reservation.prepaid == true)
        }
        for expense in split.expenses where !expense.settles {
            add(expense.amount, prepaid: expense.prepaid == true)
        }
        return result
    }
}
