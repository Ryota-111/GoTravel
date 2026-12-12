#if DEBUG
import Foundation
import SwiftUI
import UIKit
import CoreData

/// 画面を確かめるための見本データ（開発用のビルドだけ）。
///
/// 起動引数 `-TravoryEmptyDataMode -TravoryDemoData -appleSignInUserId demo -hasCompletedOnboarding YES`
/// で起動すると、メモリの中だけに旅行計画・予定・場所を作る。
/// 空データモードのとき以外は何もしないので、実データに混ざることはない
enum DemoDataSeeder {
    /// 見本の言葉。英語・韓国語で開いたときは、その言葉の見本にする（App Store の画面を言語ごとに撮るため。4.2）
    private static func tr(_ ja: String, _ en: String, _ ko: String) -> String {
        AppLanguage.isKorean ? ko : (AppLanguage.isJapanese ? ja : en)
    }

    static func seedIfRequested() {
        guard CoreDataManager.isEmptyDataMode,
              ProcessInfo.processInfo.arguments.contains("-TravoryDemoData"),
              let userId = UserDefaults.standard.string(forKey: "appleSignInUserId") else { return }
        let context = CoreDataManager.shared.viewContext
        let calendar = Calendar.current
        // 起動引数 `-TravoryDemoToday 2026-11-22` で、見本の「今日」を決められる（カメラロールの見本の写真の日付に合わせるため）
        let anchor: Date = {
            guard let text = UserDefaults.standard.string(forKey: "TravoryDemoToday") else { return Date() }
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.date(from: text) ?? Date()
        }()
        let today = calendar.startOfDay(for: anchor)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
        func time(_ date: Date, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date)!
        }

        // 写真（起動引数 `-TravoryDemoPhotosDir <フォルダ>` の jpg。無ければ写真なし）。Documents に写して名前を返す
        func cover(_ name: String) -> String? {
            guard let image = demoImage(name), let data = image.jpegData(compressionQuality: 0.85) else { return nil }
            let fileName = "demo_\(name).jpg"
            try? data.write(to: FileManager.documentsDirectory().appendingPathComponent(fileName), options: .atomic)
            return fileName
        }

        let okinawa = TravelPlan(
            id: "demo-okinawa", title: tr("沖縄 3泊4日", "Okinawa 4 Days", "오키나와 3박 4일"), startDate: day(0), endDate: day(3), destination: tr("沖縄", "Okinawa", "오키나와"),
            latitude: 26.2124, longitude: 127.6809, localImageFileName: cover("okinawa_cover"),
            cardColor: Color(red: 0.16, green: 0.55, blue: 0.85), userId: userId,
            daySchedules: [
                DaySchedule(dayNumber: 1, date: day(0), scheduleItems: [
                    ScheduleItem(time: time(day(0), 7), title: tr("羽田空港を出発", "Leave Haneda Airport", "하네다 공항 출발"), location: tr("羽田空港 第2ターミナル", "Haneda Airport Terminal 2", "하네다 공항 제2터미널"), cost: 24800,
                                 reservationId: "demo-okinawa-ana993"),
                    ScheduleItem(time: time(day(0), 10, 30), title: tr("レンタカーを借りる", "Pick up the rental car", "렌터카 픽업"), location: tr("那覇空港", "Naha Airport", "나하 공항"), latitude: 26.2066, longitude: 127.6465, cost: 18000,
                                 reservationId: "demo-okinawa-car"),
                    ScheduleItem(time: time(day(0), 12, 30), title: tr("国際通りで沖縄そば", "Okinawa soba on Kokusai Street", "국제거리에서 오키나와 소바"), location: tr("国際通り", "Kokusai Street", "국제거리"), notes: tr("ソーキそばが人気の店", "Famous for soki soba", "소키소바가 유명한 가게"), latitude: 26.2155, longitude: 127.6855, cost: 2400),
                    ScheduleItem(time: time(day(0), 15), title: tr("ホテルにチェックイン", "Check in to the hotel", "호텔 체크인"), location: tr("ハレクラニ沖縄", "Halekulani Okinawa", "할레쿨라니 오키나와"), latitude: 26.4864, longitude: 127.8508, cost: 96000,
                                 reservationId: "demo-okinawa-hotel"),
                    ScheduleItem(time: time(day(0), 18, 30), title: tr("海を見ながら夕食", "Dinner by the ocean", "바다를 보며 저녁"), location: tr("恩納村", "Onna Village", "온나손"), latitude: 26.474, longitude: 127.825, cost: 8000)
                ]),
                DaySchedule(dayNumber: 2, date: day(1), scheduleItems: [
                    ScheduleItem(time: time(day(1), 9), title: tr("美ら海水族館", "Churaumi Aquarium", "추라우미 수족관"), location: tr("沖縄美ら海水族館", "Okinawa Churaumi Aquarium", "오키나와 추라우미 수족관"), latitude: 26.6943, longitude: 127.8779, cost: 4360),
                    ScheduleItem(time: time(day(1), 12), title: tr("備瀬のフクギ並木", "Bise Fukugi Tree Road", "비세 후쿠기 가로수길"), location: tr("備瀬", "Bise", "비세"), latitude: 26.7008, longitude: 127.8806),
                    ScheduleItem(time: time(day(1), 14), title: tr("古宇利島ドライブ", "Drive to Kouri Island", "고우리섬 드라이브"), location: tr("古宇利大橋", "Kouri Bridge", "고우리 대교"), latitude: 26.693, longitude: 128.017),
                    ScheduleItem(time: time(day(1), 17, 30), title: tr("サンセットビーチ", "Sunset at the beach", "선셋 비치"), location: tr("瀬底ビーチ", "Sesoko Beach", "세소코 비치"), latitude: 26.646, longitude: 127.854)
                ]),
                DaySchedule(dayNumber: 3, date: day(2), scheduleItems: [
                    ScheduleItem(time: time(day(2), 9, 30), title: tr("シュノーケリング", "Snorkeling", "스노클링"), location: tr("青の洞窟", "Blue Cave", "푸른 동굴"), latitude: 26.444, longitude: 127.77, cost: 9000),
                    ScheduleItem(time: time(day(2), 15), title: tr("首里城", "Shuri Castle", "슈리성"), location: tr("首里城公園", "Shurijo Castle Park", "슈리성 공원"), latitude: 26.217, longitude: 127.7195, cost: 800),
                    ScheduleItem(time: time(day(2), 19), title: tr("居酒屋で泡盛", "Awamori at an izakaya", "이자카야에서 아와모리"), location: tr("那覇・栄町", "Sakaemachi, Naha", "나하 사카에마치"), latitude: 26.2214, longitude: 127.702, cost: 6000)
                ]),
                DaySchedule(dayNumber: 4, date: day(3), scheduleItems: [
                    ScheduleItem(time: time(day(3), 10), title: tr("お土産を買う", "Souvenir shopping", "기념품 쇼핑"), location: tr("牧志公設市場", "Makishi Public Market", "마키시 공설시장"), latitude: 26.2144, longitude: 127.6905),
                    ScheduleItem(time: time(day(3), 11, 30), title: tr("レンタカーを返す", "Return the rental car", "렌터카 반납"), location: tr("那覇空港", "Naha Airport", "나하 공항"), latitude: 26.2066, longitude: 127.6465),
                    ScheduleItem(time: time(day(3), 13, 20), title: tr("那覇空港を出発", "Leave Naha Airport", "나하 공항 출발"), location: tr("那覇空港", "Naha Airport", "나하 공항"), latitude: 26.2066, longitude: 127.6465)
                ])
            ],
            packingItems: [
                PackingItem(name: tr("水着", "Swimsuit", "수영복"), isChecked: true), PackingItem(name: tr("日焼け止め", "Sunscreen", "선크림"), isChecked: true),
                PackingItem(name: tr("サングラス", "Sunglasses", "선글라스"), isChecked: true), PackingItem(name: tr("充電器", "Charger", "충전기")), PackingItem(name: tr("免許証", "Driver's license", "운전면허증")),
                PackingItem(name: tr("サンダル", "Sandals", "샌들")), PackingItem(name: tr("ラッシュガード", "Rash guard", "래시가드")),
                PackingItem(name: tr("紅いもタルト", "Purple sweet potato tarts", "자색고구마 타르트"), kind: .souvenir, recipient: tr("職場", "Office", "회사")),
                PackingItem(name: tr("ちんすこう", "Chinsuko cookies", "친스코 과자"), kind: .souvenir, recipient: tr("職場", "Office", "회사")),
                PackingItem(name: tr("泡盛", "Awamori", "아와모리"), kind: .souvenir, recipient: tr("父", "Dad", "아빠")),
                PackingItem(name: tr("シーサーの置物", "Shisa figurine", "시사 장식품"), kind: .souvenir, recipient: tr("母", "Mom", "엄마")),
                PackingItem(name: tr("ジンベエザメを見る", "See the whale sharks", "고래상어 보기"), isChecked: true, kind: .wish),
                PackingItem(name: tr("青の洞窟でシュノーケリング", "Snorkel in the Blue Cave", "푸른 동굴에서 스노클링"), kind: .wish),
                PackingItem(name: tr("ブルーシールのアイス", "Blue Seal ice cream", "블루실 아이스크림"), kind: .wish)
            ],
            reservations: [
                // 行程の予定と同じものは予約とつなぐ（つながないと、費用の画面で予約の金額を2重に数える）
                Reservation(id: "demo-okinawa-ana993", kind: .flight, title: tr("ANA 993便", "ANA Flight 993", "ANA 993편"), date: time(day(0), 7), confirmationNumber: "8K2M4Q",
                            transportNumber: "NH993", departurePlace: tr("羽田", "Haneda", "하네다"), arrivalPlace: tr("那覇", "Naha", "나하"),
                            arrivalDate: time(day(0), 9, 45), seat: "23A", cost: 24800),
                Reservation(id: "demo-okinawa-hotel", kind: .hotel, title: tr("ハレクラニ沖縄", "Halekulani Okinawa", "할레쿨라니 오키나와"), date: time(day(0), 15), confirmationNumber: "HK-58213",
                            endDate: time(day(3), 11), cost: 96000),
                Reservation(id: "demo-okinawa-car", kind: .rentalCar, title: tr("OTSレンタカー", "OTS Rent-a-Car", "OTS 렌터카"), date: time(day(0), 10, 30), confirmationNumber: "R2611-0482",
                            endDate: time(day(3), 11, 30), cost: 18000),
                Reservation(kind: .flight, title: tr("ANA 998便", "ANA Flight 998", "ANA 998편"), date: time(day(3), 13, 20), confirmationNumber: "8K2M4Q",
                            transportNumber: "NH998", departurePlace: tr("那覇", "Naha", "나하"), arrivalPlace: tr("羽田", "Haneda", "하네다"),
                            arrivalDate: time(day(3), 15, 45), seat: "23A", cost: 23900)
            ],
            memos: [TripMemo(title: "Wi-Fi", body: tr("ホテルのWi-Fiはフロントでパスワードをもらう", "Get the hotel Wi-Fi password at the front desk", "호텔 Wi-Fi 비밀번호는 프런트에서 받기")),
                    TripMemo(title: tr("集合", "Meetup", "집합"), body: tr("羽田 第2ターミナル 出発ロビー 6:30", "Haneda Terminal 2, departure lobby, 6:30", "하네다 제2터미널 출발 로비 6:30"))])
        let kyoto = TravelPlan(
            id: "demo-kyoto", title: tr("京都 紅葉めぐり", "Kyoto Fall Colors", "교토 단풍 여행"), startDate: day(18), endDate: day(19), destination: tr("京都", "Kyoto", "교토"),
            latitude: 35.0116, longitude: 135.7681, localImageFileName: cover("kyoto_cover"),
            cardColor: Color(red: 0.86, green: 0.36, blue: 0.22), userId: userId,
            daySchedules: [DaySchedule(dayNumber: 1, date: day(18), scheduleItems: [
                ScheduleItem(time: time(day(18), 8), title: tr("新幹線で京都へ", "Shinkansen to Kyoto", "신칸센으로 교토"), location: tr("東京駅", "Tokyo Station", "도쿄역"), cost: 14170),
                ScheduleItem(time: time(day(18), 11), title: tr("清水寺", "Kiyomizu-dera", "기요미즈데라"), location: tr("清水寺", "Kiyomizu-dera", "기요미즈데라"), cost: 500),
                ScheduleItem(time: time(day(18), 13), title: tr("湯豆腐ランチ", "Yudofu lunch", "유도후 점심"), location: tr("南禅寺 順正", "Nanzenji Junsei", "난젠지 준세이"), cost: 3300),
                ScheduleItem(time: time(day(18), 15), title: tr("永観堂の紅葉", "Autumn leaves at Eikando", "에이칸도 단풍"), location: tr("永観堂", "Eikando", "에이칸도"), cost: 1000)
            ]), DaySchedule(dayNumber: 2, date: day(19), scheduleItems: [
                ScheduleItem(time: time(day(19), 9), title: tr("嵐山の竹林", "Arashiyama Bamboo Grove", "아라시야마 대나무숲"), location: tr("竹林の小径", "Bamboo Forest Path", "대나무숲 오솔길")),
                ScheduleItem(time: time(day(19), 12), title: tr("金閣寺", "Kinkaku-ji", "금각사"), location: tr("鹿苑寺", "Rokuon-ji", "로쿠온지"), cost: 500),
                ScheduleItem(time: time(day(19), 17), title: tr("新幹線で東京へ", "Shinkansen to Tokyo", "신칸센으로 도쿄"), location: tr("京都駅", "Kyoto Station", "교토역"), cost: 14170)
            ])],
            packingItems: [PackingItem(name: tr("カメラ", "Camera", "카메라")), PackingItem(name: tr("歩きやすい靴", "Comfortable shoes", "편한 신발")), PackingItem(name: tr("八ツ橋", "Yatsuhashi sweets", "야츠하시"), kind: .souvenir, recipient: tr("職場", "Office", "회사"))])
        let sapporo = TravelPlan(
            id: "demo-sapporo", title: tr("札幌 雪まつり", "Sapporo Snow Festival", "삿포로 눈축제"), startDate: day(-40), endDate: day(-38), destination: tr("札幌", "Sapporo", "삿포로"),
            latitude: 43.0618, longitude: 141.3545, localImageFileName: cover("sapporo_cover"),
            cardColor: Color(red: 0.35, green: 0.45, blue: 0.75), userId: userId,
            daySchedules: [DaySchedule(dayNumber: 1, date: day(-40), scheduleItems: [
                ScheduleItem(time: time(day(-40), 12), title: tr("大通公園", "Odori Park", "오도리 공원"), location: tr("大通公園", "Odori Park", "오도리 공원")),
                ScheduleItem(time: time(day(-40), 18), title: tr("スープカレー", "Soup curry", "수프카레"), location: tr("すすきの", "Susukino", "스스키노"), cost: 1600)
            ])])
        let osaka = TravelPlan(
            id: "demo-osaka", title: tr("大阪 食べ歩き", "Osaka Food Trip", "오사카 먹방 여행"), startDate: day(-75), endDate: day(-74), destination: tr("大阪", "Osaka", "오사카"),
            latitude: 34.6687, longitude: 135.5013, localImageFileName: cover("osaka_cover"),
            cardColor: Color(red: 0.9, green: 0.45, blue: 0.3), userId: userId,
            daySchedules: [DaySchedule(dayNumber: 1, date: day(-75), scheduleItems: [
                ScheduleItem(time: time(day(-75), 12), title: tr("道頓堀でたこ焼き", "Takoyaki in Dotonbori", "도톤보리에서 타코야키"), location: tr("道頓堀", "Dotonbori", "도톤보리"), cost: 800)
            ])])
        let hakone = TravelPlan(
            id: "demo-hakone", title: tr("箱根 温泉旅行", "Hakone Hot Springs", "하코네 온천 여행"), startDate: day(45), endDate: day(46), destination: tr("箱根", "Hakone", "하코네"),
            latitude: 35.2324, longitude: 139.1069, localImageFileName: cover("hakone_cover"),
            cardColor: Color(red: 0.3, green: 0.6, blue: 0.55), userId: userId,
            daySchedules: [DaySchedule(dayNumber: 1, date: day(45), scheduleItems: [
                ScheduleItem(time: time(day(45), 10), title: tr("ロマンスカーで箱根へ", "Romancecar to Hakone", "로망스카로 하코네"), location: tr("新宿駅", "Shinjuku Station", "신주쿠역"), cost: 2470),
                ScheduleItem(time: time(day(45), 15), title: tr("旅館にチェックイン", "Check in to the ryokan", "료칸 체크인"), location: tr("強羅", "Gora", "고라"), cost: 38000)
            ])])
        // 起動引数 `-TravoryDemoYearReplay` のときは、その年の終わった旅行を足す（年末のリプレイを見せるため。4.3）
        func pastTrip(_ id: String, _ title: String, _ start: Int, _ days: Int, _ lat: Double, _ lon: Double,
                      _ photo: String, _ cost: Double, _ color: Color) -> TravelPlan {
            TravelPlan(id: id, title: title, startDate: day(start), endDate: day(start + days - 1), destination: title,
                       latitude: lat, longitude: lon, localImageFileName: cover(photo), cardColor: color, userId: userId,
                       daySchedules: [DaySchedule(dayNumber: 1, date: day(start), scheduleItems: [
                           ScheduleItem(time: time(day(start), 11), title: title, cost: cost)])])
        }
        let replayTrips: [TravelPlan] = ProcessInfo.processInfo.arguments.contains("-TravoryDemoYearReplay") ? [
            pastTrip("demo-fuji", tr("富士山 河口湖", "Mt. Fuji & Lake Kawaguchi", "후지산 가와구치코"), -250, 2, 35.50, 138.76, "fuji_1", 18000, .blue),
            pastTrip("demo-arashiyama", tr("京都 嵐山の春", "Spring in Arashiyama", "교토 아라시야마의 봄"), -230, 3, 35.01, 135.68, "p_arashiyama", 42000, .pink),
            pastTrip("demo-okinawa-summer", tr("沖縄 夏休み", "Okinawa Summer Break", "오키나와 여름휴가"), -140, 5, 26.69, 127.88, "p_churaumi", 95000, .teal),
            pastTrip("demo-kamakura", tr("鎌倉 日帰り", "Kamakura Day Trip", "가마쿠라 당일치기"), -110, 1, 35.32, 139.55, "kamakura", 6000, .green),
            pastTrip("demo-oirase", tr("青森 奥入瀬渓流", "Oirase Gorge, Aomori", "아오모리 오이라세 계류"), -60, 3, 40.57, 140.95, "oirase_1", 54000, .orange),
            pastTrip("demo-eikando", tr("京都 永観堂の紅葉", "Kyoto Autumn Leaves", "교토 에이칸도 단풍"), -25, 2, 35.01, 135.79, "p_eikando", 30000, .red)
        ] : []
        // 起動引数 `-TravoryDemoShared` のときは、沖縄を「ゆい」と2人で共有している旅行にする
        // （SNS の紹介画像用。2人で編集・持ち物の「みんなの」と「自分の」・割り勘と精算を見せる）
        let okinawaPlan = ProcessInfo.processInfo.arguments.contains("-TravoryDemoShared")
            ? sharedOkinawa(okinawa, userId: userId, date: day(0)) : okinawa
        for plan in [okinawaPlan, kyoto, sapporo, osaka, hakone] + replayTrips { _ = TravelPlanEntity.create(from: plan, context: context) }
        // 旅の思い出は、起動のたびにはじめから作る（前に撮ったときの文字やテンプレートが残らないように）
        for plan in [okinawa, kyoto, sapporo, osaka, hakone] {
            for kind in MemoryKind.allCases { MemoryStore.delete(planId: plan.id ?? "", kind: kind) }
        }
        // 旅行計画なしで作ったもの（3.8）も、撮るたびに消す
        for memory in FreeMemoryStore.all() { FreeMemoryStore.delete(id: memory.id) }

        let plans = [
            Plan(title: tr("鎌倉さんぽ", "Weekend Day Trip", "주말 당일치기"), startDate: day(5), endDate: day(5), places: [],
                 cardColor: Color(red: 0.2, green: 0.65, blue: 0.5), localImageFileName: cover("kamakura"),
                 userId: userId, planType: .outing, time: time(day(5), 10),
                 scheduleItems: [PlanScheduleItem(time: time(day(5), 10), title: tr("鎌倉大仏", "Old town walk", "구시가지 산책")),
                                 PlanScheduleItem(time: time(day(5), 12), title: tr("しらす丼", "Seafood lunch", "해산물 점심")),
                                 PlanScheduleItem(time: time(day(5), 14), title: tr("江ノ島", "Island lookout", "섬 전망대"))]),
            Plan(title: tr("友達とカフェ", "Coffee with friends", "친구와 카페"), startDate: day(8), endDate: day(8), places: [],
                 cardColor: Color(red: 0.75, green: 0.5, blue: 0.35), localImageFileName: cover("cafe"),
                 userId: userId, planType: .outing, time: time(day(8), 14)),
            Plan(title: tr("お寿司ディナー", "Sushi dinner", "초밥 저녁"), startDate: day(12), endDate: day(12), places: [],
                 cardColor: Color(red: 0.85, green: 0.35, blue: 0.4), localImageFileName: cover("sushi"),
                 userId: userId, planType: .outing, time: time(day(12), 19)),
            Plan(title: tr("映画", "Movie", "영화"), startDate: day(2), endDate: day(2), places: [],
                 cardColor: Color(red: 0.6, green: 0.4, blue: 0.8), userId: userId, planType: .outing, time: time(day(2), 19)),
            Plan(title: tr("歯医者", "Dentist", "치과"), startDate: day(1), endDate: day(1), places: [],
                 cardColor: Color(red: 0.9, green: 0.55, blue: 0.2), userId: userId, planType: .daily, time: time(day(1), 16, 30)),
            Plan(title: tr("美容院", "Haircut", "미용실"), startDate: day(6), endDate: day(6), places: [],
                 cardColor: Color(red: 0.95, green: 0.5, blue: 0.6), userId: userId, planType: .daily, time: time(day(6), 11)),
            Plan(title: tr("ジム", "Gym", "헬스장"), startDate: day(0), endDate: day(0), places: [],
                 cardColor: Color(red: 0.3, green: 0.6, blue: 0.9), userId: userId, planType: .daily, time: time(day(0), 20))
        ]
        for plan in plans { _ = PlanEntity.create(from: plan, context: context) }

        // 今月の前半にも、こなした予定を並べる（カレンダーが使っている感じになるように）
        let past: [(Int, String, PlanType, Int, Color)] = [
            (-21, tr("ジム", "Gym", "헬스장"), .daily, 20, Color(red: 0.3, green: 0.6, blue: 0.9)), (-19, tr("ランチ会", "Team lunch", "점심 모임"), .outing, 12, Color(red: 0.95, green: 0.6, blue: 0.3)),
            (-17, tr("歯医者", "Dentist", "치과"), .daily, 16, Color(red: 0.9, green: 0.55, blue: 0.2)), (-14, tr("ジム", "Gym", "헬스장"), .daily, 20, Color(red: 0.3, green: 0.6, blue: 0.9)),
            (-13, tr("高尾山ハイキング", "Hiking", "등산"), .outing, 8, Color(red: 0.2, green: 0.65, blue: 0.5)), (-11, tr("飲み会", "Drinks", "술자리"), .outing, 19, Color(red: 0.85, green: 0.35, blue: 0.4)),
            (-9, tr("美術館", "Art museum", "미술관"), .outing, 13, Color(red: 0.6, green: 0.4, blue: 0.8)), (-7, tr("ジム", "Gym", "헬스장"), .daily, 20, Color(red: 0.3, green: 0.6, blue: 0.9)),
            (-6, tr("誕生日会", "Birthday party", "생일 파티"), .outing, 18, Color(red: 0.95, green: 0.5, blue: 0.6)), (-4, tr("買い物", "Shopping", "쇼핑"), .daily, 15, Color(red: 0.75, green: 0.5, blue: 0.35)),
            (-2, tr("ヨガ", "Yoga", "요가"), .daily, 9, Color(red: 0.4, green: 0.7, blue: 0.6)), (-1, tr("旅行の準備", "Pack for the trip", "여행 준비"), .daily, 21, Color(red: 0.16, green: 0.55, blue: 0.85))
        ]
        for item in past {
            let plan = Plan(title: item.1, startDate: day(item.0), endDate: day(item.0), places: [], cardColor: item.4,
                            userId: userId, planType: item.2, time: time(day(item.0), item.3), isCompleted: true)
            _ = PlanEntity.create(from: plan, context: context)
        }

        let places = [
            VisitedPlace(id: "demo-p1", title: tr("沖縄美ら海水族館", "Okinawa Churaumi Aquarium", "오키나와 추라우미 수족관"), notes: tr("ジンベエザメが目の前を泳いでいた", "A whale shark swam right past us", "고래상어가 눈앞에서 헤엄쳤어요"), latitude: 26.6943, longitude: 127.8779,
                         visitedAt: day(-200), localPhotoFileName: cover("p_churaumi"),
                         address: tr("沖縄県国頭郡本部町石川424", "424 Ishikawa, Motobu, Okinawa", "오키나와현 모토부정 이시카와 424"), categoryId: "sightseeing", userId: userId),
            VisitedPlace(id: "demo-p2", title: tr("ブルーボトルコーヒー 清澄白河", "Blue Bottle Coffee Kiyosumi", "블루보틀 기요스미시라카와"), notes: tr("カフェラテがおいしい", "Great café latte", "카페라테가 맛있어요"), latitude: 35.6802, longitude: 139.7996,
                         visitedAt: day(-30), localPhotoFileName: cover("p_cafe"),
                         address: tr("東京都江東区平野1-4-8", "1-4-8 Hirano, Koto, Tokyo", "도쿄도 고토구 히라노 1-4-8"), categoryId: "restaurant", userId: userId),
            VisitedPlace(id: "demo-p3", title: tr("伏見稲荷大社", "Fushimi Inari Taisha", "후시미 이나리 신사"), latitude: 34.9671, longitude: 135.7727,
                         visitedAt: day(-90), localPhotoFileName: cover("p_inari"),
                         address: tr("京都府京都市伏見区深草藪之内町68", "68 Fukakusa Yabunouchicho, Fushimi, Kyoto", "교토부 교토시 후시미구 후카쿠사 야부노우치초 68"), categoryId: "sightseeing", userId: userId),
            VisitedPlace(id: "demo-p5", title: tr("道頓堀", "Dotonbori", "도톤보리"), latitude: 34.6687, longitude: 135.5013,
                         visitedAt: day(-75), localPhotoFileName: cover("p_dotonbori"),
                         address: tr("大阪府大阪市中央区道頓堀", "Dotonbori, Chuo, Osaka", "오사카부 오사카시 주오구 도톤보리"), categoryId: "sightseeing", userId: userId),
            VisitedPlace(id: "demo-p4", title: tr("一蘭 渋谷店", "Ichiran Shibuya", "이치란 시부야점"), notes: tr("友達のおすすめ", "A friend's pick", "친구 추천"), latitude: 35.6614, longitude: 139.7011,
                         localPhotoFileName: cover("p_ramen"),
                         address: tr("東京都渋谷区神南1-22-7", "1-22-7 Jinnan, Shibuya, Tokyo", "도쿄도 시부야구 진난 1-22-7"), categoryId: "restaurant", userId: userId),
            VisitedPlace(id: "demo-p6", title: tr("嵐山 竹林の小径", "Arashiyama Bamboo Grove", "아라시야마 대나무숲"), latitude: 35.0170, longitude: 135.6713,
                         localPhotoFileName: cover("p_arashiyama"),
                         address: tr("京都府京都市右京区嵯峨天龍寺芒ノ馬場町", "Sagatenryuji, Ukyo, Kyoto", "교토부 교토시 우쿄구 사가텐류지"), categoryId: "sightseeing", userId: userId),
            VisitedPlace(id: "demo-p7", title: tr("河口湖から見る富士山", "Mt. Fuji from Lake Kawaguchi", "가와구치코에서 보는 후지산"), latitude: 35.5163, longitude: 138.7519,
                         localPhotoFileName: cover("p_fuji"),
                         address: tr("山梨県南都留郡富士河口湖町", "Fujikawaguchiko, Yamanashi", "야마나시현 후지카와구치코마치"), categoryId: "sightseeing", userId: userId),
            VisitedPlace(id: "demo-p8", title: tr("永観堂", "Eikando", "에이칸도"), notes: tr("紅葉のライトアップ", "Autumn light-up", "단풍 라이트업"), latitude: 35.0145, longitude: 135.7942,
                         localPhotoFileName: cover("p_eikando"),
                         address: tr("京都府京都市左京区永観堂町48", "48 Eikandocho, Sakyo, Kyoto", "교토부 교토시 사쿄구 에이칸도초 48"), categoryId: "sightseeing", userId: userId),
            VisitedPlace(id: "demo-p9", title: tr("ハレクラニ沖縄", "Halekulani Okinawa", "할레쿨라니 오키나와"), latitude: 26.4920, longitude: 127.8540,
                         localPhotoFileName: cover("p_resort"),
                         address: tr("沖縄県国頭郡恩納村名嘉真1967-1", "1967-1 Nakama, Onna, Okinawa", "오키나와현 온나손 나카마 1967-1"), categoryId: "hotel", userId: userId),
            VisitedPlace(id: "demo-p10", title: tr("首里城公園", "Shurijo Castle Park", "슈리성 공원"), latitude: 26.2170, longitude: 127.7195,
                         localPhotoFileName: cover("p_shuri"),
                         address: tr("沖縄県那覇市首里金城町1-2", "1-2 Shurikinjocho, Naha, Okinawa", "오키나와현 나하시 슈리킨조초 1-2"), categoryId: "sightseeing", userId: userId)
        ]
        for place in places { _ = VisitedPlaceEntity.create(from: place, context: context) }

        CoreDataManager.shared.saveContext()
        seedAlbums(userId: userId, context: context)
    }

    /// 沖縄の見本を、2人（わたし・ゆい）で共有している旅行にする
    private static func sharedOkinawa(_ base: TravelPlan, userId: String, date: Date) -> TravelPlan {
        let friend = "demo-friend-yui"
        var plan = base
        plan.isShared = true
        plan.shareCode = "OKNW26"
        plan.sharedWith = [userId, friend]
        plan.ownerId = userId
        plan.lastEditedBy = friend
        SharedMemberNameStore.save([userId: tr("わたし", "Me", "나"), friend: tr("ゆい", "Emma", "지수")], planId: base.id ?? "demo-okinawa")

        // 持ち物：みんなで分け合う物（だれが持っていくか）と、自分だけの物
        plan.packingItems = [
            PackingItem(name: tr("日焼け止め", "Sunscreen", "선크림"), isChecked: true, assigneeId: friend),
            PackingItem(name: tr("モバイルバッテリー", "Power bank", "보조배터리"), assigneeId: userId),
            PackingItem(name: tr("レジャーシート", "Picnic blanket", "돗자리"), assigneeId: friend),
            PackingItem(name: tr("虫よけスプレー", "Bug spray", "모기 퇴치 스프레이")),
            PackingItem(name: tr("水着", "Swimsuit", "수영복"), isChecked: true, ownerId: userId),
            PackingItem(name: tr("サングラス", "Sunglasses", "선글라스"), isChecked: true, ownerId: userId),
            PackingItem(name: tr("免許証", "Driver's license", "운전면허증"), ownerId: userId),
            PackingItem(name: tr("ラッシュガード", "Rash guard", "래시가드"), ownerId: userId),
            PackingItem(name: tr("サンダル", "Sandals", "샌들"), ownerId: userId),
            PackingItem(name: tr("紅いもタルト", "Purple sweet potato tarts", "자색고구마 타르트"), kind: .souvenir, recipient: tr("職場", "Office", "회사"), ownerId: userId),
            PackingItem(name: tr("ちんすこう", "Chinsuko cookies", "친스코 과자"), kind: .souvenir, recipient: tr("職場", "Office", "회사"), ownerId: userId),
            PackingItem(name: tr("泡盛", "Awamori", "아와모리"), kind: .souvenir, recipient: tr("父", "Dad", "아빠"), ownerId: userId),
            PackingItem(name: tr("シーサーの置物", "Shisa figurine", "시사 장식품"), kind: .souvenir, recipient: tr("母", "Mom", "엄마"), ownerId: userId),
            PackingItem(name: tr("ジンベエザメを見る", "See the whale sharks", "고래상어 보기"), isChecked: true, kind: .wish),
            PackingItem(name: tr("青の洞窟でシュノーケリング", "Snorkel in the Blue Cave", "푸른 동굴에서 스노클링"), kind: .wish),
            PackingItem(name: tr("ブルーシールのアイス", "Blue Seal ice cream", "블루실 아이스크림"), kind: .wish)
        ]

        // 割り勘：だれが払ったか（決めていない人は全員で割る）
        let payers: [String: String] = [tr("羽田空港を出発", "Leave Haneda Airport", "하네다 공항 출발"): userId, tr("レンタカーを借りる", "Pick up the rental car", "렌터카 픽업"): friend,
                                        tr("ホテルにチェックイン", "Check in to the hotel", "호텔 체크인"): userId,
                                        tr("国際通りで沖縄そば", "Okinawa soba on Kokusai Street", "국제거리에서 오키나와 소바"): friend, tr("海を見ながら夕食", "Dinner by the ocean", "바다를 보며 저녁"): userId,
                                        tr("美ら海水族館", "Churaumi Aquarium", "추라우미 수족관"): friend, tr("シュノーケリング", "Snorkeling", "스노클링"): userId,
                                        tr("首里城", "Shuri Castle", "슈리성"): friend, tr("居酒屋で泡盛", "Awamori at an izakaya", "이자카야에서 아와모리"): friend]
        for d in plan.daySchedules.indices {
            for i in plan.daySchedules[d].scheduleItems.indices {
                if let payer = payers[plan.daySchedules[d].scheduleItems[i].title] {
                    plan.daySchedules[d].scheduleItems[i].paidBy = payer
                }
            }
        }
        for i in plan.reservations.indices {
            switch plan.reservations[i].id {
            case "demo-okinawa-hotel": plan.reservations[i].paidBy = userId
            case "demo-okinawa-car": plan.reservations[i].paidBy = friend
            default: plan.reservations[i].paidBy = userId
            }
        }
        plan.split.expenses = [
            TripExpense(title: tr("レンタカーのガソリン", "Gas for the rental car", "렌터카 기름값"), amount: 3200, date: date, paidBy: friend),
            TripExpense(title: tr("ブルーシールのアイス", "Blue Seal ice cream", "블루실 아이스크림"), amount: 1100, date: date, paidBy: userId)
        ]
        return plan
    }

    /// 見本の写真（`-TravoryDemoPhotosDir` のフォルダの `<名前>.jpg`）
    static func demoImage(_ name: String) -> UIImage? {
        guard let directory = UserDefaults.standard.string(forKey: "TravoryDemoPhotosDir"), !directory.isEmpty else { return nil }
        return UIImage(contentsOfFile: (directory as NSString).appendingPathComponent("\(name).jpg"))
    }

    /// 思い出タブの表紙を確かめるためのアルバム（3.8）。写真1〜4枚のアルバムと、写真の入ったフォトマップ。
    /// 写真は色の帯を描いた絵（実際の写真は使わない）
    private static func seedAlbums(userId: String, context: NSManagedObjectContext) {
        let palette: [(UIColor, UIColor)] = [
            (.systemTeal, .systemBlue), (.systemOrange, .systemPink), (.systemGreen, .systemTeal),
            (.systemIndigo, .systemPurple), (.systemYellow, .systemOrange), (.systemBlue, .systemIndigo)
        ]
        func photo(_ index: Int) -> UIImage {
            let colors = palette[index % palette.count]
            return UIGraphicsImageRenderer(size: CGSize(width: 600, height: 450)).image { ctx in
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: [colors.0.cgColor, colors.1.cgColor] as CFArray, locations: [0, 1])!
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 600, y: 450), options: [])
                UIColor.white.withAlphaComponent(0.35).setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: 380, y: 60, width: 120, height: 120))
            }
        }

        // 国の地図は、その人の国のもの（英語でアメリカなら、アメリカ地図。韓国語なら韓国地図。4.2）
        let home = AlbumType.homeMap
        let japan = Album(id: "demo-japan", title: home.title, coverColor: home.coverColor,
                          icon: home.icon, isDefaultAlbum: true, type: home, userId: userId)
        _ = AlbumEntity.create(from: japan, context: context)
        let manager = AlbumManager.shared

        // 写真があるときは、旅行のアルバムに本物らしい写真を入れる。無ければ色の帯の見本
        if demoImage("a_sap1") != nil {
            let samples: [(id: String, title: String, planId: String?, photos: [String])] = [
                ("demo-a1", tr("札幌 雪まつり", "Sapporo Snow Festival", "삿포로 눈축제"), "demo-sapporo", ["sapporo_cover", "a_sap1", "a_sap2", "a_sap3", "a_sap4"]),
                ("demo-a2", tr("大阪 食べ歩き", "Osaka Food Trip", "오사카 먹방 여행"), "demo-osaka", ["osaka_cover", "p_dotonbori", "j_tokyo"]),
                ("demo-a3", tr("京都 2025秋", "Kyoto, Fall 2025", "교토 2025 가을"), nil, ["p_eikando", "p_inari", "p_arashiyama", "kyoto_cover"]),
                ("demo-a4", tr("カフェめぐり", "Café Hopping", "카페 투어"), nil, ["p_cafe", "cafe"])
            ]
            for (index, sample) in samples.enumerated() {
                let album = Album(id: sample.id, title: sample.title, coverColor: palette[index].0.swiftUIColor,
                                  icon: "photo.on.rectangle.angled", travelPlanId: sample.planId,
                                  type: sample.planId == nil ? .custom : .travel, userId: userId)
                _ = AlbumEntity.create(from: album, context: context)
            }
            CoreDataManager.shared.saveContext()
            for sample in samples { manager.addPhotos(sample.photos.compactMap(demoImage), to: sample.id) }
            let prefectures: [(Prefecture, String)] = [(.hokkaido, "sapporo_cover"), (.tokyo, "j_tokyo"), (.kyoto, "kyoto_cover"),
                                                       (.osaka, "osaka_cover"), (.kanagawa, "j_kanagawa"), (.yamanashi, "j_yamanashi"),
                                                       (.okinawa, "j_okinawa"), (.shizuoka, "hakone_cover")]
            if let map = home.regionMap {
                // アメリカ地図・韓国地図にも、行ったところの写真を入れておく
                let regions: [(String, String)] = map.id == "KR"
                    ? [("KR-11", "j_tokyo2"), ("KR-26", "j_okinawa"), ("KR-42", "a_sap1"), ("KR-47", "oirase_1"),
                       ("KR-46", "aoiike_1"), ("KR-41", "cafe")]
                    : [("US-CA", "j_okinawa"), ("US-WA", "aoiike_1"), ("US-OR", "oirase_1"), ("US-CO", "a_sap1"),
                       ("US-MN", "a_sap3"), ("US-NY", "j_tokyo2"), ("US-FL", "p_resort"), ("US-NV", "hakone_cover"),
                       ("US-WY", "sapporo_cover"), ("US-IL", "cafe")]
                // 紹介動画用：あとから1か所足したところ（起動引数 `-TravoryDemoAddRegion US-HI:roll_05`）
                let extra = UserDefaults.standard.string(forKey: "TravoryDemoAddRegion")?.split(separator: ":").map(String.init)
                for (code, name) in regions + (extra?.count == 2 ? [(extra![0], extra![1])] : []) {
                    if let image = demoImage(name) { _ = manager.addPhotoMapPhotos([image], area: .region(code), to: japan.id) }
                }
                return
            }
            for (prefecture, name) in prefectures {
                if let image = demoImage(name) { _ = manager.addJapanPhotos([image], prefecture: prefecture, to: japan.id) }
            }
            return
        }

        let samples: [(String, Int)] = [("demo-a1", 1), ("demo-a2", 2), ("demo-a3", 3), ("demo-a4", 5)]
        for (index, sample) in samples.enumerated() {
            let album = Album(id: sample.0, title: "写真\(sample.1)枚のアルバム", coverColor: palette[index].0.swiftUIColor,
                              icon: "photo.on.rectangle.angled", type: .custom, userId: userId)
            _ = AlbumEntity.create(from: album, context: context)
        }
        CoreDataManager.shared.saveContext()

        for sample in samples {
            manager.addPhotos((0..<sample.1).map { photo($0 + sample.1) }, to: sample.0)
        }
        for (index, prefecture) in [Prefecture.hokkaido, .tokyo, .kyoto, .osaka, .fukuoka, .okinawa, .nagano].enumerated() {
            _ = manager.addJapanPhotos([photo(index)], prefecture: prefecture, to: japan.id)
        }
    }
}

private extension UIColor {
    var swiftUIColor: Color { Color(self) }
}
#endif
