import Testing
import Foundation
@testable import GoTravel

/// 日本の外に住む人の基準の時計（4.2）。
///
/// **日本の人（住んでいる地域を選んでいない人）は、これまでと何も変わらないこと**を先に確かめる。
/// 住んでいる地域は `homeTimeZoneOverride` で決め、端末の設定やほかのテストに頼らない
struct HomeTimeZoneReferenceTests {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let paris = TimeZone(identifier: "Europe/Paris")!
    private let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
    private let seoul = TimeZone(identifier: "Asia/Seoul")!
    private let noon = ScheduleClock.calendar(in: TimeZone(identifier: "Asia/Tokyo")!)
        .date(from: DateComponents(year: 2026, month: 10, day: 10, hour: 12))!

    private func freshDefaults() -> UserDefaults {
        let name = "HomeTimeZoneReferenceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: 今の人は変わらない

    @Test("住んでいる地域を選んでいなければ、基準は日本で言葉もこれまでどおり")
    func japanUsersUnchanged() {
        ScheduleClock.$homeTimeZoneOverride.withValue(tokyo) {
            #expect(ScheduleClock.referenceIsJapan)
            #expect(ScheduleClock.referenceTimeZone.identifier == "Asia/Tokyo")
            #expect(ScheduleClock.referenceName == String(localized: "日本"))
            #expect(ScheduleClock.referenceClockName == String(localized: "日本時間"))
            #expect(ScheduleClock.sameAsReferenceText == String(localized: "日本と同じ"))
            #expect(ScheduleClock.offsetFromJapanText(paris, at: noon) == String(localized: "日本より\(String(localized: "\(7)時間"))遅い"))
            #expect(ScheduleClock.isForeign(paris, at: noon))
            #expect(!ScheduleClock.isForeign(seoul, at: noon))
            #expect(ScheduleClock.choiceTitle(of: tokyo) == String(localized: "日本時間"))
            #expect(ScheduleClock.zoneChoices(place: nil, day: nil, destination: paris, current: tokyo,
                                              recents: [], at: noon).contains { $0.zone.identifier == "Asia/Tokyo" && $0.source == .japan })
        }
    }

    @Test("日時の入っていない予定・予約は、これまでどおり日本時間で読む（入れたものが動かない）")
    func storedItemsWithoutZoneStayJapan() {
        ScheduleClock.$homeTimeZoneOverride.withValue(losAngeles) {
            #expect(ScheduleClock.timeZone(identifier: nil).identifier == "Asia/Tokyo")
            #expect(Reservation(kind: .hotel).dateTimeZone.identifier == "Asia/Tokyo")
        }
    }

    @Test("前から使っている人・日本語の人・日本にいる人には、住んでいる地域を決めない")
    func setUpLeavesExistingUsersAlone() {
        for key in ["hasCompletedOnboarding", "appleSignInUserId", "lastShownWhatsNewVersion"] {
            let defaults = freshDefaults()
            defaults.set(key == "hasCompletedOnboarding" ? true as Any : "x" as Any, forKey: key)
            ScheduleClock.setUpHomeTimeZoneIfNeeded(defaults: defaults, current: losAngeles, isJapanese: false)
            #expect(defaults.string(forKey: ScheduleClock.homeTimeZoneKey) == nil, "\(key)")
        }
        let japanese = freshDefaults()
        ScheduleClock.setUpHomeTimeZoneIfNeeded(defaults: japanese, current: losAngeles, isJapanese: true)
        #expect(japanese.string(forKey: ScheduleClock.homeTimeZoneKey) == nil)

        let inJapan = freshDefaults()
        ScheduleClock.setUpHomeTimeZoneIfNeeded(defaults: inJapan, current: tokyo, isJapanese: false)
        #expect(inJapan.string(forKey: ScheduleClock.homeTimeZoneKey) == nil)

        let chosen = freshDefaults()
        chosen.set("", forKey: ScheduleClock.homeTimeZoneKey)   // 日本を選び直した人
        ScheduleClock.setUpHomeTimeZoneIfNeeded(defaults: chosen, current: losAngeles, isJapanese: false)
        #expect(chosen.string(forKey: ScheduleClock.homeTimeZoneKey) == "")
    }

    @Test("日本の外で初めて使う人は、iPhone の時間帯が住んでいる地域になる")
    func setUpForNewUserAbroad() {
        let defaults = freshDefaults()
        ScheduleClock.setUpHomeTimeZoneIfNeeded(defaults: defaults, current: losAngeles, isJapanese: false)
        #expect(defaults.string(forKey: ScheduleClock.homeTimeZoneKey) == "America/Los_Angeles")
    }

    // MARK: 日本の外に住む人

    @Test("ロサンゼルスに住む人は、ロサンゼルスが基準になる")
    func referenceFollowsHome() {
        ScheduleClock.$homeTimeZoneOverride.withValue(losAngeles) {
            #expect(!ScheduleClock.referenceIsJapan)
            #expect(!ScheduleClock.isForeign(losAngeles, at: noon))
            #expect(ScheduleClock.isForeign(tokyo, at: noon))
            #expect(ScheduleClock.offsetFromJapanText(losAngeles, at: noon) == nil)
            let city = ScheduleClock.cityName(of: losAngeles)
            #expect(ScheduleClock.offsetFromJapanText(paris, at: noon) == String(localized: "\(city)より\(String(localized: "\(9)時間"))早い"))
            #expect(ScheduleClock.referenceName == city)
            #expect(ScheduleClock.choiceTitle(of: losAngeles) == ScheduleClock.referenceClockName)
            let choices = ScheduleClock.zoneChoices(place: nil, day: nil, destination: paris, current: losAngeles,
                                                    recents: [], at: noon)
            #expect(choices.contains { $0.zone.identifier == "America/Los_Angeles" && $0.source == .japan })
            #expect(!choices.contains { $0.zone.identifier == "Asia/Tokyo" })
        }
    }

    @Test("ロサンゼルスに住む人がメールから入れた予約は、出発が分からなければロサンゼルスの時計")
    func importUsesHomeZone() {
        ScheduleClock.$homeTimeZoneOverride.withValue(losAngeles) {
            var hotel = ReservationDraft(kind: .hotel, title: "Hotel")
            hotel.start = DateComponents(year: 2026, month: 10, day: 6, hour: 15)
            #expect(hotel.makeReservation(destinationTimeZone: nil).reservation.timeZoneIdentifier == "America/Los_Angeles")

            var flight = ReservationDraft(kind: .flight)
            flight.departurePlace = "LAX"
            flight.arrivalPlace = "羽田空港"
            flight.start = DateComponents(year: 2026, month: 10, day: 6, hour: 11)
            flight.arrival = DateComponents(year: 2026, month: 10, day: 7, hour: 15)
            let r = flight.makeReservation(destinationTimeZone: tokyo).reservation
            #expect(r.timeZoneIdentifier == "America/Los_Angeles")
            #expect(r.arrivalTimeZoneIdentifier == "Asia/Tokyo")
        }
    }

    @Test("日本の人のメールの読み取りは、これまでどおり日本時間")
    func importUnchangedForJapan() {
        ScheduleClock.$homeTimeZoneOverride.withValue(tokyo) {
            var flight = ReservationDraft(kind: .flight)
            flight.departurePlace = "LAX"
            flight.arrivalPlace = "羽田空港"
            flight.start = DateComponents(year: 2026, month: 10, day: 6, hour: 11)
            let r = flight.makeReservation(destinationTimeZone: nil).reservation
            #expect(r.timeZoneIdentifier == "Asia/Tokyo")
        }
    }
}
