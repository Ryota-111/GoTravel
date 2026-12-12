import Foundation

// MARK: - 下書きを予約にする

/// 下書きから作った予約と、編集画面で確かめてほしいこと
struct ImportedReservation: Identifiable, Equatable {
    var reservation: Reservation
    /// 「年を補った」「時刻が書いていなかった」など。編集画面の上に出す
    var notes: [String]

    var id: String { reservation.id }
}

extension ReservationDraft {

    /// 予約確認メールには時間帯が書かれていないので、ここで決める。
    ///
    /// - 空港が分かれば、その空港の時計（パリの空港ならパリ時間）
    /// - 新幹線・電車と国内の空港は日本時間
    /// - それ以外（宿・レストランなど）は、目的地が海外なら現地の時計、国内なら日本時間
    ///
    /// 時刻が書いていない日付には仮の時刻を入れ、そのことを `notes` に残す
    /// - Parameter destinationTimeZone: 旅行の目的地の時間帯。日本と時差があるときだけ渡す
    /// - Parameter tripCurrency: 旅行の通貨（3.1）。円でなければ、メールの金額（円）を円の外貨として入れる
    /// - Parameter yenRate: その旅行で前に入れた「1 円 = いくら」。無ければレートは空のまま
    func makeReservation(destinationTimeZone: TimeZone?, tripCurrency: String = CurrencyCatalog.yen,
                         yenRate: Double? = nil) -> ImportedReservation {
        // 目的地が海外でなければ、住んでいる地域の時計（選んでいなければ日本時間。4.2）
        let local = destinationTimeZone ?? ScheduleClock.referenceTimeZone
        var notes: [String] = []

        var reservation = Reservation(kind: kind)
        reservation.confirmationNumber = confirmationNumber
        reservation.cost = cost
        if tripCurrency != CurrencyCatalog.yen, let cost {
            let foreign = ForeignCost(currencyCode: CurrencyCatalog.yen, rate: yenRate, amount: cost)
            reservation.foreignCost = foreign
            reservation.cost = foreign.baseAmount(in: tripCurrency)
        }
        if kind.usesRoute {
            reservation.transportNumber = transportNumber
            reservation.departurePlace = departurePlace
            reservation.arrivalPlace = arrivalPlace
            reservation.seat = seat
        } else {
            reservation.title = title
        }

        let startZone: TimeZone
        let arrivalZone: TimeZone
        if kind.usesRoute {
            // 出発地が分からなければ日本から出る便とみなす（編集画面の既定と同じ）
            // 住んでいる地域を選んだ人は、その地域から出る便とみなす（4.2）
            startZone = Self.placeTimeZone(departurePlace, kind: kind) ?? ScheduleClock.referenceTimeZone
            arrivalZone = Self.placeTimeZone(arrivalPlace, kind: kind) ?? local
        } else {
            startZone = local
            arrivalZone = local
        }

        var missingTime: [String] = []
        if let start {
            if start.hour == nil { missingTime.append(kind.startLabel) }
            reservation.date = Self.date(from: start, defaultHour: Self.defaultStartHour(for: kind), in: startZone)
            reservation.timeZoneIdentifier = startZone.identifier
        }
        if kind.usesRoute, let arrival, reservation.date != nil {
            if arrival.hour == nil { missingTime.append(String(localized: "到着")) }
            reservation.arrivalDate = Self.date(from: arrival, defaultHour: 12, in: arrivalZone)
            reservation.arrivalTimeZoneIdentifier = arrivalZone.identifier
        }
        if kind.usesPeriod, let end, reservation.date != nil {
            if end.hour == nil { missingTime.append(kind.endLabel) }
            reservation.endDate = Self.date(from: end, defaultHour: Self.defaultEndHour(for: kind), in: startZone)
        }

        if start == nil {
            notes.append(String(localized: "日時が読み取れませんでした。分かれば入れてください"))
        }
        if !missingTime.isEmpty {
            notes.append("\(missingTime.joined(separator: "・"))の時刻がメールに無かったので、仮の時刻を入れています")
        }
        if guessedYear {
            notes.append(String(localized: "メールに年が無かったので、年を補っています"))
        }
        if confirmationNumber == nil {
            notes.append(String(localized: "予約番号が見つかりませんでした"))
        }
        return ImportedReservation(reservation: reservation, notes: notes)
    }

    // MARK: - 時刻の補い

    private static func defaultStartHour(for kind: Reservation.Kind) -> Int {
        switch kind {
        case .hotel: return 15
        case .rentalCar: return 9
        default: return 12
        }
    }

    private static func defaultEndHour(for kind: Reservation.Kind) -> Int {
        switch kind {
        case .hotel: return 10
        case .rentalCar: return 18
        default: return 12
        }
    }

    private static func date(from components: DateComponents, defaultHour: Int, in timeZone: TimeZone) -> Date? {
        var parts = DateComponents()
        parts.year = components.year
        parts.month = components.month
        parts.day = components.day
        parts.hour = components.hour ?? defaultHour
        parts.minute = components.hour == nil ? 0 : (components.minute ?? 0)
        return ScheduleClock.calendar(in: timeZone).date(from: parts)
    }

    // MARK: - 場所の時計

    /// 読み取りで出てくる海外の空港（`ReservationEmailParser` の空港の一覧と揃える）
    private static let foreignAirportZones: [String: String] = [
        "ホノルル空港": "Pacific/Honolulu",
        "仁川空港": "Asia/Seoul", "金浦空港": "Asia/Seoul",
        // 漢字の名前なので、一覧に無いと日本時間になっていた（4.3。台湾・中国・東南アジアは1〜2時間ずれていた）
        "釜山空港": "Asia/Seoul", "済州空港": "Asia/Seoul", "大邱空港": "Asia/Seoul", "清州空港": "Asia/Seoul",
        "台北桃園空港": "Asia/Taipei", "台北松山空港": "Asia/Taipei", "高雄空港": "Asia/Taipei", "台中空港": "Asia/Taipei",
        "上海浦東空港": "Asia/Shanghai", "北京空港": "Asia/Shanghai",
        "マニラ空港": "Asia/Manila", "セブ空港": "Asia/Manila",
        "ダナン空港": "Asia/Ho_Chi_Minh", "ハノイ空港": "Asia/Ho_Chi_Minh", "ホーチミン空港": "Asia/Ho_Chi_Minh",
        "香港空港": "Asia/Hong_Kong",
        "シンガポール空港": "Asia/Singapore",
        "バンコク空港": "Asia/Bangkok",
        "パリ空港": "Europe/Paris",
        "ロンドン空港": "Europe/London",
        "ロサンゼルス空港": "America/Los_Angeles", "サンフランシスコ空港": "America/Los_Angeles",
        "ニューヨーク空港": "America/New_York",
        "グアム空港": "Pacific/Guam"
    ]

    /// 場所から時計が決まるなら返す。分からなければ nil
    static func placeTimeZone(_ place: String?, kind: Reservation.Kind) -> TimeZone? {
        guard let place, !place.isEmpty else { return nil }
        if let identifier = foreignAirportZones[place] { return TimeZone(identifier: identifier) }
        // 読み取りで出てくる空港は、海外の一覧に無ければ国内。新幹線・電車の駅も国内。
        // 住んでいる地域を日本の外にした人では、日本語の地名（「羽田」など）だけを日本とみなし、
        // 「JFK」のような英語の地名は分からないものとして扱う（4.2。前は日本時間になっていた）
        if ScheduleClock.referenceIsJapan || place.unicodeScalars.contains(where: isJapaneseScript) {
            return ScheduleClock.legacyTimeZone
        }
        return nil
    }

    /// ひらがな・カタカナ・漢字か
    private static func isJapaneseScript(_ scalar: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(scalar.value) || (0x4E00...0x9FFF).contains(scalar.value)
    }
}

extension ReservationDraft {
    /// 予約として取り込む値打ちがあるか（3.8）。
    ///
    /// 3.7 までは日時・予約番号・便名の3つだけで見ていて、チェックアウトの日だけ・発着地だけ読めた下書きを
    /// 「見つかりませんでした」で捨てていた。予約の中身らしい項目が1つでもあれば残す。
    /// 名前だけは、種類が分かったときだけ（予約のメールでない文の1行目を名前にしただけのことがある）。
    /// 金額だけも残さない（領収書など、予約でない文にもある）
    var isWorthImporting: Bool {
        if confirmationNumber != nil || transportNumber != nil { return true }
        if start != nil || arrival != nil || end != nil { return true }
        if departurePlace != nil || arrivalPlace != nil { return true }
        return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && kind != .other
    }
}
