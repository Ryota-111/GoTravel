import Foundation

// MARK: - 外貨の費用
//
// 海外旅行で「ドルで払った」「ウォンで払った」金額をそのまま入れ、円に直して予算に入れる。
//
// **円の金額（`cost` / `actualCost`）は今までどおり持ち、外貨はその元として横に持つ。**
// 予算・割り勘・書き出しなど、円で計算している所は何も変えずに済む。
//
// レートは旅行そのものではなく、費用を入れた予定・予約の中に持たせる。
// 旅行の項目を増やすと Core Data と共有レコードのスキーマ変更（Production への反映）が要るため。
// 「旅行ごとのレート」は、同じ旅行の同じ通貨はいつも同じレートに揃えることで実現する
// （`TravelPlan.setExchangeRate`）。無料の機能（`docs/設計_外貨の費用.md`）

/// 外貨で入れた金額
struct ForeignCost: Codable, Equatable {
    /// 通貨（"USD" など ISO 4217）
    var currencyCode: String
    /// 1単位あたりの円。まだ入れていなければ nil（そのあいだ円の金額は空で、予算に入らない）
    var rate: Double?
    /// 予算（外貨）
    var amount: Double?
    /// 実際に使った金額（外貨）。予約では使わない
    var actualAmount: Double?
    /// この支払いだけのレートか（4.0。ご要望から）。true なら、旅行のレートを変えてもこのレートのまま。
    /// カードや払った日でレートが違うときに使う。nil・false なら旅行のレートにそろえる
    var customRate: Bool?

    var hasCustomRate: Bool { customRate == true }

    /// 外貨を旅行の通貨（ふだんは円）に直す。端数はその通貨の最小の単位で四捨五入する
    /// （円なら1円、ユーロなら1セント）
    static func converted(_ amount: Double?, rate: Double?, into base: String = CurrencyCatalog.yen) -> Double? {
        guard let amount, let rate, rate > 0 else { return nil }
        return CurrencyCatalog.round(amount * rate, code: base)
    }

    /// 旅行の通貨に直した金額
    func baseAmount(in base: String) -> Double? { Self.converted(amount, rate: rate, into: base) }
    func baseActualAmount(in base: String) -> Double? { Self.converted(actualAmount, rate: rate, into: base) }
}

// MARK: - 通貨

enum CurrencyCatalog {
    static let yen = "JPY"

    /// 選びやすいよう先に並べる通貨（日本からの旅行先で多いもの）
    static let common = ["JPY", "USD", "EUR", "KRW", "TWD", "CNY", "HKD", "THB", "SGD", "VND",
                         "PHP", "IDR", "MYR", "AUD", "NZD", "GBP", "CAD", "CHF"]

    private static let locale = AppLanguage.locale

    /// 「米ドル」「ユーロ」
    static func name(of code: String) -> String {
        locale.localizedString(forCurrencyCode: code) ?? code
    }

    /// 「$120」「₩15,000」「€9.50」。小数は通貨の決まりに合わせる（ウォンや円は小数なし）
    static func format(_ amount: Double, code: String) -> String {
        amount.formatted(.currency(code: code).locale(locale))
    }

    /// 画面に出す金額。円は今までどおり「¥12,000」（日本語の決まりだと全角の「￥」になるため）。
    /// ほかの通貨は「€9.50」「$120」
    static func money(_ amount: Double, code: String) -> String {
        guard code == yen else { return format(amount, code: code) }
        return "¥" + amount.rounded().formatted(.number.precision(.fractionLength(0)))
    }

    /// 金額の欄の前に置く記号（"¥" / "€" / "$"）
    static func symbol(of code: String) -> String {
        if code == yen { return "¥" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = code
        return formatter.currencySymbol ?? code
    }

    /// 金額の欄のうしろに置く呼び名。円は「円」、ほかは "EUR" のようにコードで
    static func unitLabel(of code: String) -> String {
        code == yen ? String(localized: "円") : code
    }

    /// 小数の桁（円・ウォンは 0、ユーロ・ドルは 2）
    static func fractionDigits(of code: String) -> Int {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        return formatter.maximumFractionDigits
    }

    /// その通貨のいちばん小さい単位（円なら 1、ユーロなら 0.01）
    static func minimumUnit(of code: String) -> Double {
        pow(10, -Double(fractionDigits(of: code)))
    }

    /// その通貨の最小の単位で四捨五入する
    static func round(_ amount: Double, code: String) -> Double {
        let unit = minimumUnit(of: code)
        return (amount / unit).rounded() * unit
    }

    /// 入力欄の文字を数にする。全角・カンマ・通貨記号が混ざっていても読む
    static func parse(_ text: String) -> Double? {
        var cleaned = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF10...0xFF19: cleaned.unicodeScalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            case 0xFF0E: cleaned.append(".")
            default: cleaned.unicodeScalars.append(scalar)
            }
        }
        let digits = cleaned.filter { $0.isNumber || $0 == "." }
        guard let value = Double(digits), value >= 0 else { return nil }
        return value
    }

    /// 入力欄に戻すときの書き方（120 / 9.5 / 15000）。余計な 0 は付けない
    static func editingText(_ value: Double?) -> String {
        guard let value else { return "" }
        return value == value.rounded() ? String(Int(value)) : String(value)
    }
}

// MARK: - 旅行のレート

extension TravelPlan {

    /// この旅行で使っている外貨と、そのレート（レート未入力なら nil）。
    /// 支払いだけのレート（`customRate`）は、旅行のレートには数えない
    var exchangeRates: [String: Double?] {
        var result: [String: Double?] = [:]
        for foreign in allForeignCosts {
            if foreign.hasCustomRate {
                if result[foreign.currencyCode] == nil { result[foreign.currencyCode] = .some(nil) }
            } else if let rate = foreign.rate {
                result[foreign.currencyCode] = rate
            } else if result[foreign.currencyCode] == nil {
                result[foreign.currencyCode] = .some(nil)
            }
        }
        return result
    }

    /// その通貨の、この旅行でのレート。入力の初期値に使う
    func exchangeRate(for code: String) -> Double? {
        exchangeRates[code] ?? nil
    }

    /// 同じ通貨の費用を、全部このレートで円に直し直す。
    ///
    /// 「旅行ごとのレート」はここで揃える。1件の予定でレートを直したときも、
    /// 予算の画面でレートを直したときも、同じ旅行の同じ通貨はすべて同じレートになる。
    /// ただし、支払いだけのレートにしたもの（`customRate`）はそのまま（4.0）
    mutating func setExchangeRate(_ rate: Double?, for code: String) {
        for day in daySchedules.indices {
            for index in daySchedules[day].scheduleItems.indices {
                guard var foreign = daySchedules[day].scheduleItems[index].foreignCost,
                      foreign.currencyCode == code, !foreign.hasCustomRate else { continue }
                foreign.rate = rate
                daySchedules[day].scheduleItems[index].foreignCost = foreign
                daySchedules[day].scheduleItems[index].cost = foreign.baseAmount(in: currencyCode)
                daySchedules[day].scheduleItems[index].actualCost = foreign.baseActualAmount(in: currencyCode)
            }
        }
        for index in reservations.indices {
            guard var foreign = reservations[index].foreignCost, foreign.currencyCode == code,
                  !foreign.hasCustomRate else { continue }
            foreign.rate = rate
            reservations[index].foreignCost = foreign
            reservations[index].cost = foreign.baseAmount(in: currencyCode)
        }
        // 「支出を足す」で外貨で入れた支出も（4.4）
        for index in split.expenses.indices {
            guard var foreign = split.expenses[index].foreignCost, foreign.currencyCode == code,
                  !foreign.hasCustomRate else { continue }
            foreign.rate = rate
            split.expenses[index].foreignCost = foreign
            split.expenses[index].refreshAmount(in: currencyCode)
        }
    }

    private var allForeignCosts: [ForeignCost] {
        daySchedules.flatMap(\.scheduleItems).compactMap(\.foreignCost)
            + reservations.compactMap(\.foreignCost)
            + split.expenses.compactMap(\.foreignCost)
    }
}
