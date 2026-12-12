import Testing
import Foundation
@testable import GoTravel

/// 予約確認メールの読み取りの、決まりごとの確かめ。
///
/// **ここの文面は、書き方の決まりを確かめるために作った短い見本。**
/// 実際のメールでの精度は `ReservationEmailSampleTests` で測る
struct ReservationEmailParserTests {

    /// 2026年9月30日
    private let today = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 9, day: 30))!

    private func ymdhm(_ c: DateComponents?) -> String? {
        guard let c, let y = c.year, let m = c.month, let d = c.day else { return nil }
        guard let h = c.hour else { return String(format: "%04d-%02d-%02d", y, m, d) }
        return String(format: "%04d-%02d-%02d %02d:%02d", y, m, d, h, c.minute ?? 0)
    }

    @Test("全角の英数字は半角にし、カタカナはそのまま")
    func normalizes() {
        #expect(ReservationEmailParser.normalized("ＡＮＡ１２３便　ホテル") == "ANA123便 ホテル")
    }

    @Test("アラビア語やタイ語の数字も半角にする（`\\d` には一致するのに `Int()` で読めず、落ちていた）")
    func normalizesOtherDigits() {
        #expect(ReservationEmailParser.normalized("١٢/١٠/٢٠٢٦ ١٤:٣٠") == "12/10/2026 14:30")
        #expect(ReservationEmailParser.normalized("๒๐๒๖") == "2026")
        // 漢数字や丸数字は数字の並びではないので触らない
        #expect(ReservationEmailParser.normalized("三泊 ①") == "三泊 ①")

        // 半角にしないまま渡すと落ちていた形でも、読み取りまで通る
        let drafts = ReservationEmailParser.parse("Check-in: ١٢/١٠/2026 ١٤:٣٠", referenceDate: today)
        #expect(!drafts.isEmpty)
    }

    @Test("予約番号は、ラベルと同じ行でも次の行でも拾う")
    func confirmationNumbers() {
        #expect(ReservationEmailParser.confirmationNumber(in: "予約番号：AB12CD") == "AB12CD")
        #expect(ReservationEmailParser.confirmationNumber(in: "【確認番号】\n  XYZ-7788") == "XYZ-7788")
        #expect(ReservationEmailParser.confirmationNumber(in: "Booking reference: QW3RTY") == "QW3RTY")
    }

    @Test("片道の便：便名・出発と到着の時刻・空港")
    func oneWayFlight() throws {
        let text = """
        ご搭乗便のご案内
        2026年10月6日(火)
        ANA 993便
        羽田 07:00 発 → 那覇 09:40 着
        予約番号 1234ABCD
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .flight)
        #expect(draft.transportNumber == "ANA993")
        #expect(ymdhm(draft.start) == "2026-10-06 07:00")
        #expect(ymdhm(draft.arrival) == "2026-10-06 09:40")
        #expect(draft.departurePlace == "羽田空港")
        #expect(draft.arrivalPlace == "那覇空港")
        #expect(draft.confirmationNumber == "1234ABCD")
    }

    @Test("往復の便は2件に分ける")
    func roundTrip() {
        let text = """
        往路 2026年10月6日 JL915 羽田 08:00 → 那覇 10:45
        復路 2026年10月9日 JL920 那覇 18:00 → 羽田 20:30
        予約番号 H5K2P9
        """
        let drafts = ReservationEmailParser.parse(text, referenceDate: today)

        #expect(drafts.map(\.transportNumber) == ["JL915", "JL920"])
        #expect(drafts.map { ymdhm($0.start) } == ["2026-10-06 08:00", "2026-10-09 18:00"])
        #expect(drafts.last?.departurePlace == "那覇空港")
    }

    @Test("宿：名前・チェックイン・チェックアウト")
    func hotel() throws {
        let text = """
        ご予約ありがとうございます。
        宿泊施設：ハレクラニ沖縄
        チェックイン：2026年10月6日(火) 15:00
        チェックアウト：2026年10月9日(金) 11:00
        予約番号：RT12345678
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .hotel)
        #expect(draft.title == "ハレクラニ沖縄")
        #expect(ymdhm(draft.start) == "2026-10-06 15:00")
        #expect(ymdhm(draft.end) == "2026-10-09 11:00")
        #expect(draft.confirmationNumber == "RT12345678")
    }

    @Test("「2泊」とだけ書いてある宿は、チェックインから数える。年が無ければ補う")
    func hotelWithNights() throws {
        let text = """
        ■宿泊日 10月6日 2泊
        ■チェックイン 15:00
        ■チェックアウト 10:00
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(ymdhm(draft.start) == "2026-10-06 15:00")
        #expect(ymdhm(draft.end) == "2026-10-08 10:00")
        #expect(draft.guessedYear)
    }

    @Test("年を補うとき、とうに過ぎた日付なら来年とみなす")
    func infersNextYear() {
        let december = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 20))!

        #expect(ReservationEmailParser.inferredYear(month: 1, day: 5, referenceDate: december) == 2027)
        #expect(ReservationEmailParser.inferredYear(month: 12, day: 25, referenceDate: december) == 2026)
    }

    @Test("新幹線：列車名・区間・時刻")
    func train() throws {
        let text = """
        乗車日 2026年10月6日
        のぞみ21号 東京→新大阪
        東京 09:00発 新大阪 11:27着
        7号車 3番D席
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .train)
        #expect(draft.transportNumber == "のぞみ21号")
        #expect(ymdhm(draft.start) == "2026-10-06 09:00")
        #expect(ymdhm(draft.arrival) == "2026-10-06 11:27")
        #expect(draft.departurePlace == "東京")
        #expect(draft.arrivalPlace == "新大阪")
    }

    @Test("レンタカー：貸出と返却")
    func rentalCar() throws {
        let text = """
        レンタカーご予約内容
        貸出日時 2026/10/06 10:00
        返却日時 2026/10/09 17:00
        予約番号 R-778899
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .rentalCar)
        #expect(ymdhm(draft.start) == "2026-10-06 10:00")
        #expect(ymdhm(draft.end) == "2026-10-09 17:00")
        #expect(draft.confirmationNumber == "R-778899")
    }
}

extension ReservationEmailParserTests {
    @Test("便名はメールに書かれたとおりにする（スカイマークを BC に直さない）")
    func flightNumberKeepsWrittenForm() {
        #expect(ReservationEmailParser.flightNumbers(in: "2026年10月06日　SKY 111便").map(\.number) == ["SKY111"])
        #expect(ReservationEmailParser.flightNumbers(in: "スカイマーク 111便").map(\.number) == ["SKY111"])
        #expect(ReservationEmailParser.flightNumbers(in: "AIRDO 15便").map(\.number) == ["AIRDO15"])
        // 同じ便の書き方の揺れは1便として数える
        #expect(ReservationEmailParser.flightNumbers(in: "ANA 027便\nANA27便").count == 1)
    }
}

// MARK: - 12時間制と英語の文面（3.4）

extension ReservationEmailParserTests {
    private func hm(_ text: String) -> [String] {
        ReservationEmailParser.timeMatches(in: text).map { String(format: "%02d:%02d", $0.hour, $0.minute) }
    }

    @Test("午前・午後と AM・PM を24時間制に直す")
    func twelveHourClock() {
        #expect(hm("午後6時") == ["18:00"])
        #expect(hm("午後 6時半") == ["18:30"])
        #expect(hm("午前10時30分") == ["10:30"])
        #expect(hm("3:00 PM") == ["15:00"])
        #expect(hm("11:15am") == ["11:15"])
        #expect(hm("12:30 a.m.") == ["00:30"])
        #expect(hm("12:00 PM") == ["12:00"])
        #expect(hm("7pm") == ["19:00"])
        #expect(hm("18:00") == ["18:00"])
        // 「2 PM」より前の数字や、ほかの英単語は時刻にしない
        #expect(hm("Room 204 PMS") == [])
    }

    @Test("英語の日付：年なし・序数・数字だけの書き方")
    func englishDates() {
        func ymd(_ text: String) -> [String] {
            ReservationEmailParser.dateTimeEvents(in: text, referenceDate: today).map {
                String(format: "%04d-%02d-%02d", $0.components.year!, $0.components.month!, $0.components.day!)
            }
        }
        #expect(ymd("Mon, Oct 6") == ["2026-10-06"])
        #expect(ymd("Sat 10th October") == ["2026-10-10"])
        #expect(ymd("October 6th, 2026") == ["2026-10-06"])
        #expect(ymd("6 Oct, 2026") == ["2026-10-06"])
        // 13以上の数があれば、どちらが日か決まる
        #expect(ymd("10/25/2026") == ["2026-10-25"])
        #expect(ymd("25.10.2026") == ["2026-10-25"])
        // 本文の中の1つで決まれば、ほかの日付もそれに合わせる
        #expect(ymd("Check-in 03/10/2026 Check-out 13/10/2026") == ["2026-10-03", "2026-10-13"])
        // 決まらなければ、今日に近い先の日付になるほう（今日は 2026年9月30日）
        #expect(ymd("10/06/2026") == ["2026-10-06"])
        // 「Mark」は月ではない
        #expect(ymd("Mark 12") == [])
    }

    @Test("英語の宿：チェックインの午後の時刻と、泊数")
    func englishHotel() throws {
        let text = """
        Your booking is confirmed
        Booked on Sep 20, 2026
        Property name: Harbor View Hotel
        Check-in: Thu, Oct 8, 2026 from 3:00 PM
        2 nights
        Confirmation number: 4471829
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .hotel)
        #expect(draft.title == "Harbor View Hotel")
        #expect(ymdhm(draft.start) == "2026-10-08 15:00")
        #expect(ymdhm(draft.end) == "2026-10-10")
        #expect(draft.confirmationNumber == "4471829")
    }

    @Test("英語の宿：「Hotel:」のラベルの行は、ラベルを外して名前にする（「Hotel: …」のまま名前になっていた）")
    func englishHotelLabel() throws {
        let text = """
        Thank you for your reservation. Your booking is confirmed.

        Hotel: Hotel Minamo Onna
        Check-in: Thu, Dec 10, 2026 3:00 PM
        Check-out: Sun, Dec 13, 2026 11:00 AM
        Guests: 2 adults
        Confirmation number: MN-482913
        Total: JPY 96,000 (pay at the hotel)
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .hotel)
        #expect(draft.title == "Hotel Minamo Onna")
        #expect(draft.confirmationNumber == "MN-482913")
        // 「Hotel policies apply」のように、ラベルのあとが区切りでない行は名前にしない
        let policy = try #require(ReservationEmailParser.parse("""
        Harbor View Hotel
        Hotel policies apply to all guests.
        Check-in: Thu, Oct 8, 2026 from 3:00 PM
        2 nights
        """, referenceDate: today).first)
        #expect(policy.title == "Harbor View Hotel")
    }

    @Test("英語のレストラン：予約の日付と夜の時刻（受付日は使わない）")
    func englishRestaurant() throws {
        let text = """
        Reservation confirmed at Bistro Lune
        Order date: Sep 28, 2026
        Table for 2
        Date: Fri, Oct 9
        Time: 7:30 PM
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .restaurant)
        #expect(ymdhm(draft.start) == "2026-10-09 19:30")
    }

    @Test("日本語のレストラン：午後の時刻")
    func japaneseAfternoon() throws {
        let text = """
        ご来店日時：10月9日(金) 午後6時半
        レストラン名：ビストロ月
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(ymdhm(draft.start) == "2026-10-09 18:30")
        #expect(draft.title == "ビストロ月")
    }
}

// MARK: - 写真や控えの書き方（3.6）

extension ReservationEmailParserTests {
    @Test("値の行の下にラベルの行が来る表でも、チェックインとチェックアウトを読む")
    func labelsBelowValues() throws {
        let text = """
        Your reservation is confirmed!
        Confirmation Number: VJ0069
        Sunday,\tTuesday,
        July 07, 2026\tJuly 09, 2026
        Check-In\tCheck-Out
        Room Type\t1 Double Standard
        Hotel Address\tGravity Hotel
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .hotel)
        #expect(ymdhm(draft.start) == "2026-07-07")
        #expect(ymdhm(draft.end) == "2026-07-09")
    }

    @Test("ラベルの後ろが番号らしくなければ使わない。見出しだけの行の次の番号は拾う")
    func confirmationNumberLooksLikeCode() {
        #expect(ReservationEmailParser.confirmationNumber(in: "Your confirmation number will be sent later.") == nil)
        #expect(ReservationEmailParser.confirmationNumber(
            in: "Confirmation number will follow.\nBooking reference: KXJHLM") == "KXJHLM")
        #expect(ReservationEmailParser.confirmationNumber(in: "Booking confirmation\n8356693431\nDear guest,") == "8356693431")
        // 文の中の「booking confirmation」は見出しではない
        #expect(ReservationEmailParser.confirmationNumber(in: "This is your booking confirmation\nThank you for 2026") == nil)
    }

    @Test("写真から読んで「¥」が「·」に化けた合計も読む（小計は使わない）")
    func amountWithMisreadYen() {
        #expect(ReservationEmailParser.paidAmount(in: "Subtotal ¥3,500（inc.tax）\nTotal·4,000(inc.tax)") == 4000)
        // 箇条書きの点のあとの、金額でない数は読まない
        #expect(ReservationEmailParser.paidAmount(in: "合計\n· 2名さま") == nil)
    }

    @Test("航空券の控え：05MAR2026 と 0730 の書き方、入場のチケットと取り違えない")
    func eTicketItinerary() throws {
        let text = """
        eチケットお客様控 ELECTRONIC TICKET ITINERARY/RECEIPT
        TICKET NUMBER 2052423282534\t発行日：\t31JAN2026
        旅程表 ITINERARY
        OSAKA (ITAMI)\tNH8014\t05MAR2026 THU\t0730\tOK
        TOKYO (HANEDA)\t05MAR2026 THU\t0845
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)

        #expect(draft.kind == .flight)
        #expect(draft.transportNumber == "NH8014")
        #expect(ymdhm(draft.start) == "2026-03-05 07:30")
        #expect(ymdhm(draft.arrival) == "2026-03-05 08:45")
        #expect(draft.departurePlace == "伊丹空港")
        #expect(draft.arrivalPlace == "羽田空港")
    }

    @Test("ラベルの無いチケットは、日付だけの行のすぐ下を名前にする（説明や値段の行は使わない）")
    func ticketTitleBelowDate() throws {
        let text = """
        受付番号\tA123456789
        受付日時\t2026年10月2日 (金) 19:45
        パークチケット
        1デーパスポート
        2026年10月3日 (土)
        東京ディズニーランド
        大人 ¥9,900 ×1枚\t¥9,900
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(draft.title == "東京ディズニーランド")
        #expect(ymdhm(draft.start) == "2026-10-03")

        let noName = ReservationEmailParser.parse("入場チケット\n2026年10月3日 (土)\n大人 2枚 ¥9,900", referenceDate: today).first
        #expect(noName?.title == "")
    }

    @Test("英語の手紙：手紙の日付ではなく「Date of Event」を使う")
    func dateOfEvent() throws {
        let text = """
        November 12, 2026
        Event Details:
        • Date of Event: June 25, 2027
        • Start Time: 5:00 PM
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(ymdhm(draft.start) == "2027-06-25 17:00")
    }

    @Test("在来線の特急も列車として読む")
    func limitedExpress() throws {
        let text = """
        乗車日 2026年10月6日
        サンダーバード15号 大阪→敦賀
        大阪 10:12発 敦賀 11:34着
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(draft.kind == .train)
        #expect(draft.transportNumber == "サンダーバード15号")
        #expect(ymdhm(draft.start) == "2026-10-06 10:12")
    }

    @Test("便名が読めない航空券でも、日付・時刻・空港は捨てない（3.8。「見つかりませんでした」で先へ進めなかった）")
    func flightWithoutNumberKeepsDateAndAirports() throws {
        let text = """
        航空券 ご搭乗のご案内
        搭乗日 2026年11月3日
        羽田 08:15 発 → 那覇 11:05 着
        """
        let draft = try #require(ReservationEmailParser.parse(text, kind: .flight, referenceDate: today).first)

        #expect(draft.transportNumber == nil)
        #expect(ymdhm(draft.start) == "2026-11-03 08:15")
        #expect(ymdhm(draft.arrival) == "2026-11-03 11:05")
        #expect(draft.departurePlace == "羽田空港")
        #expect(draft.arrivalPlace == "那覇空港")
    }

    @Test("列車名が読めない新幹線でも、乗る日と時刻・駅は捨てない")
    func trainWithoutNameKeepsDateAndStations() throws {
        let text = """
        新幹線 乗車券・特急券
        乗車日 2026年11月3日
        東京 → 新大阪
        東京 09:30 発 新大阪 11:57 着
        """
        let draft = try #require(ReservationEmailParser.parse(text, kind: .train, referenceDate: today).first)

        #expect(draft.transportNumber == nil)
        #expect(ymdhm(draft.start) == "2026-11-03 09:30")
        #expect(ymdhm(draft.arrival) == "2026-11-03 11:57")
        #expect(draft.departurePlace == "東京")
        #expect(draft.arrivalPlace == "新大阪")
    }
}

/// 韓国語の予約確認メール（4.3）。書き方の決まりを確かめるために作った短い見本
struct KoreanReservationEmailTests {

    /// 2026年9月30日
    private let today = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 9, day: 30))!

    private func ymdhm(_ c: DateComponents?) -> String? {
        guard let c, let y = c.year, let m = c.month, let d = c.day else { return nil }
        guard let h = c.hour else { return String(format: "%04d-%02d-%02d", y, m, d) }
        return String(format: "%04d-%02d-%02d %02d:%02d", y, m, d, h, c.minute ?? 0)
    }

    @Test("往復の航空券：ハングルの空港名と「출발」「도착」、ウォンの合計")
    func roundTripFlight() throws {
        let text = """
        [대한항공] 항공권 예약 확인
        예약번호: QX7R2M
        여정 1
        2026년 12월 20일 (일)
        KE703 인천(ICN) 09:00 출발 → 나리타(NRT) 11:20 도착
        여정 2
        2026년 12월 23일 (수)
        KE704 나리타(NRT) 12:50 출발 → 인천(ICN) 15:30 도착
        총 결제 금액 523,400원
        """
        let drafts = ReservationEmailParser.parse(text, referenceDate: today)
        #expect(drafts.count == 2)
        let first = try #require(drafts.first)
        #expect(first.kind == .flight)
        #expect(first.transportNumber == "KE703")
        #expect(first.confirmationNumber == "QX7R2M")
        #expect(ymdhm(first.start) == "2026-12-20 09:00")
        #expect(ymdhm(first.arrival) == "2026-12-20 11:20")
        #expect(first.departurePlace == "仁川空港")
        #expect(first.arrivalPlace == "成田空港")
        #expect(first.cost == 523_400)
        #expect(first.costCurrency == "KRW")
        #expect(drafts.last?.transportNumber == "KE704")
        #expect(ymdhm(drafts.last?.start) == "2026-12-23 12:50")
    }

    @Test("宿：「체크인」「체크아웃」と「숙소명」。取り消しの期限（까지）は予約の日付にしない")
    func hotel() throws {
        let text = """
        예약이 확정되었습니다
        예약 번호: 1234567890
        숙소명: 신주쿠 그랜드 호텔
        체크인: 2026년 12월 20일 (일) 15:00 이후
        체크아웃: 2026년 12월 23일 (수) 11:00까지
        객실: 스탠다드 더블룸 1개, 3박
        무료 취소 기한: 2026년 12월 18일 23:59까지
        결제 금액: ₩456,000
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(draft.kind == .hotel)
        #expect(draft.title == "신주쿠 그랜드 호텔")
        #expect(draft.confirmationNumber == "1234567890")
        #expect(ymdhm(draft.start) == "2026-12-20 15:00")
        #expect(ymdhm(draft.end) == "2026-12-23 11:00")
        #expect(draft.cost == 456_000)
        #expect(draft.costCurrency == "KRW")
    }

    @Test("チェックインだけの宿は「3박」から終わりを出す")
    func hotelNights() throws {
        let text = """
        호텔 예약 확인
        숙소: 오사카 난바 호텔
        체크인 2026년 11월 3일
        2박
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(draft.kind == .hotel)
        #expect(draft.title == "오사카 난바 호텔")
        #expect(ymdhm(draft.end) == "2026-11-05")
    }

    @Test("体験・チケット：「상품명」「이용일」と「오후 3시 30분」。円で書いた金額（엔）は円")
    func activity() throws {
        let text = """
        [클룩] 예약이 확정되었습니다
        상품명: 팀랩 플래닛 도쿄 입장권
        이용일: 2026년 12월 21일 (월)
        입장 시간: 오후 3시 30분
        인원: 성인 2
        결제 금액: 6,400엔
        결제일: 2026년 12월 1일
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(draft.kind == .ticket)
        #expect(draft.title == "팀랩 플래닛 도쿄 입장권")
        #expect(ymdhm(draft.start) == "2026-12-21 15:30")
        #expect(draft.cost == 6_400)
        #expect(draft.costCurrency == CurrencyCatalog.yen)
    }

    @Test("駐車場：「입차」「출차」と「오전 8시」「오후 6시」")
    func parking() throws {
        let text = """
        주차장 예약 확인
        주차장명: 나리타 P2 주차장
        입차: 2026년 12월 20일 오전 8시
        출차: 2026년 12월 23일 오후 6시
        """
        let draft = try #require(ReservationEmailParser.parse(text, referenceDate: today).first)
        #expect(draft.kind == .parking)
        #expect(draft.title == "나리타 P2 주차장")
        #expect(ymdhm(draft.start) == "2026-12-20 08:00")
        #expect(ymdhm(draft.end) == "2026-12-23 18:00")
    }

    @Test("「3시간」は時刻ではない。「7시 반」は半、年の無い「12월 5일」も読む")
    func timesAndShortDates() {
        let times = ReservationEmailParser.timeMatches(in: "소요 시간 3시간, 저녁 7시 반 출발")
        #expect(times.map { "\($0.hour):\($0.minute)" } == ["19:30"])

        let events = ReservationEmailParser.dateTimeEvents(in: "방문일: 12월 5일 오후 1시", referenceDate: today)
        #expect(events.count == 1)
        #expect(events.first?.components.month == 12)
        #expect(events.first?.components.day == 5)
        #expect(events.first?.components.hour == 13)
    }

    @Test("ウォンの金額は、旅行の通貨がウォンならそのまま、円なら外貨として入れる")
    func wonCostOnImport() {
        var draft = ReservationDraft(kind: .hotel)
        draft.start = DateComponents(year: 2026, month: 12, day: 20, hour: 15)
        draft.cost = 456_000
        draft.costCurrency = "KRW"

        let inWon = draft.makeReservation(destinationTimeZone: nil, tripCurrency: "KRW").reservation
        #expect(inWon.cost == 456_000)
        #expect(inWon.foreignCost == nil)

        let inYen = draft.makeReservation(destinationTimeZone: nil, tripCurrency: CurrencyCatalog.yen, costRate: 0.1).reservation
        #expect(inYen.foreignCost?.currencyCode == "KRW")
        #expect(inYen.foreignCost?.amount == 456_000)
    }

    @Test("空港の名前は使う人の言語で入れる。時計は日本語の名前で決める")
    func airportDisplayNames() {
        #expect(ReservationDraft.displayPlace("成田空港", language: "ko") == "나리타공항")
        #expect(ReservationDraft.displayPlace("成田空港", language: "en") == "Narita Airport")
        #expect(ReservationDraft.displayPlace("成田空港", language: "ja") == "成田空港")
        #expect(ReservationDraft.displayPlace("東京", language: "ko") == "東京")
        #expect(ReservationDraft.placeTimeZone("高雄空港", kind: .flight)?.identifier == "Asia/Taipei")
        #expect(ReservationDraft.placeTimeZone("ハノイ空港", kind: .flight)?.identifier == "Asia/Ho_Chi_Minh")
    }
}
