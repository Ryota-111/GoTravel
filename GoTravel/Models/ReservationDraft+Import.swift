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
    /// - Parameter tripCurrency: 旅行の通貨（3.1）。メールの金額の通貨（円・ウォン）と違えば、外貨として入れる
    /// - Parameter costRate: その旅行で前に入れたメールの金額の通貨のレート。無ければレートは空のまま
    func makeReservation(destinationTimeZone: TimeZone?, tripCurrency: String = CurrencyCatalog.yen,
                         costRate: Double? = nil) -> ImportedReservation {
        // 目的地が海外でなければ、住んでいる地域の時計（選んでいなければ日本時間。4.2）
        let local = destinationTimeZone ?? ScheduleClock.referenceTimeZone
        var notes: [String] = []

        var reservation = Reservation(kind: kind)
        reservation.confirmationNumber = confirmationNumber
        reservation.cost = cost
        if tripCurrency != costCurrency, let cost {
            let foreign = ForeignCost(currencyCode: costCurrency, rate: costRate, amount: cost)
            reservation.foreignCost = foreign
            reservation.cost = foreign.baseAmount(in: tripCurrency)
        }
        if kind.usesRoute {
            reservation.transportNumber = transportNumber
            // 空港の名前は、時計を決めたあとで使う人の言語の書き方にする（4.3）
            reservation.departurePlace = departurePlace.map { Self.displayPlace($0) }
            reservation.arrivalPlace = arrivalPlace.map { Self.displayPlace($0) }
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

    /// 読み取りの空港の名前（日本語）の、英語と韓国語の書き方（4.3）。
    /// 読み取りと時計は日本語の名前で決め、予約に入れるときだけ使う人の言語にする
    private static let airportNames: [String: (en: String, ko: String)] = [
        "羽田空港": ("Haneda Airport", "하네다공항"), "成田空港": ("Narita Airport", "나리타공항"),
        "伊丹空港": ("Itami Airport", "이타미공항"), "関西空港": ("Kansai Airport", "간사이공항"),
        "神戸空港": ("Kobe Airport", "고베공항"), "中部空港": ("Chubu Centrair Airport", "주부공항"),
        "新千歳空港": ("New Chitose Airport", "신치토세공항"), "福岡空港": ("Fukuoka Airport", "후쿠오카공항"),
        "那覇空港": ("Naha Airport", "나하공항"), "鹿児島空港": ("Kagoshima Airport", "가고시마공항"),
        "仙台空港": ("Sendai Airport", "센다이공항"), "広島空港": ("Hiroshima Airport", "히로시마공항"),
        "石垣空港": ("Ishigaki Airport", "이시가키공항"), "宮古空港": ("Miyako Airport", "미야코공항"),
        "長崎空港": ("Nagasaki Airport", "나가사키공항"), "熊本空港": ("Kumamoto Airport", "구마모토공항"),
        "小松空港": ("Komatsu Airport", "고마쓰공항"), "松山空港": ("Matsuyama Airport", "마쓰야마공항"),
        "高松空港": ("Takamatsu Airport", "다카마쓰공항"), "函館空港": ("Hakodate Airport", "하코다테공항"),
        "ホノルル空港": ("Honolulu Airport", "호놀룰루공항"),
        "仁川空港": ("Incheon Airport", "인천공항"), "金浦空港": ("Gimpo Airport", "김포공항"),
        "釜山空港": ("Gimhae Airport", "김해공항"), "済州空港": ("Jeju Airport", "제주공항"),
        "大邱空港": ("Daegu Airport", "대구공항"), "清州空港": ("Cheongju Airport", "청주공항"),
        "台北桃園空港": ("Taoyuan Airport", "타오위안공항"), "台北松山空港": ("Songshan Airport", "쑹산공항"),
        "高雄空港": ("Kaohsiung Airport", "가오슝공항"), "台中空港": ("Taichung Airport", "타이중공항"),
        "香港空港": ("Hong Kong Airport", "홍콩공항"), "上海浦東空港": ("Shanghai Pudong Airport", "상하이 푸둥공항"),
        "北京空港": ("Beijing Capital Airport", "베이징 서우두공항"),
        "シンガポール空港": ("Singapore Changi Airport", "싱가포르 창이공항"),
        "バンコク空港": ("Suvarnabhumi Airport", "수완나품공항"), "マニラ空港": ("Manila Airport", "마닐라공항"),
        "セブ空港": ("Mactan-Cebu Airport", "막탄세부공항"), "ダナン空港": ("Da Nang Airport", "다낭공항"),
        "ハノイ空港": ("Noi Bai Airport", "노이바이공항"), "ホーチミン空港": ("Tan Son Nhat Airport", "떤선녓공항"),
        "パリ空港": ("Charles de Gaulle Airport", "샤를 드골공항"), "ロンドン空港": ("Heathrow Airport", "히스로공항"),
        "ロサンゼルス空港": ("Los Angeles Airport", "로스앤젤레스공항"),
        "サンフランシスコ空港": ("San Francisco Airport", "샌프란시스코공항"),
        "ニューヨーク空港": ("JFK Airport", "JFK공항"), "グアム空港": ("Guam Airport", "괌공항")
    ]

    /// 使う人の言語での空港の名前。一覧に無い場所（駅など）はそのまま
    static func displayPlace(_ place: String, language: String = AppLanguage.code) -> String {
        guard let names = airportNames[place] else { return place }
        if language.hasPrefix("ko") { return names.ko }
        if language.hasPrefix("en") { return names.en }
        return place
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
