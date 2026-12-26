import Foundation
import SwiftUI
import WeatherKit
import MapKit
import CoreLocation
import UIKit

// 旅行計画の詳細のうち、時間帯の案内・共有の同期・天気の取得（4.4.1 で `TravelPlanDetailView.swift` から分けた。中身は同じ）
extension TravelPlanDetailView {

    // MARK: - Helper Methods

    /// 画面の下に短く出して自動で消す。
    /// 保存できたことを伝えるだけなので、閉じる操作は要らない
    func showToast(_ message: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            toastMessage = message
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation(.easeInOut(duration: 0.25)) {
                if toastMessage == message { toastMessage = nil }
            }
        }
    }

    // MARK: - 現地の時刻に合わせる案内
    //
    // 日本時間で入った予定を、現地の時刻に合わせるかを聞く。
    // - 旅行中で端末が海外の時計なら、いまいる場所に合わせる（目的地の座標が無くても出せる。3.0）。
    //   「当日海外で見返したら日本の時刻のままだった」というご要望から
    // - それ以外は、目的地が海外なら目的地に合わせる（2.7 より前に入れた予定のため）
    // 直し方は2つあり、例の時刻を出して選んでもらう。メニューの奥ではなくタイムラインの上で聞く

    struct LocalTimeSuggestion {
        let zone: TimeZone
        let days: Set<Int>
        let items: [ScheduleItem]
        /// いまいる場所に合わせるか（目的地に合わせるか）
        let isTraveling: Bool
        /// 「このまま」で閉じたことを覚える鍵
        let dismissKey: String
    }

    func localTimeSuggestion(_ plan: TravelPlan) -> LocalTimeSuggestion? {
        guard let planId = plan.id else { return nil }
        let now = Date()
        let traveling: (zone: TimeZone, today: Int)? = {
            guard ScheduleClock.isForeign(.current, at: now), let today = plan.dayNumber(on: now) else { return nil }
            return (.current, today)
        }()

        let suggestion: LocalTimeSuggestion
        if let traveling {
            let days = Set(traveling.today...max(traveling.today, tripDuration))
            suggestion = LocalTimeSuggestion(
                zone: traveling.zone, days: days,
                items: plan.japanTimeItems(onDays: days, notIn: traveling.zone),
                isTraveling: true, dismissKey: "\(planId)|\(traveling.zone.identifier)")
        } else if let zone = destinationTimeZone, ScheduleClock.isForeign(zone, at: plan.startDate) {
            let days = Set(1...max(1, tripDuration))
            // 2.9 までと同じ鍵（閉じたものをもう一度出さない）
            suggestion = LocalTimeSuggestion(
                zone: zone, days: days, items: plan.japanTimeItems(onDays: days, notIn: zone),
                isTraveling: false, dismissKey: planId)
        } else {
            return nil
        }
        guard !suggestion.items.isEmpty, !dismissedLocalTimeBannerIDs.contains(suggestion.dismissKey) else { return nil }
        return suggestion
    }

    var dismissedLocalTimeBannerIDs: Set<String> {
        Set(dismissedLocalTimeBanners.split(separator: ",").map(String.init))
    }

    func dismissLocalTimeBanner(_ key: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            dismissedLocalTimeBanners = dismissedLocalTimeBannerIDs.union([key]).sorted().joined(separator: ",")
        }
    }

    func localTimeBanner(plan: TravelPlan, suggestion: LocalTimeSuggestion) -> some View {
        let city = ScheduleClock.cityName(of: suggestion.zone)
        let sample = suggestion.items.first
        func example(_ mode: ScheduleZoneConversion) -> String {
            guard let sample else { return "" }
            let converted = sample.converted(to: suggestion.zone, mode: mode)
            return "\(sample.timeText) → \(converted.dayShiftLabel.map { "\($0) " } ?? "")\(converted.timeText)"
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "globe.asia.australia.fill")
                    .font(.system(size: 18))
                    .foregroundColor(scheduleAccentColor)

                VStack(alignment: .leading, spacing: 4) {
                    Text(ScheduleClock.referenceIsJapan
                         ? String(localized: "予定が日本時間で入っています（\(suggestion.items.count)件）")
                         : String(localized: "予定が\(ScheduleClock.referenceClockName)で入っています（\(suggestion.items.count)件）"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(accentColor)
                    Text(suggestion.isTraveling
                         ? String(localized: "いまいる場所（\(city)）の時刻に合わせますか？")
                         : String(localized: "現地（\(city)）の時刻に合わせますか？"))
                        .font(.caption)
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            localTimeOption(title: String(localized: "時刻の数字はそのまま、\(city)の時刻にする"),
                            detail: String(localized: "現地の時刻のつもりで入れていたとき（\(example(.keepWallClock))）"),
                            primary: true) {
                applyLocalTime(plan: plan, suggestion: suggestion, mode: .keepWallClock)
            }
            localTimeOption(title: String(localized: "同じ時刻の、\(city)の時計に直す"),
                            detail: ScheduleClock.referenceIsJapan
                                ? String(localized: "日本時間で正しく入れていたとき（\(example(.keepMoment))）")
                                : String(localized: "\(ScheduleClock.referenceClockName)で正しく入れていたとき（\(example(.keepMoment))）"),
                            primary: false) {
                applyLocalTime(plan: plan, suggestion: suggestion, mode: .keepMoment)
            }

            Button {
                dismissLocalTimeBanner(suggestion.dismissKey)
            } label: {
                Text("このままにする")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .fill(scheduleAccentColor.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large)
                .stroke(scheduleAccentColor.opacity(0.25), lineWidth: 1)
        )
        .transition(.opacity)
    }

    func localTimeOption(title: String, detail: String, primary: Bool,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(primary ? scheduleAccentColor : scheduleAccentColor.opacity(0.12))
            .foregroundColor(primary ? .white : scheduleAccentColor)
            .cornerRadius(AppRadius.medium)
        }
        .buttonStyle(PlainButtonStyle())
    }

    /// 日本時間で入った予定だけを直し、その日の時間帯も決める
    func applyLocalTime(plan: TravelPlan, suggestion: LocalTimeSuggestion, mode: ScheduleZoneConversion) {
        guard let userId = authVM.userId else { return }
        let updated = plan.settingTimeZone(suggestion.zone, onDays: suggestion.days, mode: mode,
                                           onlyFrom: ScheduleClock.referenceTimeZone)
        withAnimation(.easeInOut(duration: 0.2)) {
            viewModel.update(updated, userId: userId)
        }
        showToast(String(localized: "予定を\(ScheduleClock.cityName(of: suggestion.zone))の時刻にしました"))
    }

    // MARK: - 日の時間帯

    /// 時間帯の行を出すか。海外が関わる旅行だけ（国内旅行では出さない）
    func showsDayZoneRow(_ plan: TravelPlan) -> Bool {
        let now = Date()
        if let destinationTimeZone, ScheduleClock.isForeign(destinationTimeZone, at: plan.startDate) { return true }
        if ScheduleClock.isForeign(.current, at: now), plan.dayNumber(on: now) != nil { return true }
        return plan.daySchedules.contains { day in
            day.timeZone != nil || day.scheduleItems.contains { ScheduleClock.isForeign($0.timeZone, at: $0.time) }
        }
    }

    /// 「Day 4 の時間帯：パリ・日本より8時間遅い」。押すと決め直せる
    func dayZoneRow(plan: TravelPlan) -> some View {
        let zone = plan.dayTimeZone(selectedDay)
        return Button {
            showsTimeZoneSheet = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .font(.system(size: 13))
                    .foregroundColor(scheduleAccentColor)
                if let zone {
                    let offset = ScheduleClock.offsetFromJapanText(zone, at: plan.date(forDay: selectedDay))
                    Text("Day \(selectedDay) の時間帯：\(ScheduleClock.isForeign(zone, at: plan.date(forDay: selectedDay)) ? ScheduleClock.cityName(of: zone) : ScheduleClock.referenceName)\(offset.map { "・\($0)" } ?? "")")
                        .foregroundColor(accentColor)
                } else {
                    Text("Day \(selectedDay) の時間帯を決める")
                        .foregroundColor(themeManager.currentTheme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(themeManager.currentTheme.secondaryText.opacity(0.6))
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(scheduleAccentColor.opacity(0.06))
            )
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityHint("時間帯を決めたり、予定の時間帯をまとめて変えたりできます")
    }

    /// 起きる順に並べる。時間帯が違う予定が混ざっていても、実際の順になる
    func sortedScheduleItems(_ items: [ScheduleItem]) -> [ScheduleItem] {
        items.sorted(by: ScheduleItem.chronologically)
    }

    func dateRangeString(plan: TravelPlan) -> String {
        let formatter = DateFormatter.japanese
        formatter.dateFormat = AppLanguage.dateFormat("M/d", template: "Md")
        return "\(formatter.string(from: plan.startDate)) - \(formatter.string(from: plan.endDate))"
    }

    /// Day のタブの日付。「10月1日(木)」。曜日があると、旅行中にどの日か分かりやすい（ご要望から）
    func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter.japanese
        formatter.dateFormat = AppLanguage.dateFormat("M月d日(E)", template: "MMMdE")
        return formatter.string(from: date)
    }

    /// 「8/20 (木) — 8/22 (土)」の形。年は今年と違うときだけ添える
    func tripDateRange(plan: TravelPlan) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter.japanese
        let currentYear = calendar.component(.year, from: Date())
        let startYear = calendar.component(.year, from: plan.startDate)

        formatter.dateFormat = startYear == currentYear ? AppLanguage.dateFormat("M/d (E)", template: "MdE") : AppLanguage.dateFormat("yyyy/M/d (E)", template: "yMdE")
        let start = formatter.string(from: plan.startDate)

        guard !calendar.isDate(plan.startDate, inSameDayAs: plan.endDate) else { return start }

        formatter.dateFormat = AppLanguage.dateFormat("M/d (E)", template: "MdE")
        return "\(start) — \(formatter.string(from: plan.endDate))"
    }

    /// 出発前は残り日数、旅行中は何日目か。終わった旅行では出さない
    func tripCountdown(plan: TravelPlan) -> (caption: String, value: String)? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let start = calendar.startOfDay(for: plan.startDate)
        let end = calendar.startOfDay(for: plan.endDate)

        if today < start {
            let days = calendar.dayDifference(from: today, to: start)
            return (String(localized: "旅行まで"), days == 1 ? String(localized: "明日") : String(localized: "\(days)日"))
        }
        if today <= end {
            let elapsed = calendar.dayDifference(from: start, to: today)
            return (String(localized: "旅行中"), "Day \(elapsed + 1)")
        }
        return nil
    }

    /// 写真の右下に置く残り日数。半券に見立てている。
    /// 明るい写真でも読めるよう、線だけでなくすりガラスで塗る
    @ViewBuilder
    func countdownTicket(plan: TravelPlan) -> some View {
        if let countdown = tripCountdown(plan: plan) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text(countdown.caption)
                        .scaledFont(9, weight: .medium)
                        .foregroundColor(.white.opacity(0.85))

                    Text(countdown.value)
                        .scaledFont(19, weight: .bold)
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .frame(maxWidth: .infinity)

                Image(systemName: "airplane")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
                    .rotationEffect(.degrees(-45))
                    .frame(width: Self.ticketStubWidth)
            }
            .padding(.vertical, 7)
            .frame(width: 100, height: 52)
            // 塗りは置かない。写真をそのまま見せる代わりに、
            // 枠と文字の影だけで明るい写真から浮かせる
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
            )
            // ミシン目。破線を引くより、粒を並べたほうが端の切れ方が揃う
            .overlay(alignment: .trailing) {
                VStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { _ in
                        Capsule()
                            .fill(Color.white.opacity(0.5))
                            .frame(width: 1, height: 4)
                    }
                }
                .padding(.trailing, Self.ticketStubWidth - 0.5)
            }
            .shadow(color: .black.opacity(0.4), radius: 6, x: 0, y: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 20)
            .padding(.bottom, 20 + Self.headerSheetLip)
        }
    }

    static let ticketStubWidth: CGFloat = 22

    func formatTripDuration() -> String {
        if tripDuration == 1 {
            return String(localized: "1日")
        } else {
            return String(localized: "\(tripDuration)日間")
        }
    }

    // MARK: - 共有の同期

    /// 開いたときに、共有の相手の変更を取り込む。
    /// 以前は同期の行が受け持っていたが、行を普段出さなくしたのでここへ移した
    func refreshSharedPlanIfNeeded() async {
        guard let plan = currentPlan, plan.isShared,
              let planId = plan.id, let userId = authVM.userId else { return }
        await viewModel.refreshSharedPlan(planId: planId, userId: userId)
    }

    func syncState(of plan: TravelPlan) -> TravelPlanViewModel.SyncState? {
        plan.id.flatMap { viewModel.syncStates[$0] }
    }

    /// 共有ボタンの右上の印。同期中はぐるぐる、失敗したら赤い点。平常は何も付けない
    @ViewBuilder
    func shareSyncBadge(plan: TravelPlan) -> some View {
        if plan.isShared {
            switch syncState(of: plan) {
            case .syncing:
                ProgressView()
                    .controlSize(.mini)
                    .tint(.white)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(.black.opacity(0.35)))
                    .offset(x: 3, y: -3)
            case .failed:
                Circle()
                    .fill(themeManager.currentTheme.error)
                    .frame(width: 11, height: 11)
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .offset(x: 1, y: -1)
            default:
                EmptyView()
            }
        }
    }

    func shareButtonAccessibilityLabel(plan: TravelPlan) -> String {
        guard plan.isShared else { return String(localized: "共有") }
        switch syncState(of: plan) {
        case .syncing: return String(localized: "共有中。更新しています")
        case .failed: return String(localized: "共有中。更新できませんでした")
        default: return String(localized: "共有中")
        }
    }

    /// 引っぱって更新。共有中なら相手の変更を取り込む。
    /// 天気は1時間以内に取ったものがあればそのまま（引っぱっても問い合わせない。WeatherKit の回数を使わないため）
    func pullToRefresh() async {
        await refreshSharedPlanIfNeeded()
        fetchPlanWeather()
    }

    /// 天気を取り直すきっかけ。目的地の座標か日程が変わったら変わる
    var weatherRequestKey: String {
        guard let plan = currentPlan else { return "" }
        return "\(plan.latitude ?? .nan),\(plan.longitude ?? .nan),\(plan.startDate.timeIntervalSince1970),\(plan.endDate.timeIntervalSince1970)"
    }

    /// 座標が空のまま保存された計画を、目的地の文字から補う。
    ///
    /// 保存が座標の検索を待っていなかったため、「沖縄」と入れても
    /// 座標が空の計画ができていた。利用者が何もしなくても直るよう、開いたときに引き直す
    func fillMissingDestinationCoordinate() async {
        guard let plan = currentPlan,
              plan.latitude == nil || plan.longitude == nil,
              let userId = authVM.userId else { return }
        let query = plan.destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        isResolvingDestination = true
        defer { isResolvingDestination = false }

        guard let coordinate = await DestinationGeocoder.coordinate(for: query, debounce: 0),
              var latest = currentPlan,
              latest.latitude == nil || latest.longitude == nil else { return }

        latest.latitude = coordinate.latitude
        latest.longitude = coordinate.longitude
        viewModel.update(latest, userId: userId)
    }

    /// 天気を出す。1時間以内に取った予報があれば、問い合わせずにそれを使う
    /// - Parameter ignoringCache: 覚えた予報を使わずに問い合わせる（案内を押して取り直すとき）
    func fetchPlanWeather(ignoringCache: Bool = false) {
        guard #available(iOS 16.0, *) else {
            return
        }

        guard let plan = currentPlan else {
            return
        }

        guard let latitude = plan.latitude,
              let longitude = plan.longitude else {
            planWeatherDays = []
            isLoadingPlanWeather = false
            planWeatherNote = nil
            weatherAttribution = nil
            return
        }

        // 1時間以内に取った予報があれば、問い合わせずにすぐ出す（WeatherKit の回数を使わない）
        if !ignoringCache, let cached = WeatherService.shared.cachedForecast(
            latitude: latitude, longitude: longitude, startDate: plan.startDate, endDate: plan.endDate) {
            planWeatherDays = cached.days
            weatherFetchedAt = cached.fetchedAt
            planWeatherNote = cached.days.isEmpty ? WeatherNote(text: Self.notYetAvailableText, icon: "calendar") : nil
            isLoadingPlanWeather = false
            Task { @MainActor in
                weatherAttribution = try? await WeatherService.shared.getWeatherAttribution()
            }
            return
        }

        isLoadingPlanWeather = true
        planWeatherNote = nil

        Task { @MainActor in
            // WeatherKitの準備が完了するまで少し待機
            try? await Task.sleep(nanoseconds: 500_000_000) // 0.5秒

            do {
                // 日程ぶんまとめて取る。1日ずつ問い合わせると同じ予報を人数分叩くうえ、
                // 開始日だけを見ていた頃は旅行が始まった瞬間に「過去の日付」になって落ちていた
                let forecast = try await WeatherService.shared.tripForecast(
                    latitude: latitude,
                    longitude: longitude,
                    startDate: plan.startDate,
                    endDate: plan.endDate,
                    ignoringCache: ignoringCache
                )
                let fetchedDays = forecast.days

                // 出典は起動中に1回だけ取る（WeatherService が覚えている）
                let fetchedAttribution = try await WeatherService.shared.getWeatherAttribution()

                self.planWeatherDays = fetchedDays
                self.weatherFetchedAt = forecast.fetchedAt
                self.weatherAttribution = fetchedAttribution
                self.planWeatherNote = fetchedDays.isEmpty
                    ? WeatherNote(text: Self.notYetAvailableText, icon: "calendar")
                    : nil
                self.isLoadingPlanWeather = false
            } catch {
                self.planWeatherDays = []
                // 失敗の中身は WeatherService がログに残す（category: weather）
                self.planWeatherNote = Self.note(for: error)
                self.isLoadingPlanWeather = false
            }
        }
    }

    /// 失敗の理由をそのまま出す。
    ///
    /// 天気が見られるようになる日の案内。予報の範囲に合わせる（以前は1日ずれて「10日前」と出ていた）
    static var notYetAvailableText: String {
        String(localized: "出発の\(WeatherService.availableDaysBefore)日前になると天気が表示されます")
    }

    /// 以前はどんな失敗でも「10日前になると天気が表示されます」と出していたため、
    /// 通信断も認証エラーも日付が先すぎるように読めていた
    static func note(for error: Error) -> WeatherNote {
        guard let weatherError = error as? WeatherError else {
            return WeatherNote(text: error.localizedDescription, icon: "exclamationmark.icloud")
        }

        switch weatherError {
        case .dateTooFarInFuture:
            return WeatherNote(text: Self.notYetAvailableText, icon: "calendar")
        case .networkError:
            return WeatherNote(text: String(localized: "通信できないため天気を取得できませんでした"), icon: "wifi.slash")
        case .locationNotAvailable, .invalidCoordinates:
            return WeatherNote(text: String(localized: "設定された場所には天気の情報がありませんでした"), icon: "exclamationmark.icloud")
        default:
            return WeatherNote(text: String(localized: "天気を取得できませんでした"), icon: "exclamationmark.icloud")
        }
    }
}
