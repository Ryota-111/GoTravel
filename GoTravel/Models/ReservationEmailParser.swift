import Foundation

// MARK: - 下書き

/// 予約確認メールから読み取った、予約の下書き。
///
/// **そのまま保存しない。** 予約の編集画面に入れた状態で開き、確かめてから保存してもらう。
/// 読み違えても「直す手間」で済むようにするため。
///
/// 日時は年月日と時分のまま持ち、どこの時間帯かは決めない。予約確認メールには
/// 時間帯が書かれていないことが多いので、取り込むときに時差対応の仕組みで決める
struct ReservationDraft: Equatable {
    var kind: Reservation.Kind
    var title: String = ""
    var confirmationNumber: String?
    var transportNumber: String?
    var departurePlace: String?
    var arrivalPlace: String?
    /// 始まり（出発・チェックイン・受け取り）
    var start: DateComponents?
    /// 到着（飛行機・新幹線）
    var arrival: DateComponents?
    /// 終わり（チェックアウト・返却）
    var end: DateComponents?
    /// 年が書いていなかったので補った。画面で確かめてもらう
    var guessedYear = false
    /// 支払った金額。1通に複数の予約があるときは、1件目にだけ入れる（合計なので）
    var cost: Double?
    /// 金額の通貨。韓国語のメールの「원」「₩」はウォン（4.3）。書いていなければ円
    var costCurrency: String = CurrencyCatalog.yen
    /// 座席（「23A」「5号車6番E席」。3.8）。飛行機・電車・バス・船だけ
    var seat: String?
}

// MARK: - 読み取り

/// 予約確認メールの本文から、予約の下書きを作る（決まった形の読み取り）。
///
/// 便名・列車名・予約番号・日付と時刻・空港や駅の名前のように、書き方の決まったものを拾う。
/// 航空会社や予約サイトごとの文面の違いは、なるべく言葉の手がかり（「チェックイン」
/// 「予約番号」など）で吸収する。
///
/// 精度は `~/Developer/travory-reservation-emails/` の実際のメールで測る
/// （`ReservationEmailSampleTests`）
enum ReservationEmailParser {

    /// - Parameters:
    ///   - kind: 利用者が選んだ種類。選んでいれば、文面から当てずにこれで読む
    ///   - referenceDate: 年が書いていない日付を補う基準（ふつうは今日）
    static func parse(_ rawText: String, kind chosenKind: Reservation.Kind? = nil,
                      referenceDate: Date = Date()) -> [ReservationDraft] {
        let text = tableToLabelValues(normalized(rawText))
        let kind = chosenKind ?? detectKind(text)
        // 受付・支払いの日時や、キャンセル・有効の期限は、予約の日時として使わない。
        // 3.7 までは、予約の日時が1つも無いと管理用の日時に戻って使っていた。誤った日時を入れるより空のほうがよい（3.8）
        let events = dateTimeEvents(in: text, referenceDate: referenceDate).filter { !$0.isAdministrative }
        let confirmation = confirmationNumber(in: text, kind: kind)

        var drafts: [ReservationDraft]
        switch kind {
        case .flight:
            drafts = flightDrafts(in: text, events: events)
        case .train:
            drafts = trainDrafts(in: text, events: events)
        case .bus, .ferry:
            // 便名の決まった書き方が無いので、日付・時刻・発着地で読む（3.8）
            drafts = [routeDraftWithoutNumber(kind: kind, in: text, events: events)]
        case .hotel:
            drafts = [periodDraft(kind: .hotel, in: text, events: events,
                                  startWords: ["チェックイン", "宿泊日", "到着日", "check-in", "check in", "arrival", "arrive",
                                               // 「到着予定時刻：18:00」。チェックインの時刻が無い宿の目安（3.8）
                                               "到着予定時刻", "到着予定",
                                               // 韓国語（4.3）
                                               "체크인", "입실", "도착 예정"],
                                  endWords: ["チェックアウト", "出発日", "check-out", "check out", "departure", "depart",
                                             "체크아웃", "퇴실"])]
        case .parking:
            drafts = [periodDraft(kind: .parking, in: text, events: events,
                                  startWords: ["入庫", "利用開始", "駐車開始", "利用日時", "입차", "이용 시작"],
                                  endWords: ["出庫", "利用終了", "駐車終了", "출차", "이용 종료"])]
        case .rentalCar:
            drafts = [periodDraft(kind: .rentalCar, in: text, events: events,
                                  startWords: ["貸出", "貸渡", "出発", "受取", "受け取り", "pick-up", "pickup", "pick up",
                                               "대여", "인수", "픽업"],
                                  endWords: ["返却", "return", "drop-off", "drop off", "반납"])]
        default:
            drafts = [singleDateDraft(kind: kind, in: text, events: events)]
        }

        // 飛行機・新幹線と分かっても、便名・列車名が見つからないと下書きが無かった。
        // そのときに読めていた日付や時刻まで捨てて「見つかりませんでした」になっていた（ご報告から。3.8）
        if drafts.isEmpty, kind.usesRoute {
            drafts = [routeDraftWithoutNumber(kind: kind, in: text, events: events)]
        }
        if drafts.isEmpty {
            drafts = [ReservationDraft(kind: kind)]
        }
        for index in drafts.indices where drafts[index].confirmationNumber == nil {
            drafts[index].confirmationNumber = confirmation
        }
        if let paid = paidAmountAndCurrency(in: text) {
            drafts[0].cost = paid.amount
            drafts[0].costCurrency = paid.currency
        }
        // 座席（3.8）。便・列車の数と同じだけ見つかれば順に、1件だけなら1つ目を入れる
        if kind.usesRoute {
            let found = seats(in: text)
            if found.count == drafts.count {
                for index in drafts.indices { drafts[index].seat = found[index] }
            } else if drafts.count == 1, let first = found.first {
                drafts[0].seat = first
            }
        }
        return drafts
    }

    // MARK: - 金額

    /// 支払いの合計を探すラベル。前にあるものほど確か
    /// （「お支払い金額」「割引後」はクーポンやポイントを引いた後、「合計」は引く前のことがある）。
    /// 合計が書いていない航空券のために、運賃や領収額も最後に探す
    private static let amountLabels = ["割引後料金合計", "割引後合計", "割引後の合計", "お支払い金額", "お支払金額", "お支払額",
                                       "支払い金額", "支払金額", "ご請求額", "お支払い総額", "支払総額", "合計金額", "料金合計",
                                       "総額", "合計",
                                       // 韓国語（4.3）。「결제 금액」はクーポンやポイントを引いた後
                                       "총 결제 금액", "총 결제금액", "최종 결제 금액", "최종 결제금액", "결제 금액", "결제금액",
                                       "총 금액", "총금액", "총 요금", "총액", "합계",
                                       "total", "領収額", "発売額", "運賃額", "航空券代金",
                                       // カーシェア（Times CAR）の「課金予定料金」（3.8）
                                       "課金予定料金", "利用予定料金", "運賃",
                                       // 宿の代金（合計が無いとき。3.8）
                                       "宿泊代金", "宿泊料金"]

    /// 支払った金額。ラベルの後ろ（改行1つまで）にある最初の円かウォンの金額を使う。
    /// 小計や1枚あたりの値段を拾わないよう、ラベルの無い金額は使わない。
    /// ドル・ユーロは、書き方がまちまちなので読まない
    static func paidAmount(in text: String) -> Double? {
        paidAmountAndCurrency(in: text)?.amount
    }

    /// 金額と通貨。ウォンは「₩」「원」「KRW」（4.3）、円は「¥」「円」「JPY」「엔」
    static func paidAmountAndCurrency(in text: String) -> (amount: Double, currency: String)? {
        // 「【合　計】」のように、字のあいだに空白を入れて幅をそろえたラベルも読む（3.8。アパホテル）
        let text = text.replacingOccurrences(of: #"合[ \t\u3000]+計"#, with: "合計", options: .regularExpression)
        let ns = text as NSString
        let amount = #"^[^\n]{0,30}?(?:\n[^\n]{0,30}?)?(?:[¥￥]\s?([\d,]+)|([\d,]+)\s?円|JPY\s?([\d,]+)|·\s?(\d{1,3}(?:,\d{3})+|\d{3,})(?=\s?[(（\n]|\s*\z)|([\d,]+)\s?엔|[₩￦]\s?([\d,]+)|([\d,]+)\s?원|KRW\s?([\d,]+)|([\d,]+)\s?KRW)"#
        guard let amountRegex = try? NSRegularExpression(pattern: amount, options: [.caseInsensitive]) else { return nil }

        for label in amountLabels {
            var searchStart = 0
            while searchStart < ns.length {
                let found = ns.range(of: label, options: [.caseInsensitive],
                                     range: NSRange(location: searchStart, length: ns.length - searchStart))
                guard found.location != NSNotFound else { break }
                searchStart = found.location + found.length

                // 「小計」「subtotal」のような別の言葉の一部は飛ばす
                if found.location > 0,
                   let before = ns.substring(with: NSRange(location: found.location - 1, length: 1)).first,
                   before == "小" || before.isLetter && before.isASCII { continue }

                let rest = ns.substring(from: searchStart)
                let restNS = rest as NSString
                guard let match = amountRegex.firstMatch(in: rest, range: NSRange(location: 0, length: restNS.length)) else { continue }
                // 4つ目は、写真から読んだ文字で「¥」が「·」に化けたもの（「Total·4,000(inc.tax)」）
                for group in 1...9 {
                    let range = match.range(at: group)
                    guard range.location != NSNotFound else { continue }
                    let digits = restNS.substring(with: range).replacingOccurrences(of: ",", with: "")
                    if let value = Double(digits), value > 0 {
                        return (value, group >= 6 ? "KRW" : CurrencyCatalog.yen)
                    }
                }
            }
        }
        return nil
    }

    // MARK: - 下ごしらえ

    /// 全角の英数字・記号と全角スペースを半角にする。
    /// カタカナは触らない（`fullwidthToHalfwidth` はカタカナまで半角にしてしまう）
    static func normalized(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF01...0xFF5E:
                scalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            case 0x3000:
                scalars.append(" ")
            default:
                // アラビア語やタイ語などの数字（٢٠٢٦、๒๐๒๖）も半角にする。
                // 正規表現の `\d` はこれらにも一致するが、`Int()` は半角しか読めないので、
                // そのまま進むと日付を数に直すところで落ちる
                if !scalar.isASCII, scalar.properties.numericType == .decimal,
                   let value = scalar.properties.numericValue, (0...9).contains(value) {
                    scalars.append(Unicode.Scalar(UInt8(0x30 + Int(value))))
                } else {
                    scalars.append(scalar)
                }
            }
        }
        return String(scalars)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    /// 表の形（ラベルだけの行の次に、値だけの行が並ぶ）を「ラベル：値」の行に直す。
    ///
    /// 「予約ID • チェックイン日 • チェックアウト日」の次の行に「1234567890 2025/09/17 2025/09/18」
    /// のように並ぶ書き方（agoda など）。直さないと、どの日付がどのラベルのものか分からない
    static func tableToLabelValues(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        var index = 0
        while index + 1 < lines.count {
            let header = tableCells(lines[index])
            let values = tableCells(lines[index + 1])
            // 見出しの行は3つ以上に分かれていて、数字を含まない
            if header.count >= 3, header.count == values.count,
               !header.contains(where: { $0.contains(where: \.isNumber) }) {
                let merged = zip(header, values).map { "\($0)：\($1)" }
                lines.replaceSubrange(index...(index + 1), with: merged)
                index += merged.count
            } else if header.count >= 2, header.count == values.count,
                      header.allSatisfy({ $0.contains(where: \.isNumber) }),
                      values.allSatisfy({ cell in
                          !cell.contains(where: \.isNumber) && reservationLabelWords.contains { cell.lowercased().contains($0) }
                      }) {
                // 逆の並び：値の行の下にラベルの行が来る（「July 07, 2024  July 09, 2024」の下に
                // 「Check-In  Check-Out」）。ラベルが予約の言葉のときだけ直す
                let merged = zip(values, header).map { "\($0)：\($1)" }
                lines.replaceSubrange(index...(index + 1), with: merged)
                index += merged.count
            } else {
                index += 1
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func tableCells(_ line: String) -> [String] {
        line.components(separatedBy: "\t")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "•" && $0 != "・" }
    }

    // MARK: - 種類

    static func detectKind(_ text: String) -> Reservation.Kind {
        let lower = text.lowercased()
        func score(_ words: [String]) -> Int {
            words.reduce(0) { $0 + lower.components(separatedBy: $1.lowercased()).count - 1 }
        }

        // 便名や列車名そのものが見つかれば、いちばん強い手がかりにする。
        // 「往路 JL915 羽田 → 那覇」のように、言葉の手がかりが無い文面もあるため
        let flightCount = flightNumbers(in: text).count
        let trainCount = trainNames(in: text).count

        // 便名があるなら、「eチケット」「itinerary」は航空券の控えのこと（入場のチケットではない）
        let eTicket = flightCount > 0 ? score(["eチケット", "electronic ticket", "e-ticket", "itinerary", "航空券"]) : 0

        let scores: [(Reservation.Kind, Int)] = [
            (.flight, flightCount * 3 + eTicket + score(["便名", "搭乗", "フライト", "航空", "空港", "flight", "boarding", "airline", "airport",
                                                                     // 韓国語（4.3）
                                                                     "항공", "편명", "탑승", "공항"])),
            (.train, trainCount * 3 + score(["新幹線", "号車", "乗車", "列車", "えきねっと", "スマートex", "ex予約",
                                             "신칸센", "열차", "호차", "ktx", "srt", "코레일"])),
            // バス・船（3.8）。「乗車」は電車と同じなので、バス・船の言葉で決める
            (.bus, score(["高速バス", "夜行バス", "バスタ", "バス停", "バスのご予約", "バス予約", "ハイウェイバス", "willer", "highway bus", "express bus",
                            "고속버스", "시외버스", "야간버스", "버스 예매", "버스터미널"]) * 2),
            (.ferry, score(["フェリー", "乗船", "出航", "出港", "船便", "ferry", "페리", "여객선", "승선"]) * 2),
            (.hotel, score(["チェックイン", "チェックアウト", "宿泊", "ご宿泊", "泊", "check-in", "check-out", "check in", "hotel", "night", "accommodation", "airbnb",
                            "체크인", "체크아웃", "숙박", "숙소", "호텔", "객실", "입실", "퇴실"])),
            (.rentalCar, score(["レンタカー", "貸出", "貸渡", "返却", "車種", "rent a car", "rental car", "car rental", "pick-up", "drop-off", "vehicle",
                                "렌터카", "렌트카", "반납", "차종"])),
            // 「駐車場」だけでは決めない。宿やレストランの案内にも駐車場のことが書いてあるため
            (.parking, score(["入庫", "出庫", "駐車予約", "駐車場の予約", "駐車場予約", "akippa", "特p", "軒先パーキング", "タイムズのb",
                              "입차", "출차", "주차 예약", "주차장 예약"]) * 2),
            // 「来店」だけでは決めない。体験や来店予約、店頭での受け取りでも使う言葉のため
            (.restaurant, score(["レストラン", "ご来店日時", "ディナー", "ランチ", "お席", "コース料理", "restaurant", "dinner", "lunch", "table for", "party of", "opentable",
                                 "레스토랑", "식당", "방문 일시", "방문일시", "디너", "런치", "캐치테이블", "테이블링"])),
            // 来店予約・入場予約・体験・施設の予約はチケットとして扱う
            (.ticket, score(["入場", "チケット", "公演", "開演", "体験", "ツアー", "アクティビティ", "開始時間",
                             "整理番号", "当選", "先着", "入場券", "eチケット", "パスポート", "入園", "利用人数", "ticket", "admission", "tour", "activity", "klook", "viator", "getyourguide",
                             "입장", "티켓", "공연", "체험", "투어", "액티비티", "관람", "클룩", "마이리얼트립", "kkday", "바우처"])),
            // 注文の受け取り（ケーキなど）は、どの種類にも当てはまらないので「その他」
            (.other, score(["ご注文", "受取り", "受け取り", "テイクアウト", "オーダー", "주문"]))
        ]
        guard let best = scores.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return .other }
        return best.0
    }

    // MARK: - 予約番号

    private static let confirmationLabel = #"(?:予約番号|予約コード|予約確認番号|確認番号|確認コード|予約ID|予約No\.?|受付番号|予約依頼番号|依頼番号|予約申込番号|受付ID|整理番号|お預かり番号|お申込番号|申込番号|confirmation (?:number|code|no\.?)|booking (?:reference|number|id|no\.?)|reservation (?:number|code|no\.?)|itinerary number|booking code|record locator|pnr|예약\s?번호|예약\s?코드|확인\s?번호|訂位代號|訂位代号|訂位編號|預訂編號|预订编号|訂單編號|订单编号|訂單號碼|订单号|確認號碼|确认号码)"#

    /// 予約そのものの番号ではないこともあるラベル（受付・整理・申込の番号）。
    /// 予約番号・確認番号が別にあれば、そちらを使う（3.8）
    private static let weakConfirmationLabels = ["受付番号", "受付ID", "整理番号", "お預かり番号", "お申込番号", "申込番号",
                                                 "予約依頼番号", "依頼番号", "予約申込番号"]

    static func confirmationNumber(in text: String, kind: Reservation.Kind? = nil) -> String? {
        // ラベルと同じ行、またはすぐ次の行に書かれていることが多い
        // 「【確認番号】」のように閉じ括弧が挟まる書き方もある
        let pattern = "(" + confirmationLabel + ")" + #"\s*[】\])）]?\s*[:：]?\s*\n?\s*([A-Za-z0-9][A-Za-z0-9-]{3,})"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        // ラベルの後ろが番号らしくなければ、次に出てくるラベルを見る
        // （「Confirmation number will be sent…」の「will」を番号にしない）。
        // 予約番号・確認番号を、受付番号・整理番号より先に使う（3.8）
        var weak: String?
        for match in regex.matches(in: text, range: range) {
            let label = ns.substring(with: match.range(at: 1))
            let value = ns.substring(with: match.range(at: 2))
            guard looksLikeCode(value), !isNotConfirmation(value, kind: kind) else { continue }
            if weakConfirmationLabels.contains(where: label.contains) {
                if weak == nil { weak = value }
            } else {
                return value
            }
        }
        if let weak { return weak }

        // 「Booking confirmation」の見出しだけの行の次に、番号だけの行が来る書き方
        let heading = #"(?m)^[ \t]*(?:booking|reservation) confirmation[ \t]*\n[ \t]*([A-Za-z0-9][A-Za-z0-9-]{3,})[ \t]*$"#
        if let headingRegex = try? NSRegularExpression(pattern: heading, options: [.caseInsensitive]) {
            for match in headingRegex.matches(in: text, range: range) {
                let value = ns.substring(with: match.range(at: 1))
                if looksLikeCode(value), !isNotConfirmation(value, kind: kind) { return value }
            }
        }
        return nil
    }

    /// 番号らしい並びか。数字を含むか、大文字だけの5文字以上（「KXJHLM」のような航空券の予約番号）
    private static func looksLikeCode(_ value: String) -> Bool {
        if value.contains(where: \.isNumber) { return true }
        let letters = value.filter(\.isLetter)
        return letters.count >= 5 && letters.allSatisfy(\.isUppercase)
    }

    /// 形から見て予約番号ではないもの（3.8）：電話番号・日付・長すぎる数字、飛行機では13桁の航空券番号
    static func isNotConfirmation(_ value: String, kind: Reservation.Kind? = nil) -> Bool {
        let digits = value.filter(\.isNumber)
        // 電話番号（022-395-2211、0120-123-456、09012345678）
        if value.wholeMatch(of: /0\d{1,4}-\d{1,4}-\d{3,4}/) != nil { return true }
        if value.allSatisfy(\.isNumber), value.hasPrefix("0"), value.count == 10 || value.count == 11 { return true }
        // 航空券の番号（航空会社の3桁＋10桁）。予約番号は別に書いてある。
        // 宿の予約番号には13桁の数字もあるので、飛行機のときだけ
        if kind == .flight, value.allSatisfy(\.isNumber), value.count == 13 { return true }
        // 日付（2026-12-01）
        if value.wholeMatch(of: /\d{4}-\d{1,2}-\d{1,2}/) != nil { return true }
        // 数字だけで長すぎるもの（カード番号・会員番号など）
        if value.allSatisfy(\.isNumber), digits.count > 16 { return true }
        // 小文字と数字の混ざった短い並び（「4u1b」）。写真の読み違いで、予約番号にこの形はまず無い
        if value.count <= 5, value.contains(where: \.isLowercase), !digits.isEmpty { return true }
        return false
    }

    /// 値のすぐ前（同じ行）に、予約番号ではない番号のラベルがあるか（AI の答えを確かめるときに使う）
    static let nonConfirmationLabels = ["電話", "tel", "phone", "fax", "航空券", "空券", "券番号", "チケット番号", "ticket",
                                        "会員", "member", "部屋", "room", "郵便", "〒", "管理番号", "カード", "card",
                                        "郵便番号", "払込", "お問い合わせ番号"]

    static func isLabeledAsOtherNumber(_ value: String, in text: String) -> Bool {
        let ns = text as NSString
        var searchRange = NSRange(location: 0, length: ns.length)
        var sawUnlabeled = false
        while true {
            let found = ns.range(of: value, options: [.caseInsensitive], range: searchRange)
            guard found.location != NSNotFound else { break }
            let lineRange = ns.lineRange(for: found)
            let start = max(lineRange.location, found.location - 24)
            let prefix = ns.substring(with: NSRange(location: start, length: found.location - start)).lowercased()
            if nonConfirmationLabels.contains(where: { prefix.contains($0) }) {
                // 同じ行のもっと近くに予約番号のラベルがあれば、そちらのもの
                if prefix.range(of: confirmationLabel, options: [.regularExpression, .caseInsensitive]) == nil {
                    searchRange = NSRange(location: found.location + found.length,
                                          length: ns.length - found.location - found.length)
                    continue
                }
            }
            sawUnlabeled = true
            break
        }
        return !sawUnlabeled && ns.range(of: value, options: .caseInsensitive).location != NSNotFound
    }

    // MARK: - 日時

    struct DateTimeEvent {
        let position: Int
        let components: DateComponents
        let guessedYear: Bool
        /// 受付・支払いの日時や、キャンセル・有効の期限。予約の日時としては使わない
        var isAdministrative = false
    }

    /// 日付の直前（同じ行、または日付だけの行ならその前の行）にこれがあれば、予約の日時ではない
    private static let administrativeWords = ["受付日", "予約受付", "お支払い日", "お支払日", "支払日", "支払期限",
                                              "お支払期限", "購入日", "申込日", "お申込日", "注文日", "送信日",
                                              "発行日", "発送日", "キャンセル", "期限",
                                              // 韓国語（4.3）。「예약일시」は来店の日時のこともあるので入れない
                                              "결제일", "결제 일시", "결제 기한", "결제기한", "구매일", "주문일", "주문 일시",
                                              "발행일", "발권일", "접수일", "신청일", "예약 접수", "취소", "기한", "환불"]

    /// 英語の文面での同じ手がかり。大文字・小文字を区別せずに見る
    private static let englishAdministrativeWords = ["booked on", "booking date", "booking made", "order date", "ordered on",
                                                     "issued", "payment", "paid on", "purchase", "cancel", "deadline"]

    private static let reservationLabelWords = ["チェックイン", "チェックアウト", "来店", "出発", "到着", "返却",
                                                "貸出", "乗車", "搭乗", "開催", "入園", "受取", "受け取り", "宿泊",
                                                "check-in", "check in", "check-out", "check out", "arrival", "arrive",
                                                "departure", "depart", "pick-up", "pickup", "pick up", "drop-off", "return",
                                                "체크인", "체크아웃", "입실", "퇴실", "출발", "도착", "대여", "반납", "탑승",
                                                "승차", "방문", "이용", "입장", "입차", "출차"]

    private static func isAdministrative(_ range: NSRange, in ns: NSString) -> Bool {
        let lineRange = ns.lineRange(for: range)
        var prefix = ns.substring(with: NSRange(location: lineRange.location, length: range.location - lineRange.location))
        // 「予約受付日」の次の行に日付だけ、という書き方もあるので、そのときは前の行を見る
        if prefix.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces).union(.symbols)).isEmpty,
           lineRange.location > 0 {
            let previous = ns.lineRange(for: NSRange(location: lineRange.location - 1, length: 0))
            prefix = ns.substring(with: previous)
        }
        let lowerPrefix = prefix.lowercased()
        // 転送したメールの頭の「Date:」は送信日時。英語の予約では「Date: Fri, Oct 9」が
        // 予約の日付の見出しでもあるので、「From:」「Subject:」と並ぶときだけ送信日時とみなす
        if prefix.trimmingCharacters(in: .whitespaces).hasPrefix("Date:"),
           ns.range(of: "From:").location != NSNotFound || ns.range(of: "Subject:").location != NSNotFound {
            return true
        }
        if administrativeWords.contains(where: prefix.contains)
            || englishAdministrativeWords.contains(where: lowerPrefix.contains) { return true }
        // 直前が予約のラベルなら、後ろに「まで」があっても予約の日時。
        // 「チェックアウト 2026年10月8日 （11:00まで）」は期限ではなく、チェックアウトの時刻
        if reservationLabelWords.contains(where: lowerPrefix.contains) { return false }

        let end = range.location + range.length
        let suffix = ns.substring(with: NSRange(location: end, length: min(20, lineRange.location + lineRange.length - end)))
        // 「2026年9月28日 23:59まで」「2026年5月19日以降」は期限の話
        if suffix.contains("まで") || suffix.contains("以降") { return true }
        // 韓国語の「12월 18일까지」「이후」。ただし「12월 20일 ~ 12월 22일까지」の期間の終わりは予約の日付（4.3）
        if suffix.contains("까지") || suffix.contains("이후"),
           !prefix.contains(where: { "~～〜".contains($0) }), !prefix.contains("부터") { return true }
        // 「［2026/03/13 22:50:55］」のように秒まである時刻は、送信や決済の記録
        if suffix.range(of: #"^[\s(（)）\p{Han}]*\d{1,2}:\d{2}:\d{2}"#, options: .regularExpression) != nil { return true }
        return false
    }

    /// 年の無い「12/23」を日付として読んでよい見出し
    private static let shortDateLabels = ["搭乗日", "乗車日", "出発日", "到着日", "利用日", "宿泊日", "来店日", "日付",
                                          "탑승일", "출발일", "도착일", "이용일", "방문일", "날짜"]

    /// 本文の中の「日付（＋近くの時刻）」を、出てくる順に拾う
    static func dateTimeEvents(in text: String, referenceDate: Date) -> [DateTimeEvent] {
        let ns = text as NSString
        let monthFirst = numericDatesAreMonthFirst(in: text, referenceDate: referenceDate)
        let patterns: [(String, (NSTextCheckingResult) -> (y: Int?, m: Int, d: Int)?)] = [
            // 2026年10月6日 / 2026/10/06 / 2026-10-06 / 2026.10.6
            // 韓国語の 2026년 10월 6일 も同じ形で読む（4.3）
            (#"(20\d{2})\s*[年년/\-.]\s*(\d{1,2})\s*[月월/\-.]\s*(\d{1,2})\s*[日일]?"#, { m in
                (Int(ns.substring(with: m.range(at: 1))), Int(ns.substring(with: m.range(at: 2)))!, Int(ns.substring(with: m.range(at: 3)))!)
            }),
            // 10/06/2026（アメリカ式）/ 06.10.2026（ヨーロッパ式）。どちらかは本文全体で決める
            (numericDatePattern, { m in
                let first = Int(ns.substring(with: m.range(at: 1)))!
                let second = Int(ns.substring(with: m.range(at: 2)))!
                let year = Int(ns.substring(with: m.range(at: 3)))
                return monthFirst ? (year, first, second) : (year, second, first)
            }),
            // 26/4/16（年が2桁）
            (#"(?<![\d/])(\d{2})/(\d{1,2})/(\d{1,2})(?![\d/])"#, { m in
                (2000 + Int(ns.substring(with: m.range(at: 1)))!, Int(ns.substring(with: m.range(at: 2)))!, Int(ns.substring(with: m.range(at: 3)))!)
            }),
            // 10月6日（年なし）
            (#"(?<![\d/])(\d{1,2})月\s*(\d{1,2})日"#, { m in
                (nil, Int(ns.substring(with: m.range(at: 1)))!, Int(ns.substring(with: m.range(at: 2)))!)
            }),
            // 10월 6일（年なし。4.3）
            (#"(?<![\d/])(\d{1,2})\s*월\s*(\d{1,2})\s*일"#, { m in
                (nil, Int(ns.substring(with: m.range(at: 1)))!, Int(ns.substring(with: m.range(at: 2)))!)
            }),
            // 12/23（年なし。Wallet の搭乗券など）。分数や「2人/1室」と取り違えないよう、
            // 同じ行かすぐ上の行に「搭乗日」などの日付の見出しがあるときだけ（3.8）
            (#"(?<![\d/:.])(1[0-2]|0?[1-9])/(3[01]|[12]\d|0?[1-9])(?![\d/])"#, { m in
                let line = ns.lineRange(for: m.range)
                var around = ns.substring(with: NSRange(location: line.location, length: m.range.location - line.location))
                if line.location > 0 {
                    around += ns.substring(with: ns.lineRange(for: NSRange(location: line.location - 1, length: 0)))
                }
                guard shortDateLabels.contains(where: around.contains) else { return nil }
                return (nil, Int(ns.substring(with: m.range(at: 1)))!, Int(ns.substring(with: m.range(at: 2)))!)
            }),
            // Oct 6, 2026 / October 6th 2026
            (monthName + #"\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(20\d{2})"#, { m in
                (Int(ns.substring(with: m.range(at: 3))), monthNumber(ns.substring(with: m.range(at: 1))), Int(ns.substring(with: m.range(at: 2)))!)
            }),
            // 6 Oct 2026 / 6th October, 2026
            (#"(\d{1,2})(?:st|nd|rd|th)?\s+"# + monthName + #",?\s+(20\d{2})"#, { m in
                (Int(ns.substring(with: m.range(at: 3))), monthNumber(ns.substring(with: m.range(at: 2))), Int(ns.substring(with: m.range(at: 1)))!)
            }),
            // 05MAR2025（航空券の控えの書き方。空白なしで続ける）
            (#"(?<![A-Za-z0-9])(\d{2})(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)(20\d{2})(?![A-Za-z0-9])"#, { m in
                (Int(ns.substring(with: m.range(at: 3))), monthNumber(ns.substring(with: m.range(at: 2))), Int(ns.substring(with: m.range(at: 1)))!)
            }),
            // Oct 6 / Mon, Oct 6（年なし）
            (monthName + #"\s+(\d{1,2})(?:st|nd|rd|th)?(?![\d:])"#, { m in
                (nil, monthNumber(ns.substring(with: m.range(at: 1))), Int(ns.substring(with: m.range(at: 2)))!)
            }),
            // 6 Oct / Sat 6th October（年なし）
            (#"(?<![\d:])(\d{1,2})(?:st|nd|rd|th)?\s+"# + monthName, { m in
                (nil, monthNumber(ns.substring(with: m.range(at: 2))), Int(ns.substring(with: m.range(at: 1)))!)
            })
        ]

        var found: [(range: NSRange, y: Int?, m: Int, d: Int)] = []
        for (pattern, extract) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                // 先に拾った長い形（年つき）と重なるものは捨てる
                guard !found.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }),
                      let value = extract(match), (1...12).contains(value.m), (1...31).contains(value.d) else { continue }
                found.append((match.range, value.y, value.m, value.d))
            }
        }
        found.sort { $0.range.location < $1.range.location }

        let times = timeMatches(in: text)

        return found.map { date in
            var components = DateComponents()
            var guessed = false
            if let year = date.y {
                components.year = year
            } else {
                components.year = inferredYear(month: date.m, day: date.d, referenceDate: referenceDate)
                guessed = true
            }
            components.month = date.m
            components.day = date.d

            // 日付のすぐ後ろ（40文字以内）の時刻を、その日の時刻とみなす。
            // ただし空行や「■」「【」の見出しをまたがない。別の欄の時刻を付けてしまうため
            let dateEnd = date.range.location + date.range.length
            if let time = times.first(where: { $0.position >= dateEnd && $0.position - dateEnd <= 40 }),
               !{ () -> Bool in
                   let between = ns.substring(with: NSRange(location: dateEnd, length: time.position - dateEnd))
                   return between.contains("\n\n") || between.contains("■") || between.contains("【")
               }() {
                components.hour = time.hour
                components.minute = time.minute
            }
            // 航空券の控えは「05MAR2025 WED 0730」のように、時刻も区切りなしの4桁で書く
            if components.hour == nil, date.range.length == 9,
               ns.substring(with: date.range).allSatisfy({ $0.isLetter || $0.isNumber }) {
                let lineEnd = NSMaxRange(ns.lineRange(for: date.range))
                let rest = ns.substring(with: NSRange(location: dateEnd, length: min(20, lineEnd - dateEnd)))
                if let found = rest.range(of: #"(?<![\d:])([01]\d|2[0-3])[0-5]\d(?![\d:])"#, options: .regularExpression) {
                    components.hour = Int(rest[found].prefix(2))
                    components.minute = Int(rest[found].suffix(2))
                }
            }
            return DateTimeEvent(position: date.range.location, components: components, guessedYear: guessed,
                                 isAdministrative: isAdministrative(date.range, in: ns))
        }
    }

    struct TimeMatch {
        let position: Int
        let hour: Int
        let minute: Int
    }

    static func timeMatches(in text: String) -> [TimeMatch] {
        let ns = text as NSString
        var result: [TimeMatch] = []
        // 「時半」は「時」より先に探す（同じ場所は先に拾ったほうを使う）。
        // 最後の形は「6pm」「7 PM」のように、分の無い12時間制
        let patterns = [#"(?<!\d)(\d{1,2}):(\d{2})(?!\d)"#, #"(\d{1,2})時(\d{1,2})分"#, #"(\d{1,2})時半"#,
                        #"(\d{1,2})時(?!\d|間)"#, #"(?<![\d:])(\d{1,2})\s?(?=[ap]\.?m\.?(?![a-z]))"#,
                        // 韓国語の「3시 30분」「3시 반」「3시」。「3시간」は長さなので読まない（4.3）
                        #"(\d{1,2})시\s?(\d{1,2})분"#, #"(\d{1,2})시\s?반"#, #"(\d{1,2})시(?![\d간작])"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard !result.contains(where: { abs($0.position - match.range.location) < 3 }) else { continue }
                var hour = Int(ns.substring(with: match.range(at: 1))) ?? -1
                let minute = match.numberOfRanges > 2 && match.range(at: 2).location != NSNotFound
                    ? Int(ns.substring(with: match.range(at: 2))) ?? 0
                    : (pattern.contains("時半") || pattern.contains("반") ? 30 : 0)

                // 「午後6時」「3:00 PM」は12時間制。直さないと、夕方6時が朝6時になる
                if let meridiem = meridiem(around: match.range, in: ns) {
                    guard (0...12).contains(hour) else { continue }
                    if meridiem == .pm, hour < 12 { hour += 12 }
                    if meridiem == .am, hour == 12 { hour = 0 }
                }
                guard (0...23).contains(hour), (0...59).contains(minute) else { continue }
                result.append(TimeMatch(position: match.range.location, hour: hour, minute: minute))
            }
        }
        return result.sorted { $0.position < $1.position }
    }

    private enum Meridiem { case am, pm }

    /// 時刻の前の「午前」「午後」、または後ろの「AM」「PM」「a.m.」
    private static func meridiem(around range: NSRange, in ns: NSString) -> Meridiem? {
        let beforeLength = min(3, range.location)
        let before = ns.substring(with: NSRange(location: range.location - beforeLength, length: beforeLength))
            .trimmingCharacters(in: .whitespaces)
        if before.hasSuffix("午後") || before.hasSuffix("오후") || before.hasSuffix("저녁") { return .pm }
        if before.hasSuffix("午前") || before.hasSuffix("오전") { return .am }

        let end = range.location + range.length
        let after = ns.substring(with: NSRange(location: end, length: min(8, ns.length - end)))
        guard let found = after.range(of: #"^\s?([ap])\.?m\.?(?![a-z])"#,
                                      options: [.regularExpression, .caseInsensitive]) else { return nil }
        return after[found].lowercased().contains("p") ? .pm : .am
    }

    /// 英語の月の名前。「Mark」「Decor」のような別の単語の頭は月としない
    private static let monthName = #"(?<![A-Za-z])(Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|June?|July?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?(?![A-Za-z])"#

    private static let numericDatePattern = #"(?<![\d/.\-])(\d{1,2})[/.\-](\d{1,2})[/.\-](20\d{2})(?![\d/.\-])"#

    /// 「10/06/2026」が10月6日（アメリカ式）か6月10日（ヨーロッパ式）か。
    ///
    /// 13以上の数があればそれが日なので、そこで決まる。どの日付でも決まらないときは、
    /// 予約はこれからのことなので、今日に近い先の日付になるほうを選ぶ
    static func numericDatesAreMonthFirst(in text: String, referenceDate: Date) -> Bool {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: numericDatePattern) else { return true }
        let pairs = regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (Int(ns.substring(with: m.range(at: 1)))!, Int(ns.substring(with: m.range(at: 2)))!, Int(ns.substring(with: m.range(at: 3)))!)
        }
        if pairs.contains(where: { $0.0 > 12 }) { return false }
        if pairs.contains(where: { $0.1 > 12 }) { return true }
        guard let (first, second, year) = pairs.first else { return true }

        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(byAdding: .day, value: -30, to: referenceDate) ?? referenceDate
        func distance(month: Int, day: Int) -> TimeInterval {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return .infinity }
            return date < start ? .infinity : date.timeIntervalSince(start)
        }
        return distance(month: first, day: second) <= distance(month: second, day: first)
    }

    private static func monthNumber(_ name: String) -> Int {
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        return (months.firstIndex(of: String(name.prefix(3)).lowercased()) ?? 0) + 1
    }

    /// 年が書いていない日付の年。今日より30日以上前になるなら来年とみなす
    /// （予約確認メールは、これからの予約について送られてくるため）
    static func inferredYear(month: Int, day: Int, referenceDate: Date) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: referenceDate)
        guard let candidate = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              let threshold = calendar.date(byAdding: .day, value: -30, to: referenceDate) else { return year }
        return candidate < threshold ? year + 1 : year
    }

    // MARK: - 飛行機

    /// 国内線と、日本発着でよく使う航空会社のコード。どんな2文字でも拾うと、予約番号の一部などを誤って拾う
    private static let airlineCodes = ["NH", "JL", "MM", "GK", "BC", "6J", "7G", "HD", "NU", "IJ", "FW", "JH",
                                       "UA", "DL", "AA", "HA", "KE", "OZ", "LJ", "7C", "TW", "CI", "BR", "IT",
                                       "CX", "HX", "UO", "SQ", "TR", "TG", "VN", "PR", "5J", "QF", "AF", "LH",
                                       "BA", "AY", "KL", "EK", "QR", "AC", "ZG", "MU", "CA", "CZ",
                                       // 韓国・台湾・東南アジアへの旅行でよく使う会社（3.4）
                                       "BX", "ZE", "RS", "JX", "YP", "D7", "AK", "VJ", "3K", "Z2", "FD",
                                       // ヨーロッパ・中東・オセアニアの乗り継ぎでよく使う会社（3.8）
                                       "AZ", "IB", "LX", "OS", "SK", "TK", "EY", "ET", "NZ", "VA", "JQ", "AI", "GA", "MH"]

    /// 「ANA123」「SKY111」のように、各社の呼び名で書かれることもある。
    /// 値は、カタカナで書かれたときに便名として使う書き方
    private static let airlineNames = ["ANA": "ANA", "JAL": "JAL", "SKY": "SKY", "ADO": "ADO", "SNJ": "SNJ", "SFJ": "SFJ",
                                       "Peach": "MM", "AIRDO": "ADO", "ジェットスター": "GK", "スカイマーク": "SKY",
                                       "エアドゥ": "ADO", "ソラシドエア": "SNJ", "スターフライヤー": "SFJ",
                                       // 韓国語の社名（4.3）
                                       "대한항공": "KE", "아시아나항공": "OZ", "아시아나": "OZ", "제주항공": "7C",
                                       "진에어": "LJ", "티웨이항공": "TW", "티웨이": "TW", "에어부산": "BX",
                                       "이스타항공": "ZE", "에어서울": "RS", "에어프레미아": "YP"]

    /// 便名。**メールに書かれたとおりの書き方で返す**（空白だけ詰める）。
    ///
    /// 公式の2文字コードに直すと、スカイマークの「SKY111」が「BC111」になり、
    /// 空港の案内表示や搭乗券の書き方と食い違って探せなくなる
    static func flightNumbers(in text: String) -> [(position: Int, number: String)] {
        let ns = text as NSString
        let codes = (airlineCodes + airlineNames.keys)
            .sorted { $0.count > $1.count }   // 「AIRDO」を「ADO」より先に
            .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        // 数字の直後に英数字が続くものは便名ではない（予約番号「JL7X9K2P」の頭を JL7 と読まないように）。
        // 写真から読んだ文字では、数字の 0 が英字の O に化けることがある（「SKY025」→「SKYO25」）。
        // 番号の中の O・o は 0 として読む（数字が1つも無いものは便名とみなさない）
        // 社名と番号のあいだは空白1つまで。タブや改行は表の別の欄なので、つなげない。
        // 番号の直後が「:」なら時刻（Wallet の搭乗券の「SKY<タブ>09:20」を SKY09 と読んでいた。3.8）
        let pattern = #"(?<![A-Za-z0-9])("# + codes + #")[ \u3000]?([0-9Oo]{1,4})(?![A-Za-z0-9:])(?:\s?[便편])?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var result: [(Int, String)] = []
        var seen: Set<String> = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let prefix = ns.substring(with: match.range(at: 1))
            let raw = ns.substring(with: match.range(at: 2))
            guard raw.contains(where: \.isNumber) else { continue }
            // 予約番号のラベルのすぐ後ろの並びは便名ではない（予約番号「BC7788」をスカイマークの便にしていた。3.8）
            let lineStart = ns.lineRange(for: match.range).location
            let before = ns.substring(with: NSRange(location: lineStart, length: match.range.location - lineStart))
            if before.range(of: confirmationLabel + #"\s*[】\])）]?\s*[:：]?\s*$"#,
                            options: [.regularExpression, .caseInsensitive]) != nil { continue }
            let digits = raw.replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "o", with: "0")
            // 英字はそのまま、カタカナ・ハングルの社名だけ便名の書き方にする
            let code = prefix.allSatisfy(\.isASCII) ? prefix : (airlineNames[prefix] ?? prefix)
            // 同じ便が何度も書かれているメールは多い。最初の1回だけ使う
            // （「ANA 027」と「ANA27」は同じ便）
            let key = "\(code)\(Int(digits) ?? 0)"
            guard seen.insert(key).inserted else { continue }
            result.append((match.range.location, "\(code)\(digits)"))
        }

        // 「ソラシドエア（SNA）021便」のように、社名のあとのかっこにコードを書き、番号と「便」が続く書き方
        let parenPattern = #"[（(]([A-Z0-9]{2,3})[）)]\s?(\d{1,4})\s?便"#
        if let parenRegex = try? NSRegularExpression(pattern: parenPattern) {
            for match in parenRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let code = ns.substring(with: match.range(at: 1))
                let digits = ns.substring(with: match.range(at: 2))
                let key = "\(code)\(Int(digits) ?? 0)"
                guard seen.insert(key).inserted else { continue }
                result.append((match.range.location, "\(code)\(digits)"))
            }
            result.sort { $0.0 < $1.0 }
        }
        return result
    }

    /// よく使う空港。
    ///
    /// 同じ場所に複数の書き方が当たったときは、**いちばん長く当たったものを使う**（`airportMentions`）。
    /// 「台北松山空港」は「台北」（桃園）や「松山」（愛媛）にも当たるが、「台北松山」が勝つ。
    /// 愛媛の「松山空港」は、台北の行に入れない（以前は「松山空港」を台北松山として読んでいた）
    private static let airports: [(pattern: String, name: String)] = [
        // 日本の空港は韓国語の書き方（하네다 など）も読む（4.3）
        ("羽田|東京国際|HANEDA|HND|하네다", "羽田空港"), ("成田|NARITA|NRT|나리타", "成田空港"), ("伊丹|大阪国際|ITAMI|ITM|이타미", "伊丹空港"),
        ("関西国際|関空|関西|KANSAI|KIX|간사이", "関西空港"), ("神戸|KOBE|UKB|고베", "神戸空港"), ("中部|セントレア|NGO|주부|나고야", "中部空港"),
        ("新千歳|CHITOSE|CTS|신치토세|치토세", "新千歳空港"), ("福岡|FUKUOKA|FUK|후쿠오카", "福岡空港"), ("那覇|NAHA|OKA|(?<=[→⇒]\\s?)沖縄|沖縄(?=\\s?[→⇒])|나하|오키나와", "那覇空港"),
        ("鹿児島|KOJ|가고시마", "鹿児島空港"), ("仙台|SDJ|센다이", "仙台空港"), ("広島|HIJ|히로시마", "広島空港"),
        ("石垣|ISG|이시가키", "石垣空港"), ("宮古|MMY|미야코", "宮古空港"), ("長崎|NGS|나가사키", "長崎空港"), ("熊本|KMJ|구마모토", "熊本空港"),
        ("小松|KMQ|고마쓰", "小松空港"), ("松山|MYJ|마쓰야마", "松山空港"), ("高松|TAK|다카마쓰", "高松空港"), ("函館|HKD|하코다테", "函館空港"),
        ("ホノルル|ダニエル・K・イノウエ|HNL|호놀룰루", "ホノルル空港"),
        // 韓国（ハングルの書き方も）
        ("仁川|인천|ICN", "仁川空港"), ("金浦|김포|GMP", "金浦空港"), ("釜山|金海|김해|부산|PUS", "釜山空港"),
        ("済州|濟州|제주|CJU", "済州空港"), ("大邱|대구|TAE", "大邱空港"), ("清州|청주|CJJ", "清州空港"),
        // 台湾（繁体字の書き方も）。「台北」だけなら桃園
        ("台北桃園|臺北桃園|台湾桃園|桃園|台北|臺北|TPE|타오위안|타이베이", "台北桃園空港"), ("台北松山|臺北松山|TSA|타이베이 쑹산|쑹산", "台北松山空港"),
        ("高雄|KHH|가오슝", "高雄空港"), ("台中|臺中|RMQ|타이중", "台中空港"),
        ("香港|HKG|홍콩", "香港空港"), ("上海浦東|浦東|PVG|푸둥", "上海浦東空港"), ("北京首都|PEK|베이징", "北京空港"),
        ("シンガポール|チャンギ|SIN|싱가포르|창이", "シンガポール空港"), ("バンコク|スワンナプーム|BKK|방콕|수완나품", "バンコク空港"),
        ("マニラ|MNL|마닐라", "マニラ空港"), ("セブ島|セブ空港|マクタン|CEB|막탄|세부(?=\\s?(?:공항|[(（→]))", "セブ空港"), ("ダナン|DAD|다낭", "ダナン空港"),
        ("ハノイ|ノイバイ|HAN|하노이|노이바이", "ハノイ空港"), ("ホーチミン|タンソンニャット|SGN|호찌민|호치민|떤선녓", "ホーチミン空港"),
        ("パリ|シャルル|CDG|샤를 드골", "パリ空港"), ("ロンドン|ヒースロー|LHR|런던|히스로", "ロンドン空港"),
        ("ロサンゼルス|LAX|로스앤젤레스", "ロサンゼルス空港"), ("サンフランシスコ|SFO|샌프란시스코", "サンフランシスコ空港"),
        ("ニューヨーク|JFK|뉴욕", "ニューヨーク空港"), ("グアム|GUM|괌", "グアム空港")
    ]

    static func airportMentions(in text: String) -> [(position: Int, name: String)] {
        let ns = text as NSString
        var found: [(range: NSRange, name: String)] = []
        for airport in airports {
            let pattern = #"(?<![A-Za-z])(?:"# + airport.pattern + #")(?![A-Za-z])"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                found.append((match.range, airport.name))
            }
        }
        // 重なって当たったものは、長いほうだけ残す（「台北松山」が「台北」「松山」に勝つ）
        var claimed: [NSRange] = []
        var result: [(Int, String)] = []
        for hit in found.sorted(by: { $0.range.length > $1.range.length }) {
            guard !claimed.contains(where: { NSIntersectionRange($0, hit.range).length > 0 }) else { continue }
            claimed.append(hit.range)
            result.append((hit.range.location, hit.name))
        }
        // 表に無い空港も、「Frankfurt (FRA)」のように都市名とかっこの3文字コードで書かれていれば読む（3.8。乗り継ぎ便）
        let generic = #"([A-Z][A-Za-z'.-]+(?: [A-Z][A-Za-z'.-]+){0,2})\s?\(([A-Z]{3})\)"#
        if let regex = try? NSRegularExpression(pattern: generic) {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard !claimed.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { continue }
                let city = ns.substring(with: match.range(at: 1))
                let code = ns.substring(with: match.range(at: 2))
                claimed.append(match.range)
                result.append((match.range.location, "\(city) (\(code))"))
            }
        }
        return result.sorted { $0.0 < $1.0 }
    }

    /// 便ごとに1件。
    ///
    /// 便の範囲は「便名のある行の頭から、次の便名のある行の頭まで」。
    /// 「往路 2026年10月6日 JL915 羽田 08:00 → 那覇 10:45」のように、日付が便名より前に
    /// 同じ行で書かれることもあるため、行の頭から見る。範囲に日付が無ければ、すぐ前の日付を使う
    /// （日付の行の次に便名の行が来る書き方）。範囲の中の時刻の1つ目を出発、2つ目を到着とみなす
    private static func flightDrafts(in text: String, events: [DateTimeEvent]) -> [ReservationDraft] {
        let ns = text as NSString
        let flights = flightNumbers(in: text)
        let airports = airportMentions(in: text)
        let allTimes = timeMatches(in: text)

        // 便の範囲の始まり。便名の行の頭から。ただし、すぐ前の行が便名の無い日付の行
        // （「【復路】2026年12月4日(金)」）なら、その行から（3.8。帰りの日付を行きの便に使っていた）
        let flightLineStarts = flights.map { ns.lineRange(for: NSRange(location: $0.position, length: 0)).location }
        let blockStarts: [Int] = flights.indices.map { index in
            let lineStart = flightLineStarts[index]
            guard lineStart > 0 else { return lineStart }
            let previous = ns.lineRange(for: NSRange(location: lineStart - 1, length: 0))
            let previousLimit = index > 0 ? flightLineStarts[index - 1] : -1
            guard previous.location > previousLimit,
                  events.contains(where: { NSLocationInRange($0.position, previous) }),
                  !flights.contains(where: { NSLocationInRange($0.position, previous) }) else { return lineStart }
            return previous.location
        }

        return flights.enumerated().map { index, flight in
            let single = flights.count == 1
            let from = blockStarts[index]
            let limit = index + 1 < flights.count ? blockStarts[index + 1] : Int.max
            let previousLimit = index > 0 ? blockStarts[index - 1] : -1

            let myEvents = events.filter { $0.position >= from && $0.position < limit }
            let dateEvent = myEvents.first
                ?? events.last { $0.position < from && $0.position >= previousLimit }
            var times = allTimes.filter { $0.position >= from && $0.position < limit }
            // 便が1つだけで、便名が日時より後ろに書いてある文面（「ご出発日… 出発 09:00 … ご利用便：ADO 12便」）では、
            // 日付から後ろの時刻を使う（3.8）
            if single, times.isEmpty, let dateEvent, dateEvent.position < from {
                times = allTimes.filter { $0.position >= dateEvent.position }
            }

            var draft = ReservationDraft(kind: .flight)
            draft.transportNumber = flight.number

            if var start = dateEvent?.components {
                // 日付の近くに時刻が無い書き方（日付の行と時刻の行が離れている）なら、範囲の時刻を使う。
                // 日付に付いた時刻が範囲の中に無ければ（次の便の行の時刻を拾った）、範囲の時刻にする（3.8）
                let inRange = start.hour.map { hour in
                    times.contains { $0.hour == hour && $0.minute == (start.minute ?? 0) } } ?? false
                if !inRange, let first = times.first {
                    start.hour = first.hour
                    start.minute = first.minute
                } else if !inRange, start.hour != nil, !single {
                    start.hour = nil
                    start.minute = nil
                }
                draft.start = start
                draft.guessedYear = dateEvent?.guessedYear ?? false

                let laterEvents = myEvents.dropFirst().filter { $0.components.hour != nil }
                if let arrivalEvent = laterEvents.first, myEvents.first.map({ $0.position }) == dateEvent?.position {
                    draft.arrival = arrivalEvent.components
                } else if let startHour = start.hour, let startMinute = start.minute,
                          let next = times.first(where: { $0.hour != startHour || $0.minute != startMinute }),
                          times.firstIndex(where: { $0.hour == startHour && $0.minute == startMinute }).map({ times.firstIndex(where: { $0.hour == next.hour && $0.minute == next.minute })! > $0 }) ?? true {
                    // 到着の日付が書いていないときは、出発と同じ日の時刻とみなす。
                    // 到着の時刻が出発より早いなら日をまたいでいるが、何日後かは書いていないので空けておく（3.8）
                    if next.hour * 60 + next.minute > startHour * 60 + startMinute {
                        var arrival = start
                        arrival.hour = next.hour
                        arrival.minute = next.minute
                        draft.arrival = arrival
                    }
                }
            }

            // 空港はその便の範囲のものだけ。便が1つのときだけ本文全体から探す（3.8。別の便の空港を使っていた）
            let inRange = airports.filter { $0.position >= from && $0.position < limit }
            let pool = inRange.isEmpty && single ? airports : inRange
            // 1行に2つの空港が並んでいれば、その行の左から順を出発・到着にする（3.8）。
            // 搭乗券は「KOBE  HANEDA」「神戸  羽田」のように左右に並ぶ。写真によって片方の行だけ
            // 読み取れると、出てきた順では「羽田、神戸」と逆になることがあった
            let places = airportPairOnOneLine(pool, in: ns) ?? uniqueNames(pool)
            draft.departurePlace = places.first
            draft.arrivalPlace = places.dropFirst().first
            return draft
        }
    }

    /// 同じ行に2つの違う空港が書いてある最初の行の、左から順の2つ
    private static func airportPairOnOneLine(_ mentions: [(position: Int, name: String)], in ns: NSString) -> [String]? {
        var byLine: [Int: [(position: Int, name: String)]] = [:]
        for mention in mentions {
            byLine[ns.lineRange(for: NSRange(location: mention.position, length: 0)).location, default: []].append(mention)
        }
        for line in byLine.keys.sorted() {
            let names = uniqueNames(byLine[line]!.sorted { $0.position < $1.position })
            if names.count >= 2 { return Array(names.prefix(2)) }
        }
        return nil
    }

    // MARK: - 座席（3.8）

    /// 座席の見出し
    private static let seatLabel = #"(?:座席番号|座席|お座席|席番号|seat(?:\s?(?:no\.?|number))?)"#
    /// 座席の値（「23A」「12-K」）
    private static let seatValue = #"\d{1,3}\s?-?\s?[A-Ka-k]"#

    /// 「26h,26 G」→「26H, 26G」
    private static func seatList(_ raw: String) -> String {
        raw.components(separatedBy: CharacterSet(charactersIn: ",、・/"))
            .map { $0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "").uppercased() }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// 座席を、出てくる順に。
    /// - 「座席：23A」「Seat 12K」のように見出しの後ろ
    /// - 「5号車6番E席」（新幹線）はそのまま
    /// - Wallet の搭乗券のように、見出しの行（「搭乗者名  座席」）の次の行の同じ列（右端なら右端）
    static func seats(in text: String) -> [String] {
        var found: [(position: Int, seat: String)] = []
        let ns = text as NSString
        func add(_ position: Int, _ raw: String) {
            let seat = seatList(raw)
            guard !found.contains(where: { $0.position == position }) else { return }
            found.append((position, seat))
        }

        // 新幹線の「5号車6番E席」
        if let regex = try? NSRegularExpression(pattern: #"(\d{1,2})\s?号車\s?(\d{1,2})\s?番\s?([A-Ea-e])\s?席"#) {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let car = ns.substring(with: match.range(at: 1))
                let row = ns.substring(with: match.range(at: 2))
                let letter = ns.substring(with: match.range(at: 3)).uppercased()
                // 「5号車6番E席」は書かれたとおりに残す（車内の表示と同じ書き方のほうが探しやすい）
                found.append((match.range.location, "\(car)号車\(row)番\(letter)席"))
            }
        }

        // 見出しの後ろ（同じ行）。2人分なら「26H,26G」のように並ぶので、まとめて「26H, 26G」にする
        let inline = seatLabel + #"\s*[】\])）]?\s*[:：]?\s*("# + seatValue + #"(?:\s*[,、・/]\s*"# + seatValue + #")*)(?![A-Za-z0-9])"#
        if let regex = try? NSRegularExpression(pattern: inline, options: [.caseInsensitive]) {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                add(match.range(at: 1).location, seatList(ns.substring(with: match.range(at: 1))))
            }
        }

        // 見出しだけの行の下（ANA の「□ 座席番号」の下に、名前の行と「[1]38J」）。4行先まで見る
        let headingOnly = try? NSRegularExpression(pattern: #"^[□■【\[・\s]*"# + seatLabel + #"\s*[】\]]?\s*[:：]?$"#,
                                                   options: [.caseInsensitive])
        let passengerSeat = try? NSRegularExpression(pattern: #"^(?:\[\d{1,2}\]\s*)?("# + seatValue + #")$"#)
        var lineOffset = 0
        let allLines = text.components(separatedBy: "\n")
        for (index, line) in allLines.enumerated() {
            defer { lineOffset += (line as NSString).length + 1 }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard headingOnly?.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil
            else { continue }
            var seatsBelow: [String] = []
            var position = lineOffset + (line as NSString).length + 1
            for next in allLines.dropFirst(index + 1).prefix(4) {
                let cell = next.trimmingCharacters(in: .whitespaces)
                if let match = passengerSeat?.firstMatch(in: cell, range: NSRange(location: 0, length: (cell as NSString).length)) {
                    seatsBelow.append((cell as NSString).substring(with: match.range(at: 1)))
                } else if !seatsBelow.isEmpty {
                    break
                }
                if seatsBelow.isEmpty { position += (next as NSString).length + 1 }
            }
            if !seatsBelow.isEmpty { add(position, seatList(seatsBelow.joined(separator: ","))) }
        }

        // 表の形（見出しの行の次の行）
        let lines = text.components(separatedBy: "\n")
        var offset = 0
        let onlyLabel = try? NSRegularExpression(pattern: "^" + seatLabel + "$", options: [.caseInsensitive])
        let onlyValue = try? NSRegularExpression(pattern: "^" + seatValue + "$")
        for (index, line) in lines.enumerated() {
            defer { offset += (line as NSString).length + 1 }
            guard index + 1 < lines.count else { continue }
            let cells = line.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let column = cells.firstIndex(where: { cell in
                onlyLabel?.firstMatch(in: cell, range: NSRange(location: 0, length: (cell as NSString).length)) != nil
            }) else { continue }
            let next = lines[index + 1].components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            let value: String?
            if next.count == cells.count {
                value = next[column]
            } else if column == cells.count - 1 {
                value = next.last
            } else {
                value = nil
            }
            guard let value, onlyValue?.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) != nil
            else { continue }
            add(offset + (line as NSString).length + 1, value)
        }
        return found.sorted { $0.position < $1.position }.map(\.seat)
    }

    // MARK: - 新幹線

    private static let trainNamePattern = #"(のぞみ|ひかり|こだま|はやぶさ|はやて|やまびこ|なすの|つばさ|こまち|かがやき|はくたか|あさま|とき|たにがわ|みずほ|さくら|つばめ|リレーかもめ|かもめ|ひたち|ときわ|あずさ|かいじ|サフィール踊り子|踊り子|成田エクスプレス|サンダーバード|しらさぎ|ひだ|しなの|南紀|くろしお|はるか|こうのとり|きのさき|やくも|しおかぜ|いしづち|南風|うずしお|ソニック|にちりん|きりしま|ゆふいんの森|ゆふ|かささぎ|みどり|ハウステンボス|スーパーはくと|北斗|すずらん|カムイ|ライラック|おおぞら|とかち|宗谷|いなほ|つがる)\s?(\d{1,3})\s?号"#

    static func trainNames(in text: String) -> [String] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: trainNamePattern) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    /// 「名古屋(21:39)→のぞみ89号→新大阪(22:27)」（スマートEX など）。
    /// 駅・時刻・列車がそろった強い形なので、先にこれで読む
    private static let trainSegmentPattern = #"([\p{Han}\p{Katakana}ー]{1,10})\s*[(（](\d{1,2}):(\d{2})[)）]\s*(?:→|->|⇒)\s*"# + trainNamePattern + #"\s*(?:→|->|⇒)\s*([\p{Han}\p{Katakana}ー]{1,10})\s*[(（](\d{1,2}):(\d{2})[)）]"#

    private static func segmentTrainDrafts(in text: String, events: [DateTimeEvent]) -> [ReservationDraft] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: trainSegmentPattern) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            func group(_ index: Int) -> String { ns.substring(with: match.range(at: index)) }
            // 乗車日は、この行より前に出てくる日付のうち一番近いもの
            guard let dateEvent = events.last(where: { $0.position < match.range.location }) ?? events.first else { return nil }

            var draft = ReservationDraft(kind: .train)
            draft.transportNumber = "\(group(4))\(group(5))号"
            draft.departurePlace = placeName(group(1))
            draft.arrivalPlace = placeName(group(6))
            var start = dateEvent.components
            start.hour = Int(group(2))
            start.minute = Int(group(3))
            var arrival = dateEvent.components
            arrival.hour = Int(group(7))
            arrival.minute = Int(group(8))
            draft.start = start
            draft.arrival = arrival
            draft.guessedYear = dateEvent.guessedYear
            return draft
        }
    }

    private static func trainDrafts(in text: String, events: [DateTimeEvent]) -> [ReservationDraft] {
        let segments = segmentTrainDrafts(in: text, events: events)
        if !segments.isEmpty { return segments }

        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: trainNamePattern) else { return [] }
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var drafts: [ReservationDraft] = []

        for (index, match) in matches.enumerated() {
            let name = "\(ns.substring(with: match.range(at: 1)))\(ns.substring(with: match.range(at: 2)))号"
            guard seen.insert(name).inserted else { continue }
            let limit = index + 1 < matches.count ? matches[index + 1].range.location : Int.max

            var draft = ReservationDraft(kind: .train)
            draft.transportNumber = name
            let before = events.filter { $0.position < match.range.location }.last
            let after = events.first { $0.position >= match.range.location && $0.position < limit }
            if var start = (after ?? before)?.components {
                let times = timeMatches(in: text).filter { $0.position >= match.range.location && $0.position < limit }
                if let first = times.first {
                    start.hour = first.hour
                    start.minute = first.minute
                }
                draft.start = start
                draft.guessedYear = (after ?? before)?.guessedYear ?? false
                if times.count >= 2 {
                    var arrival = start
                    arrival.hour = times[1].hour
                    arrival.minute = times[1].minute
                    draft.arrival = arrival
                }
            }
            // 「東京 → 新大阪」
            if let route = firstRoute(in: text, from: match.range.location) {
                draft.departurePlace = route.from
                draft.arrivalPlace = route.to
            }
            drafts.append(draft)
        }
        return drafts
    }

    private static func firstRoute(in text: String, from position: Int) -> (from: String, to: String)? {
        let ns = text as NSString
        // 「新宿バスタ 23:10 発 → 大阪梅田 7:20 着」のように、名前と矢印の間に時刻や「発」が入る書き方も（3.8）
        let departure = #"([\p{Han}\p{Katakana}ー][\p{Han}\p{Katakana}\p{Hiragana}ー]{0,11}?(?:駅|港|バスタ)?)"#
        // 「東京(10:03)→新大阪(12:57)」のように、時刻がかっこに入る書き方も
        let between = #"\s*(?:[(（]?\d{1,2}:\d{2}[)）]?\s*)?(?:発\s*)?(?:→|->|⇒|～|〜|-)\s*"#
        // 到着地は、ひらがなを含めない（「新大阪から」の「から」まで取らない）。後ろの「着」は含めない
        let arrival = #"([\p{Han}\p{Katakana}ー]{1,12}(?<!着))"#
        let pattern = departure + between + arrival
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let match = matches.first(where: { $0.range.location >= position }) ?? matches.first else { return nil }
        let from = placeName(ns.substring(with: match.range(at: 1)))
        let to = placeName(ns.substring(with: match.range(at: 2)))
        guard !from.isEmpty, !to.isEmpty else { return nil }
        return (from, to)
    }

    /// 駅などの名前から、前に付いた列車の号数（「のぞみ21号東京」の「号」）と、後ろの「発」「着」を外す（3.8）
    static func placeName(_ raw: String) -> String {
        var name = raw
        if let index = name.lastIndex(of: "号") { name = String(name[name.index(after: index)...]) }
        while let last = name.last, "発着".contains(last) { name.removeLast() }
        return name.trimmingCharacters(in: .whitespaces)
    }

    /// 便名・列車名が読めなかった乗り物の予約（3.8）。日付・時刻・発着地だけで下書きを作る。
    /// 便名は編集画面で入れてもらう
    private static func routeDraftWithoutNumber(kind: Reservation.Kind, in text: String,
                                                events: [DateTimeEvent]) -> ReservationDraft {
        var draft = ReservationDraft(kind: kind)
        let dateWords = ["出発日", "搭乗日", "乗車日", "乗船日", "出航日", "ご利用日", "利用日", "出発", "出航", "date"]
        let dateEvent = event(after: dateWords, in: text, events: events) ?? events.first
        if var start = dateEvent?.components {
            let times = timeMatches(in: text).filter { $0.position >= (dateEvent?.position ?? 0) }
            if start.hour == nil, let first = times.first {
                start.hour = first.hour
                start.minute = first.minute
            }
            draft.start = start
            draft.guessedYear = dateEvent?.guessedYear ?? false
            // 出発の時刻の次の時刻を、同じ日の到着とみなす（日付をまたぐ便は編集画面で直してもらう）
            if let startHour = start.hour, let startMinute = start.minute,
               let next = times.first(where: { $0.hour * 60 + $0.minute > startHour * 60 + startMinute }) {
                var arrival = start
                arrival.hour = next.hour
                arrival.minute = next.minute
                draft.arrival = arrival
            }
        }
        if kind == .flight {
            let places = uniqueNames(airportMentions(in: text))
            draft.departurePlace = places.first
            draft.arrivalPlace = places.dropFirst().first
        } else if let route = firstRoute(in: text, from: 0) {
            draft.departurePlace = route.from
            draft.arrivalPlace = route.to
        }
        return draft
    }

    // MARK: - 宿・レンタカー（始まりと終わり）

    private static func periodDraft(kind: Reservation.Kind,
                                    in text: String,
                                    events: [DateTimeEvent],
                                    startWords: [String],
                                    endWords: [String]) -> ReservationDraft {
        var draft = ReservationDraft(kind: kind)
        draft.title = propertyName(in: text, kind: kind) ?? ""

        var endEvent = event(after: endWords, in: text, events: events)
        var startEvent = event(after: startWords, in: text, events: events)
        if startEvent?.position == endEvent?.position { startEvent = nil }

        // チェックアウトしか書いていない宿（Booking.com など）は、泊数から逆算する
        if startEvent == nil, kind == .hotel,
           let end = endEvent?.components, let nights = nights(in: text),
           let start = Self.shift(end, days: -nights) {
            draft.start = start
            draft.guessedYear = endEvent?.guessedYear ?? false
            if let time = time(after: startWords, in: text) {
                draft.start?.hour = time.hour
                draft.start?.minute = time.minute
            }
            var endComponents = end
            if endComponents.hour == nil, let time = time(after: endWords, in: text) {
                endComponents.hour = time.hour
                endComponents.minute = time.minute
            }
            draft.end = endComponents
            return draft
        }
        if startEvent == nil {
            startEvent = events.first { $0.position != endEvent?.position }
        }

        if var start = startEvent?.components {
            // 「チェックイン 15:00」のように、日付と時刻が別の行にあることが多い
            if start.hour == nil, let time = time(after: startWords, in: text) {
                start.hour = time.hour
                start.minute = time.minute
            }
            draft.start = start
            draft.guessedYear = startEvent?.guessedYear ?? false
        }

        // 「2026年12月5日～2026年12月6日」のように、期間で書かれていれば後ろの日付が終わり
        if endEvent == nil, let start = startEvent,
           let next = events.first(where: { $0.position > start.position }) {
            let ns = text as NSString
            let between = ns.substring(with: NSRange(location: start.position, length: next.position - start.position))
            if between.count <= 30, between.contains(where: { "～〜~".contains($0) }) {
                endEvent = next
            }
        }

        if var end = endEvent?.components {
            if end.hour == nil, let time = time(after: endWords, in: text) {
                end.hour = time.hour
                end.minute = time.minute
            }
            draft.end = end
        } else if kind == .hotel, let start = draft.start, let nights = nights(in: text) {
            // 「2泊」とだけ書いてあるなら、チェックインから数える
            if var end = Self.shift(start, days: nights) {
                if let time = time(after: endWords, in: text) {
                    end.hour = time.hour
                    end.minute = time.minute
                }
                draft.end = end
            }
        }
        return draft
    }

    /// 言葉のすぐ後ろ（80文字以内）に出てくる日付
    private static func event(after words: [String], in text: String, events: [DateTimeEvent]) -> DateTimeEvent? {
        for word in words {
            let lower = text.lowercased()
            guard let range = lower.range(of: word.lowercased()) else { continue }
            let position = lower.distance(from: lower.startIndex, to: range.lowerBound)
            if let event = events.first(where: { $0.position >= position && $0.position - position <= 80 }) {
                return event
            }
        }
        return nil
    }

    /// 言葉のすぐ後ろ（30文字以内）に出てくる時刻
    private static func time(after words: [String], in text: String) -> TimeMatch? {
        let times = timeMatches(in: text)
        for word in words {
            let lower = text.lowercased()
            var searchStart = lower.startIndex
            while let range = lower.range(of: word.lowercased(), range: searchStart..<lower.endIndex) {
                let position = lower.distance(from: lower.startIndex, to: range.upperBound)
                if let time = times.first(where: { $0.position >= position && $0.position - position <= 30 }) {
                    return time
                }
                searchStart = range.upperBound
            }
        }
        return nil
    }

    /// 日付を何日かずらす（時刻は落とす）
    static func shift(_ components: DateComponents, days: Int) -> DateComponents? {
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: DateComponents(year: components.year, month: components.month, day: components.day)),
              let shifted = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
        return calendar.dateComponents([.year, .month, .day], from: shifted)
    }

    /// レストラン・体験・チケットなど、日時が1つの予約。
    ///
    /// メールの冒頭の送信日時（「［2026/03/13 22:50:55］」）を取り違えないよう、
    /// 「ご来店日時」「予約日」などのラベルの後ろの日付を優先する
    private static func singleDateDraft(kind: Reservation.Kind, in text: String, events: [DateTimeEvent]) -> ReservationDraft {
        var draft = ReservationDraft(kind: kind)
        draft.title = propertyName(in: text, kind: kind) ?? ""

        let dateWords = ["ご来店日時", "来店日時", "予約日時", "ご利用日時", "利用日", "予約日", "受取り日", "受取日",
                         "受け取り日", "イベント開催日", "開催日", "公演日", "入園日", "来場日", "日時", "日程",
                         // 韓国語（4.3）
                         "방문 일시", "방문일시", "이용 일시", "이용일시", "예약 일시", "예약일시", "방문일", "이용일",
                         "관람일", "공연일", "체험일", "일시", "날짜",
                         "reservation date", "date of event", "date of visit", "visit date", "event date", "date & time", "date and time",
                         "when:", "date:"]
        // 「時間」だけでは探さない。「受付時間 10:00AM」のような営業時間まで拾うため
        let timeWords = ["入店目安時間", "入場時間", "入店時間", "開始時間", "開始時刻", "予約時間", "受取り時間",
                         "受取時間", "受け取り時間", "来店時間", "集合時間", "開演",
                         "입장 시간", "입장시간", "시작 시간", "시작시간", "예약 시간", "예약시간", "방문 시간", "방문시간",
                         "집합 시간", "집합시간",
                         "start time", "reservation time", "arrival time", "entry time", "time slot", "meeting time", "time:"]
        let dateEvent = event(after: dateWords, in: text, events: events) ?? events.first
        if draft.title.isEmpty, let dateEvent {
            draft.title = nameLine(afterDateAt: dateEvent.position, in: text) ?? ""
        }
        if var start = dateEvent?.components {
            // 時刻のラベルがあれば、日付の近くの時刻より優先する
            // （「開催日 6月5日 [開店時間]11:00」より「入店目安時間 12:00」が自分の時刻）
            if let time = time(after: timeWords, in: text) {
                start.hour = time.hour
                start.minute = time.minute
            }
            draft.start = start
            draft.guessedYear = dateEvent?.guessedYear ?? false
        }
        return draft
    }

    /// 日付だけの行のすぐ下にある、名前らしい短い行（「2025年10月3日 (金)」の下の「東京ディズニーランド」）。
    /// ラベルの無い文面で、施設の名前を拾うため。数字や句読点のある行は説明や値段なので使わない
    private static func nameLine(afterDateAt position: Int, in text: String) -> String? {
        let ns = text as NSString
        let lineRange = ns.lineRange(for: NSRange(location: position, length: 0))
        let line = ns.substring(with: lineRange)
        let dateOnly = #"^\s*(?:(?:20\d{2}\s*年\s*)?\d{1,2}\s*月\s*\d{1,2}\s*日\s*(?:[(（]\s*[月火水木金土日祝・]+\s*[)）])?|(?:20\d{2}\s*년\s*)?\d{1,2}\s*월\s*\d{1,2}\s*일\s*(?:[(（]\s*[월화수목금토일]+\s*[)）])?)\s*$"#
        guard line.range(of: dateOnly, options: .regularExpression) != nil, NSMaxRange(lineRange) < ns.length else { return nil }

        let next = ns.substring(with: ns.lineRange(for: NSRange(location: NSMaxRange(lineRange), length: 0)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // 「京」「万」も `isNumber` では数になるので、半角の数字だけを見る（「東京…」を弾かないように）
        guard (2...25).contains(next.count), !next.contains(where: { $0.isASCII && $0.isNumber }),
              !next.contains(where: { ":：。、,¥￥\t".contains($0) }),
              !next.hasSuffix("様"), !next.hasSuffix("님") else { return nil }
        return next
    }

    private static func nights(in text: String) -> Int? {
        let ns = text as NSString
        // 「2泊」「2 nights」。「1 night」は単数
        guard let regex = try? NSRegularExpression(pattern: #"(\d{1,2})\s?(?:泊|박|nights?(?![a-z]))"#, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Int(ns.substring(with: match.range(at: 1)))
    }

    /// 宿やレンタカー店の名前。ラベルの付いた行を優先し、無ければ名前らしい行を探す
    private static func propertyName(in text: String, kind: Reservation.Kind) -> String? {
        let labels: [String]
        switch kind {
        case .hotel:
            labels = ["宿泊施設名", "宿泊施設", "施設名", "ホテル名", "宿名", "宿泊先", "施設", "ホテル", "property name", "property", "hotel name", "hotel", "accommodation",
                      "숙소명", "숙소 이름", "호텔명", "숙박 시설", "숙박시설", "숙소", "호텔"]
        case .rentalCar:
            labels = ["貸出店舗", "貸渡店舗", "出発店舗", "出発場所名", "店舗名", "営業所", "pick-up location", "pickup location", "pick up location",
                      "대여 지점", "대여지점", "인수 지점", "인수 장소", "대여 장소", "지점명", "영업소"]
        case .parking:
            labels = ["駐車場名", "駐車場", "利用駐車場", "パーキング名", "施設名", "주차장명", "주차장 이름", "주차장"]
        default:
            labels = ["レストラン名", "店舗名", "店舗", "店名", "施設名", "会場", "イベント名", "公演名", "restaurant name", "venue", "event name",
                      "레스토랑명", "매장명", "식당명", "업체명", "상품명", "공연명", "시설명", "장소"]
        }
        // 韓国語の「숙소」「호텔」「장소」も「숙소 정보」「호텔 이용 안내」のような見出しになるので、「:」が続くときだけ（4.3）
        let colonOnly: Set<String> = ["hotel", "accommodation", "숙소", "호텔", "주차장", "장소"]
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }

        for (index, line) in lines.enumerated() {
            // 行の頭（「【」「■」などの飾りは除く）がラベルで始まるものだけ見る
            let head = line.trimmingCharacters(in: CharacterSet(charactersIn: "【■●◆・[-−― "))
            // ラベルの直後が区切りのときだけラベルとみなす。
            // 「宿泊施設のポリシーや…」を「宿泊施設」のラベルと取り違えないように
            guard let label = labels.first(where: { label in
                      guard head.lowercased().hasPrefix(label.lowercased()) else { return false }
                      let rest = head.dropFirst(label.count)
                      // 「Hotel」「Accommodation」は文の頭にもなる（「Hotel policies apply…」）ので、「:」が続くときだけ
                      if colonOnly.contains(label) { return rest.first.map { ":：".contains($0) } == true }
                      return rest.isEmpty || rest.first.map { ":：】] \t".contains($0) } == true
                  }),
                  let range = head.range(of: label, options: .caseInsensitive) else { continue }
            var value = String(head[range.upperBound...])
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: " :：】]"))
            if value.isEmpty, index + 1 < lines.count {
                value = lines[index + 1]
            }
            // 「Bella Dining Cafe(TEL:050-…)」のような電話番号の添え書きは外す
            if let paren = value.range(of: #"[(（]\s*(TEL|tel|電話)"#, options: .regularExpression) {
                value = String(value[..<paren.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            // 写真から読むと、宿の名前の〈〉が＜＞に化ける（「アパホテル〈六本木SIX〉」。3.8）
            if kind == .hotel {
                value = value.replacingOccurrences(of: "<", with: "〈").replacingOccurrences(of: ">", with: "〉")
            }
            if !value.isEmpty { return String(value.prefix(40)) }
        }

        if kind == .hotel {
            // 「フレックステイイン新浦安 へのチェックインは11月1日(日)」（Booking.com）。
            // 名前に「ホテル」などの言葉が入っていない宿も、この書き方なら読める（3.8）
            if let match = text.firstMatch(of: /(?m)^[^\S\n]*(?:\[[^\]\n]*\][^\S\n]*)?([^\n\[\]]{2,40}?)[^\S\n]?へのチェックインは/) {
                let name = String(match.1).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { return name }
            }
            // 「イン」は「ツインルーム」にも入っているので手がかりにしない。部屋やプランの行も除く
            let keywords = ["ホテル", "旅館", "リゾート", "ゲストハウス", "hotel", "resort", "hostel",
                            "호텔", "료칸", "리조트", "게스트하우스", "호스텔", "펜션"]
            let excluded = ["予約", "楽天", "じゃらん", "ルーム", "部屋", "プラン", "㎡", "マイル", "キャンペーン",
                            "예약", "객실", "룸", "플랜", "야놀자", "여기어때", "아고다", "마일리지", "쿠폰", "정책", "안내"]
            // 「■ホテル」のような見出しの行は名前にしない
            let headings: [Character] = ["■", "【", "[", "●", "◆"]
            return lines.first { line in
                line.count <= 40 && keywords.contains { line.lowercased().contains($0) }
                    && !excluded.contains { line.contains($0) }
                    && !(line.first.map(headings.contains) ?? false)
            }
        }
        return nil
    }

    private static func uniqueNames(_ mentions: [(position: Int, name: String)]) -> [String] {
        var seen = Set<String>()
        return mentions.map(\.name).filter { seen.insert($0).inserted }
    }
}
