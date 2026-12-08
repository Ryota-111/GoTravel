import Foundation
import SwiftUI
import CoreLocation

/// 予定の時刻の入力欄。
///
/// 海外の旅行では、時刻をどこの時計で入れるかを選べる（3.0 から、予定の場所・その日・目的地・
/// 日本・最近使った時間帯、ほかは検索して選ぶ）。切り替えても**時:分はそのまま**で、
/// どこの時計で読むかだけが変わる。もう一方の時計で何時になるかも添える。
///
/// 場所を選び直したら、その場所の時間帯に合わせる（自分で時間帯を選んだあとは変えない）
struct ScheduleTimeField: View {
    @Binding var time: Date
    @Binding var timeZone: TimeZone
    /// 予定の場所。時間帯を引いて候補に入れる
    var place: CLLocationCoordinate2D?
    /// その日の時間帯
    var dayZone: TimeZone?
    /// 旅行の目的地の時間帯
    let destination: TimeZone?
    /// 旅行に海外の時間帯が入っているか。入っていれば、最近使った時間帯でも選択を出す（3.3）
    var countsRecents = false
    let tint: Color
    let textColor: Color
    let secondaryText: Color
    let fieldBackground: Color
    /// 欄の名前。「移動」の予定では「出発」（3.4）
    var label = String(localized: "時刻")

    @State private var placeZone: TimeZone?
    /// 開いたときの場所。編集で開いただけで時間帯が変わらないよう、これと違うときだけ合わせる
    @State private var initialPlaceKey: String?
    @State private var didCaptureInitialPlace = false
    /// 自分で時間帯を選んだか。選んだあとは場所に合わせない
    @State private var pickedByHand = false
    @State private var note: String?
    @State private var showsSearch = false

    private var choices: [ScheduleZoneChoice] {
        ScheduleClock.zoneChoices(place: placeZone, day: dayZone, destination: destination,
                                  current: .current, recents: RecentTimeZones.list(), at: time)
    }

    private var placeKey: String? {
        place.map { String(format: "%.2f,%.2f", $0.latitude, $0.longitude) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "clock")
                    .foregroundColor(tint.opacity(0.8))
                    .frame(width: 24)
                Text(label)
                    .font(.subheadline)
                    .foregroundColor(textColor)
                Spacer()
                // 選んだ時計で時:分を出し入れする。押すと「完了」の付いた選びが下から出る（4.2）
                TimePickerButton(time: $time, timeZone: timeZone, tint: tint, title: label)
            }
            .padding(14)
            .background(fieldBackground)
            .cornerRadius(AppRadius.medium)

            if ScheduleClock.offersZoneChoice(choices, selected: timeZone, at: time, countsRecents: countsRecents) {
                ScheduleZoneMenu(
                    time: time,
                    timeZone: timeZone,
                    choices: choices,
                    tint: tint,
                    textColor: textColor,
                    secondaryText: secondaryText,
                    fieldBackground: fieldBackground,
                    note: note,
                    onPick: { pick($0) },
                    onSearch: { showsSearch = true }
                )
            } else {
                // 国内の旅行に見えるときも、時間帯は選べるようにしておく（4.2）。
                // 目的地や場所から海外と分からないと選ぶ口が出ず、「時差を考えた日程が作れない」とご意見をいただいた
                Button {
                    showsSearch = true
                } label: {
                    Label("海外の時刻で入れる（時間帯を選ぶ）", systemImage: "globe")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(tint)
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
            }
        }
        .task(id: placeKey) { await followPlace() }
        .sheet(isPresented: $showsSearch) {
            TimeZoneSearchView(tint: tint) { zone in
                pick(zone)
            }
        }
    }

    private func pick(_ zone: TimeZone) {
        pickedByHand = true
        note = nil
        change(to: zone)
    }

    private func change(to zone: TimeZone) {
        guard zone.identifier != timeZone.identifier else { return }
        time = ScheduleClock.keepingWallClock(time, from: timeZone, to: zone)
        timeZone = zone
    }

    /// 場所の時間帯を引き、場所を選び直したときはその時計にする
    private func followPlace() async {
        if !didCaptureInitialPlace {
            didCaptureInitialPlace = true
            initialPlaceKey = placeKey
        }
        guard let place else { placeZone = nil; return }
        guard let zone = await DestinationTimeZoneService.shared.timeZone(
            latitude: place.latitude, longitude: place.longitude) else { return }
        placeZone = zone
        guard placeKey != initialPlaceKey, !pickedByHand,
              !ScheduleClock.showsSameTime(zone, timeZone, at: time) else { return }
        // 国内旅行で日本の場所を選んだだけなら、何も言わずにそのまま
        guard ScheduleClock.isForeign(zone, at: time) || ScheduleClock.isForeign(timeZone, at: time) else { return }
        change(to: zone)
        note = String(localized: "場所に合わせて、\(ScheduleClock.cityName(of: zone))の時刻で入れます（時刻の数字はそのまま）")
    }
}

/// 時刻の時間帯を選ぶメニューと、もう一方の時計での時刻
struct ScheduleZoneMenu: View {
    let time: Date
    let timeZone: TimeZone
    let choices: [ScheduleZoneChoice]
    let tint: Color
    let textColor: Color
    let secondaryText: Color
    let fieldBackground: Color
    var note: String?
    let onPick: (TimeZone) -> Void
    let onSearch: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                ForEach(choices) { choice in
                    Button {
                        onPick(choice.zone)
                    } label: {
                        let title = ScheduleClock.choiceTitle(of: choice.zone)
                            + (choice.sourceLabel.map { "　\($0)" } ?? "")
                        if ScheduleClock.showsSameTime(choice.zone, timeZone, at: time) {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
                Divider()
                Button {
                    onSearch()
                } label: {
                    Label("ほかの時間帯を探す…", systemImage: "magnifyingglass")
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "globe")
                        .foregroundColor(tint.opacity(0.8))
                        .frame(width: 24)
                    Text("時間帯")
                        .font(.subheadline)
                        .foregroundColor(textColor)
                    Spacer()
                    Text(ScheduleClock.isForeign(timeZone, at: time) ? ScheduleClock.cityName(of: timeZone) : ScheduleClock.referenceClockName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(tint)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(tint)
                }
                .padding(14)
                .background(fieldBackground)
                .cornerRadius(AppRadius.medium)
            }

            Text(note ?? caption)
                .font(.caption)
                .foregroundColor(secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: String {
        let home = ScheduleClock.referenceTimeZone
        let isJapan = ScheduleClock.referenceIsJapan
        let clock = ScheduleClock.referenceClockName
        if ScheduleClock.isForeign(timeZone, at: time) {
            let offset = ScheduleClock.offsetFromJapanText(timeZone, at: time).map { "・\($0)" } ?? ""
            let homeTime = ScheduleClock.timeText(time, in: home)
            return isJapan
                ? String(localized: "\(ScheduleClock.displayName(of: timeZone))\(offset)。日本時間では \(homeTime) です")
                : String(localized: "\(ScheduleClock.displayName(of: timeZone))\(offset)。\(clock)では \(homeTime) です")
        }
        // 基準の時計（日本時間）で入れているときは、勧めの海外の時計での時刻を添える
        if let foreign = choices.first(where: { ScheduleClock.isForeign($0.zone, at: time) })?.zone {
            let city = ScheduleClock.cityName(of: foreign), there = ScheduleClock.timeText(time, in: foreign)
            return isJapan
                ? String(localized: "日本時間で入力しています。\(city)では \(there) です")
                : String(localized: "\(clock)で入力しています。\(city)では \(there) です")
        }
        return isJapan ? String(localized: "日本時間で入力しています") : String(localized: "\(clock)で入力しています")
    }
}

/// 時間帯を都市名で探して選ぶ
struct TimeZoneSearchView: View {
    let tint: Color
    let onPick: (TimeZone) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List(ScheduleClock.searchZones(query), id: \.identifier) { zone in
                Button {
                    RecentTimeZones.record(zone)
                    onPick(zone)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ScheduleClock.cityName(of: zone))
                                .foregroundColor(.primary)
                            Text(ScheduleClock.displayName(of: zone))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(ScheduleClock.offsetFromJapanText(zone, at: Date()) ?? ScheduleClock.sameAsReferenceText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: String(localized: "都市名（パリ、London など）"))
            .navigationTitle("時間帯を探す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                        .foregroundColor(tint)
                }
            }
        }
    }
}

/// 「現地時間 / 日本時間」の切り替えと、もう一方の時計での時刻。
///
/// 切り替えても**時:分はそのまま**で、どこの時計で読むかだけが変わる
/// （「15:00 と入れたのは現地の15:00のつもりだった」を後から直せるように）。
/// 予定の時刻欄と、予約の日時欄で使う
struct LocalTimeZoneChooser: View {
    @Binding var time: Date
    @Binding var timeZone: TimeZone
    let destination: TimeZone
    let secondaryText: Color
    /// 日付も入れる欄では、もう一方の時計での日付も添える（日付が変わることがあるため）
    var showsDate = false

    private enum Choice: Hashable {
        case local, japan
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("", selection: choice) {
                Text("現地時間").tag(Choice.local)
                Text(ScheduleClock.referenceClockName).tag(Choice.japan)
            }
            .pickerStyle(.segmented)

            Text(caption)
                .font(.caption)
                .foregroundColor(secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var isLocal: Bool {
        ScheduleClock.showsSameTime(timeZone, destination, at: time)
    }

    private var choice: Binding<Choice> {
        Binding(
            get: { isLocal ? .local : .japan },
            set: { newValue in
                let target = newValue == .local ? destination : ScheduleClock.referenceTimeZone
                time = ScheduleClock.keepingWallClock(time, from: timeZone, to: target)
                timeZone = target
            }
        )
    }

    private func otherClockText(in zone: TimeZone) -> String {
        ScheduleClock.text(time, format: showsDate ? AppLanguage.dateFormat("M月d日 HH:mm", template: "MMMdHHmm") : "HH:mm", in: zone)
    }

    private var caption: String {
        let isJapan = ScheduleClock.referenceIsJapan
        let clock = ScheduleClock.referenceClockName
        if isLocal {
            let name = ScheduleClock.displayName(of: destination)
            let offset = ScheduleClock.offsetFromJapanText(destination, at: time).map { "・\($0)" } ?? ""
            let homeTime = otherClockText(in: ScheduleClock.referenceTimeZone)
            return isJapan
                ? String(localized: "\(name)\(offset)。日本時間では \(homeTime) です")
                : String(localized: "\(name)\(offset)。\(clock)では \(homeTime) です")
        }
        let there = otherClockText(in: destination)
        return isJapan
            ? String(localized: "日本時間で入力しています。現地では \(there) です")
            : String(localized: "\(clock)で入力しています。現地では \(there) です")
    }
}

/// 予定の終わる時刻（任意）。始まりの時刻の欄の下に置く。
///
/// 入れていないときは「終了時刻を追加」だけを出し、押すと始まりの1時間後から入れ始める。
/// 海外の旅行では、終わりを着いた先の時計で入れられる（「パリ 15:00 発 → ドーハ 23:00 着」。3.1）
struct ScheduleEndTimeField: View {
    @Binding var hasEndTime: Bool
    @Binding var endTime: Date
    let startTime: Date
    let timeZone: TimeZone
    let tint: Color
    let textColor: Color
    let secondaryText: Color
    let fieldBackground: Color
    /// 終わりを読む時計。nil なら始まりと同じ。渡さなければ選べない
    var endZone: Binding<TimeZone?>? = nil
    /// 時間帯の候補（`ScheduleClock.zoneChoices`）
    var zoneChoices: [ScheduleZoneChoice] = []
    /// 旅行に海外の時間帯が入っているか（`ScheduleTimeField.countsRecents` と同じ）
    var countsRecents = false
    /// 欄の名前。「移動」の予定では「到着」（3.4）
    var label = String(localized: "終了時刻")

    @State private var showsSearch = false

    /// 終わりの時:分を読む時計
    private var effectiveEndZone: TimeZone {
        endZone?.wrappedValue ?? timeZone
    }

    /// 着いた先の時間帯を選ぶ欄を出すか。国内の旅行では出さない（選んだあとは消さない）
    private var offersEndZone: Bool {
        guard let endZone else { return false }
        return endZone.wrappedValue != nil
            || ScheduleClock.offersZoneChoice(zoneChoices, selected: timeZone, at: startTime,
                                              countsRecents: countsRecents)
    }

    var body: some View {
        if hasEndTime {
            VStack(alignment: .leading, spacing: 10) {
                endTimeRow
                if let nextDayCaption {
                    Label(nextDayCaption, systemImage: "moon.stars")
                        .font(.caption)
                        .foregroundColor(secondaryText)
                        .padding(.horizontal, 4)
                }
                if offersEndZone {
                    endZoneMenu
                }
            }
            .sheet(isPresented: $showsSearch) {
                TimeZoneSearchView(tint: tint) { setEndZone($0) }
            }
        } else {
            Button {
                endTime = startTime.addingTimeInterval(60 * 60)
                hasEndTime = true
            } label: {
                Label("\(label)を追加", systemImage: "plus.circle")
                    .font(.subheadline)
                    .foregroundColor(tint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
        }
    }

    /// 終わりが始まりより後の日になるとき、そう書き添える（3.3）。
    ///
    /// 終わりは時:分しか選べず、始まりより前の時刻なら翌日として入る。それが画面から分からず、
    /// 夜行便を入れるのに「日付も入れたい」とご要望をいただいた。着く日の予定表の一番上にも出ることを伝える
    private var nextDayCaption: String? {
        let arrival = ScheduleItem.endTime(hourAndMinuteOf: endTime, after: startTime, in: timeZone,
                                           endZone: endZone?.wrappedValue)
        let days = ScheduleClock.dateDifference(from: startTime, in: timeZone, to: arrival, in: effectiveEndZone)
        guard days >= 1 else { return nil }
        let day = days == 1 ? String(localized: "翌日") : String(localized: "\(days)日後")
        let verb = label == String(localized: "到着") ? String(localized: "着きます") : String(localized: "終わります")
        return String(localized: "\(day)の \(ScheduleClock.timeText(arrival, in: effectiveEndZone)) に\(verb)。着く日の予定表のいちばん上にも出ます")
    }

    private var endTimeRow: some View {
        HStack {
            Image(systemName: "clock.badge.checkmark")
                .foregroundColor(tint.opacity(0.8))
                .frame(width: 24)
            Text(label)
                .font(.subheadline)
                .foregroundColor(textColor)
            Spacer()
            TimePickerButton(time: $endTime, timeZone: effectiveEndZone, tint: tint, title: label)
            Button {
                hasEndTime = false
                endZone?.wrappedValue = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("\(label)を消す"))
        }
        .padding(14)
        .background(fieldBackground)
        .cornerRadius(AppRadius.medium)
    }

    private var endZoneMenu: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                Button {
                    setEndZone(nil)
                } label: {
                    let title = String(localized: "始まりと同じ（\(ScheduleClock.cityName(of: timeZone))）")
                    if endZone?.wrappedValue == nil { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
                Divider()
                ForEach(zoneChoices.filter { !ScheduleClock.showsSameTime($0.zone, timeZone, at: startTime) }) { choice in
                    Button {
                        setEndZone(choice.zone)
                    } label: {
                        let title = ScheduleClock.choiceTitle(of: choice.zone)
                            + (choice.sourceLabel.map { "　\($0)" } ?? "")
                        if let selected = endZone?.wrappedValue,
                           ScheduleClock.showsSameTime(choice.zone, selected, at: startTime) {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
                Divider()
                Button {
                    showsSearch = true
                } label: {
                    Label("ほかの時間帯を探す…", systemImage: "magnifyingglass")
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "airplane.arrival")
                        .foregroundColor(tint.opacity(0.8))
                        .frame(width: 24)
                    Text("着いた先の時間帯")
                        .font(.subheadline)
                        .foregroundColor(textColor)
                    Spacer()
                    Text(endZone?.wrappedValue.map { ScheduleClock.cityName(of: $0) } ?? String(localized: "始まりと同じ"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(tint)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(tint)
                }
                .padding(14)
                .background(fieldBackground)
                .cornerRadius(AppRadius.medium)
            }

            Text(caption)
                .font(.caption)
                .foregroundColor(secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: String {
        guard let zone = endZone?.wrappedValue else {
            return String(localized: "飛行機など時差のある場所への移動は、終わりの時刻を着いた先の時計で入れられます")
        }
        let arrival = ScheduleItem.endTime(hourAndMinuteOf: endTime, after: startTime, in: timeZone, endZone: zone)
        let home = ScheduleClock.timeText(arrival, in: ScheduleClock.referenceTimeZone)
        let city = ScheduleClock.cityName(of: zone)
        return (ScheduleClock.referenceIsJapan
                ? String(localized: "\(city)の時刻で入れています（日本時間では \(home)）。")
                : String(localized: "\(city)の時刻で入れています（\(ScheduleClock.referenceClockName)では \(home)）。"))
            + String(localized: "かかる時間は \(ScheduleClock.durationText(arrival.timeIntervalSince(startTime)))です")
    }

    /// 終わりの時計を変える。時:分はそのまま（「23:00 はドーハの 23:00 のつもりだった」）
    private func setEndZone(_ zone: TimeZone?) {
        let normalized = zone.flatMap { $0.identifier == timeZone.identifier ? nil : $0 }
        endTime = ScheduleClock.keepingWallClock(endTime, from: effectiveEndZone, to: normalized ?? timeZone)
        endZone?.wrappedValue = normalized
    }
}
