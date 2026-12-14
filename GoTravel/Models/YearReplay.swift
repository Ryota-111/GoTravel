import Foundation

/// 年末の「◯年の旅のリプレイ」（4.3）。
///
/// 音楽アプリの1年のふり返りのように、1年の旅を数字とランキングで1枚ずつ見せる。
/// 数字は「記録」（`TripStats.Summary`）と同じものを使い、ここではランキングと月ごとの数を足す
/// 年末のふり返りを開くときの年（シートの item 用）
struct RecapYear: Identifiable {
    let year: Int
    var id: Int { year }
}

struct YearReplay {

    struct Trip: Identifiable, Equatable {
        var id: String
        var title: String
        var days: Int
        var spend: Double
        var startDate: Date
    }

    /// 行った場所のランキングの1行。日本の中は都道府県、海外は国
    struct Place: Identifiable, Equatable {
        var id: String
        var name: String
        /// 海外の国旗（"🇫🇷"）。都道府県は nil
        var flag: String?
        /// 日本の中なら県（ランキングに県の形を出す）
        var prefecture: Prefecture?
        var trips: Int
    }

    var year: Int
    var summary: TripStats.Summary
    /// 出発の順
    var trips: [Trip]
    /// 日数の多い順（同じなら早い順）
    var longestTrips: [Trip]
    /// 使った金額の多い順。金額を入れていない旅行は入れない
    var topSpendTrips: [Trip]
    /// 何回の旅行で行ったかの多い順
    var places: [Place]
    /// 1月〜12月に出発した旅行の数（12個）
    var monthTrips: [Int]

    /// いちばん多く旅に出た月（1〜12）。同じ数の月が並べば全部、早い月から
    var busiestMonths: [Int] {
        guard let most = monthTrips.max(), most > 0 else { return [] }
        return monthTrips.indices.filter { monthTrips[$0] == most }.map { $0 + 1 }
    }

    var isEmpty: Bool { trips.isEmpty }

    static let rankingSize = 5

    /// 同じ数の行は同じ順位（1, 1, 3）。1位が2つあれば両方を1位として目立たせる（4.3.1、ご報告から）
    static func ranks(of scores: [Double]) -> [Int] {
        var result: [Int] = []
        for (i, score) in scores.enumerated() {
            result.append(i > 0 && scores[i - 1] == score ? result[i - 1] : i + 1)
        }
        return result
    }

    static func make(plans: [TravelPlan], summary: TripStats.Summary, year: Int,
                     region: (Double, Double) -> TripRegion?, now: Date = Date(),
                     calendar: Calendar = .current) -> YearReplay {
        let finished = TripStats.finishedTrips(plans, now: now, calendar: calendar)
            .filter { calendar.component(.year, from: $0.startDate) == year }
            // 同じ日に始まる旅行も、いつも同じ順に並べる
            .sorted { $0.startDate != $1.startDate ? $0.startDate < $1.startDate : ($0.id ?? "") < ($1.id ?? "") }

        var placeTrips: [String: Place] = [:]
        // 初めて行った順の番号。同じ旅行で行った県どうしも順が決まるよう、日付ではなく番号で持つ
        var placeOrder: [String: Int] = [:]
        var monthTrips = Array(repeating: 0, count: 12)

        let trips: [Trip] = finished.compactMap { plan in
            guard let id = plan.id else { return nil }
            monthTrips[calendar.component(.month, from: plan.startDate) - 1] += 1

            // 1つの旅行で同じ県・国に何度行っても1回と数える
            var seen: Set<String> = []
            for point in TripStats.coordinates(of: plan) {
                guard let found = region(point.latitude, point.longitude) else { continue }
                let place: Place
                if let prefecture = found.prefecture {
                    place = Place(id: "pref-" + prefecture.rawValue, name: prefecture.name, flag: nil,
                                  prefecture: prefecture, trips: 0)
                } else {
                    place = Place(id: "country-" + found.countryCode, name: PhotoMapArea.countryName(found.countryCode),
                                  flag: PhotoMapArea.flag(found.countryCode), prefecture: nil, trips: 0)
                }
                guard seen.insert(place.id).inserted else { continue }
                placeTrips[place.id, default: place].trips += 1
                if placeOrder[place.id] == nil { placeOrder[place.id] = placeOrder.count }
            }
            return Trip(id: id, title: plan.title, days: plan.dayCount,
                        spend: TripStats.spend(of: plan, in: summary.spendCurrency), startDate: plan.startDate)
        }

        // 回数が同じなら、初めて行った順。順が決まらないと、画面を描き直すたびに入れ替わって見えた（4.3、ご報告から）
        let places = placeTrips.values.sorted { lhs, rhs in
            if lhs.trips != rhs.trips { return lhs.trips > rhs.trips }
            let left = placeOrder[lhs.id] ?? .max, right = placeOrder[rhs.id] ?? .max
            return left != right ? left < right : lhs.id < rhs.id
        }
        let longest = trips.sorted { lhs, rhs in
            lhs.days != rhs.days ? lhs.days > rhs.days
                : lhs.startDate != rhs.startDate ? lhs.startDate < rhs.startDate : lhs.id < rhs.id
        }
        let spenders = trips.filter { $0.spend > 0 }.sorted { lhs, rhs in
            lhs.spend != rhs.spend ? lhs.spend > rhs.spend
                : lhs.startDate != rhs.startDate ? lhs.startDate < rhs.startDate : lhs.id < rhs.id
        }

        return YearReplay(year: year, summary: summary, trips: trips,
                          longestTrips: Array(longest.prefix(rankingSize)),
                          topSpendTrips: Array(spenders.prefix(rankingSize)),
                          places: Array(places.prefix(rankingSize)),
                          monthTrips: monthTrips)
    }
}
