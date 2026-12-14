import Foundation
import SwiftUI

/// 費用の入力の中身。旅行の通貨（ふだんは円）でも外貨でも同じ形で持ち、
/// 保存のときに旅行の通貨での金額と外貨の元に分ける
struct CostInput: Equatable {
    var currencyCode = CurrencyCatalog.yen
    /// 旅行の通貨（3.1）。入力欄（`CurrencyCostFields`）が開いたときに旅行に合わせる
    var baseCurrency = CurrencyCatalog.yen
    /// 「1 USD = 150 円」の 150
    var rateText = ""
    /// 予算（選んだ通貨で）
    var amountText = ""
    /// 実際に使った金額（選んだ通貨で）。予約では使わない
    var actualText = ""
    /// この支払いだけのレートにするか（4.0）。オフなら旅行のレートにそろえる
    var customRate = false

    var isForeign: Bool { currencyCode != baseCurrency }

    /// 旅行の通貨に合わせる。外貨で入れていなければ、旅行の通貨で入れていたことにする
    mutating func adopt(baseCurrency base: String) {
        guard base != baseCurrency else { return }
        if currencyCode == baseCurrency { currencyCode = base }
        baseCurrency = base
    }

    init() {}

    /// 保存されている値から入力欄を作る。外貨で入れていれば外貨のまま出す
    init(cost: Double?, actualCost: Double? = nil, foreign: ForeignCost?, base: String = CurrencyCatalog.yen) {
        baseCurrency = base
        currencyCode = base
        if let foreign {
            currencyCode = foreign.currencyCode
            rateText = CurrencyCatalog.editingText(foreign.rate)
            amountText = CurrencyCatalog.editingText(foreign.amount)
            actualText = CurrencyCatalog.editingText(foreign.actualAmount)
            customRate = foreign.hasCustomRate
        } else {
            amountText = CurrencyCatalog.editingText(cost)
            actualText = CurrencyCatalog.editingText(actualCost)
        }
    }

    var amount: Double? { CurrencyCatalog.parse(amountText) }
    var actualAmount: Double? { CurrencyCatalog.parse(actualText) }
    var rate: Double? { CurrencyCatalog.parse(rateText).flatMap { $0 > 0 ? $0 : nil } }

    /// 選べる通貨。旅行の通貨、この旅行で使っている通貨、よく使う通貨の順
    static func currencyChoices(base: String, tripRates: [String: Double?]) -> [String] {
        let used = tripRates.keys.sorted()
        return [base] + used.filter { $0 != base }
            + CurrencyCatalog.common.filter { $0 != base && !used.contains($0) }
    }

    /// 通貨を変える。外貨なら、この旅行で前に使ったレートを入れておく
    mutating func select(_ code: String, tripRates: [String: Double?]) {
        currencyCode = code
        customRate = false
        if code != baseCurrency, let rate = tripRates[code] ?? nil {
            rateText = CurrencyCatalog.editingText(rate)
        } else if code == baseCurrency {
            rateText = ""
        }
    }

    /// 「この支払いだけ別のレート」を切り替える。戻したときは、旅行のレートに戻す
    mutating func setCustomRate(_ on: Bool, tripRates: [String: Double?]) {
        customRate = on
        if !on, let trip = tripRates[currencyCode] ?? nil {
            rateText = CurrencyCatalog.editingText(trip)
        }
    }

    /// 保存する値。円の金額は、外貨ならレートを掛けたもの（レートが無ければ空）
    var result: (cost: Double?, actualCost: Double?, foreign: ForeignCost?) {
        guard isForeign else { return (amount, actualAmount, nil) }
        guard amount != nil || actualAmount != nil else { return (nil, nil, nil) }
        let foreign = ForeignCost(currencyCode: currencyCode, rate: rate, amount: amount, actualAmount: actualAmount,
                                  customRate: customRate ? true : nil)
        return (foreign.baseAmount(in: baseCurrency), foreign.baseActualAmount(in: baseCurrency), foreign)
    }
}

/// 費用の入力欄（通貨の選択・金額・外貨ならレート）。
///
/// 外貨を選ぶと「1 USD = ○ 円」の欄が出る。同じ旅行で前に入れたレートがあれば最初から入れておく
/// （旅行ごとのレート。保存すると同じ旅行の同じ通貨はすべてこのレートに揃う）。
/// 「この支払いだけ別のレート」をオンにすると、その支払いだけ別のレートで計算する（4.0。ご要望から）
struct CurrencyCostFields: View {
    @Binding var input: CostInput
    /// 実際に使った金額の欄も出すか（予定では出す、予約では出さない）
    var showsActual = false
    /// この旅行で使っている通貨とレート（`TravelPlan.exchangeRates`）
    var tripRates: [String: Double?] = [:]
    /// 旅行の通貨（`TravelPlan.currencyCode`。3.1）
    var baseCurrency: String = CurrencyCatalog.yen
    var accent: Color
    var textColor: Color
    var secondaryText: Color
    var successColor: Color = .green
    var fieldBackground: Color

    /// この旅行で使っている通貨を先に、そのあとよく使う通貨を並べる
    private var currencyChoices: [String] {
        CostInput.currencyChoices(base: baseCurrency, tripRates: tripRates)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            amountRow(icon: baseCurrency == CurrencyCatalog.yen ? "yensign.circle" : "banknote", placeholder: showsActual ? String(localized: "予算") : String(localized: "費用"),
                      text: $input.amountText, iconColor: accent.opacity(0.7), showsPicker: true)

            if showsActual {
                // 旅行後に実際いくら使ったかを記録する欄
                amountRow(icon: "checkmark.circle", placeholder: String(localized: "実際に使った金額"),
                          text: $input.actualText, iconColor: successColor.opacity(0.8), showsPicker: false)
            }

            if input.isForeign {
                rateRow
            } else {
                // 予定ごとに通貨を選べるのに、気づかれていなかった（「通貨を選べるようにしてほしい」というご要望から。3.8）
                Text("現地の通貨で払うものは、金額の右の「\(unitLabel)」を押すと通貨を変えられます")
                    .font(.caption2)
                    .foregroundColor(secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { input.adopt(baseCurrency: baseCurrency) }
    }

    private func amountRow(icon: String, placeholder: String, text: Binding<String>,
                           iconColor: Color, showsPicker: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(iconColor)
                .frame(width: 24)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .foregroundColor(textColor)
            if showsPicker {
                currencyMenu
            } else {
                Text(unitLabel)
                    .foregroundColor(secondaryText)
            }
        }
        .padding(14)
        .background(fieldBackground)
        .cornerRadius(AppRadius.medium)
    }

    /// 円は「円」、外貨と円以外の旅行の通貨は通貨コードで出す
    private var unitLabel: String {
        CurrencyCatalog.unitLabel(of: input.currencyCode)
    }

    private var currencyMenu: some View {
        Menu {
            ForEach(currencyChoices, id: \.self) { code in
                Button {
                    select(code)
                } label: {
                    if code == input.currencyCode {
                        Label(menuTitle(code), systemImage: "checkmark")
                    } else {
                        Text(menuTitle(code))
                    }
                }
            }
        } label: {
            // 押せると分かるよう、枠のついたボタンの形にする（3.8。文字だけだと単位の表示に見えていた）
            HStack(spacing: 3) {
                Text(unitLabel)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(accent.opacity(0.12)))
        }
        .accessibilityLabel(Text("通貨：\(CurrencyCatalog.name(of: input.currencyCode))"))
    }

    private func menuTitle(_ code: String) -> String {
        "\(CurrencyCatalog.shortName(of: code))（\(code)）"
    }

    /// 通貨を変えたら、この旅行で前に使ったレートを入れておく
    private func select(_ code: String) {
        input.select(code, tripRates: tripRates)
    }

    private var rateRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("1 \(input.currencyCode) =")
                    .foregroundColor(textColor)
                TextField("レート", text: $input.rateText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .foregroundColor(textColor)
                    .frame(maxWidth: 110)
                Text(CurrencyCatalog.unitLabel(of: baseCurrency))
                    .foregroundColor(secondaryText)
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(fieldBackground)
            .cornerRadius(AppRadius.medium)

            // カードや払った日でレートが違うときに（4.0。ご要望から）
            Toggle(isOn: Binding(get: { input.customRate }, set: { input.setCustomRate($0, tripRates: tripRates) })) {
                Text("この支払いだけ別のレート")
                    .font(.subheadline)
                    .foregroundColor(textColor)
            }
            .tint(accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            Text(conversionNote)
                .font(.caption)
                .foregroundColor(secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 旅行のレート（「1 HKD = 20円」）。まだ無ければ nil
    private var tripRateText: String? {
        guard let rate = tripRates[input.currencyCode] ?? nil else { return nil }
        return "1 \(input.currencyCode) = \(CurrencyCatalog.editingText(rate))\(CurrencyCatalog.unitLabel(of: baseCurrency))"
    }

    private var baseName: String { CurrencyCatalog.shortName(of: baseCurrency) }

    private var conversionNote: String {
        let result = input.result
        guard input.rate != nil else {
            return String(localized: "レートを入れると、\(baseName)に直して予算の合計に入ります。両替したときのレートを入れてください。")
        }
        var parts: [String] = []
        if let base = result.cost { parts.append(String(localized: "予算 約\(CurrencyCatalog.money(base, code: baseCurrency))")) }
        if showsActual, let base = result.actualCost { parts.append(String(localized: "実績 約\(CurrencyCatalog.money(base, code: baseCurrency))")) }
        let converted = parts.isEmpty ? "" : parts.joined(separator: "・") + "。"
        if input.customRate {
            let trip = tripRateText.map { String(localized: "旅行のレート（\($0)）は変わりません。") } ?? ""
            return converted + String(localized: "この支払いだけ、このレートで\(baseName)に直します。") + trip
        }
        return converted + String(localized: "この旅行の \(input.currencyCode) は、すべてこのレートで\(baseName)に直します。")
            + String(localized: "カードや払った日でレートが違う支払いは、上の「この支払いだけ別のレート」をオンにしてください。")
    }
}
