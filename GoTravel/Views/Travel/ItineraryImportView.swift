import Foundation
import SwiftUI

/// 旅程の文章から予定を取り込む画面（4.0、ご要望から）。
///
/// ChatGPT などで作った旅程の文章を貼ってもらい、端末の中で日ごとの予定に読み分ける。
/// 読んだ予定はすぐには入れず、日ごとに並べて、入れるものを選んでもらってから日程に入れる
struct ItineraryImportView: View {
    let plan: TravelPlan
    /// 文章に日の見出しが無いときに入れる日（予定の追加画面で開いていた日）
    let defaultDay: Int
    /// 共有メニューから送られた文章（4.0）。あれば開いてすぐ読み取る
    var initialText: String? = nil
    /// まだ保存していない新しい旅行か（共有メニューから「新しい旅行計画を作る」を選んだとき）。
    /// 予定を入れた旅行をまとめて作る（先に空の旅行を作ると、保存が終わる前に予定を足すことになるため）
    var isNewPlan = false
    /// 入れ終わったとき（入れた件数）
    let onDone: (Int) -> Void

    @EnvironmentObject var viewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var isReading = false
    @State private var foundNothing = false
    @State private var days: [ItineraryDraftDay] = []
    @State private var dayNumbers: [Int?] = []
    @State private var selected: Set<String> = []
    /// 目的地が海外で、日ごとの時計を決めていないときの現地の時計
    @State private var destinationZone: TimeZone?
    @FocusState private var isTextFocused: Bool

    private var theme: ThemePreset { themeManager.currentTheme }
    private var accent: Color { theme.actionFill }
    private var cardFill: Color { colorScheme == .dark ? theme.secondaryBackgroundDark : theme.secondaryBackgroundLight }
    private var latestPlan: TravelPlan { isNewPlan ? plan : (viewModel.travelPlans.first { $0.id == plan.id } ?? plan) }
    private var isPreview: Bool { !days.isEmpty }
    private var selectableCount: Int {
        zip(days, dayNumbers).filter { $0.1 != nil }.flatMap { $0.0.items }.filter { selected.contains($0.id) }.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? theme.backgroundDark : theme.backgroundLight).ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    Group {
                        if isPreview { previewSection } else { inputSection }
                    }
                    .padding(20)
                }
            }
            .safeAreaInset(edge: .bottom) { bottomButton }
            .navigationTitle(isPreview ? (isNewPlan ? String(localized: "\(plan.title)に入れる予定") : String(localized: "取り込む予定を選ぶ")) : String(localized: "旅程を取り込む"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if isPreview {
                        Button("戻る") { withAnimation { days = [] } }
                    } else {
                        Button("キャンセル") { dismiss() }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { isTextFocused = false }.bold()
                }
            }
            .task {
                if let initialText, text.isEmpty {
                    text = ItineraryTextParser.cleanedPaste(initialText)
                    await read()
                }
                if let zone = await DestinationTimeZoneService.shared.timeZone(for: plan),
                   ScheduleClock.isForeign(zone, at: plan.startDate) {
                    destinationZone = zone
                }
            }
        }
    }

    // MARK: - 文章を入れる

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("AI で作った旅程の文章を貼り付けてください。「1日目」「12/1」などの見出しで日を分け、「9:00 首里城」のように時刻から始まる行を予定として読み取ります。")
                .font(.system(size: 13))
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            PasteButton(payloadType: String.self) { strings in
                guard let pasted = strings.first else { return }
                Task { @MainActor in
                    text = ItineraryTextParser.cleanedPaste(pasted)
                    foundNothing = false
                }
            }
            .tint(accent)
            .labelStyle(.titleAndIcon)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .focused($isTextFocused)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 13))
                    .frame(minHeight: 260)
                    .padding(8)
                if text.isEmpty {
                    Text("例）\n1日目\n9:00 那覇空港に到着\n10:30 首里城\n12:30 国際通りでランチ\n\n2日目\n9:00 美ら海水族館")
                        .font(.system(size: 13))
                        .foregroundColor(theme.secondaryText.opacity(0.7))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))

            if foundNothing {
                Label("時刻から始まる行が見つかりませんでした。「9:00 首里城」のように、行の頭に時刻を書いてからお試しください。",
                      systemImage: "exclamationmark.circle")
                    .font(.system(size: 12))
                    .foregroundColor(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Label("文章はこの端末の中だけで読み取ります。どこにも送りません。", systemImage: "lock")
                .font(.system(size: 11))
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 読んだ予定を選ぶ

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("入れない予定は、押して外してください。場所が書いてある予定は、地図で探して場所も入れます。費用は、入れたあとに予定を押して足せます。")
                .font(.system(size: 13))
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                let number = dayNumbers.indices.contains(index) ? dayNumbers[index] : nil
                VStack(alignment: .leading, spacing: 8) {
                    dayHeader(number: number, day: day)
                    ForEach(day.items) { item in
                        itemRow(item, enabled: number != nil)
                    }
                }
            }
        }
    }

    private func dayHeader(number: Int?, day: ItineraryDraftDay) -> some View {
        HStack(spacing: 8) {
            if let number {
                Text("Day \(number)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(accent)
                Text(Self.dateText(latestPlan.date(forDay: number)))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.secondaryText)
            } else {
                Label("旅行の日数を超えるため入れません", systemImage: "calendar.badge.exclamationmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.secondaryText)
            }
        }
    }

    private func itemRow(_ item: ItineraryDraftItem, enabled: Bool) -> some View {
        let isOn = enabled && selected.contains(item.id)
        return Button {
            guard enabled else { return }
            if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundColor(isOn ? accent : theme.secondaryText.opacity(0.6))
                Text(Self.timeText(item))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .frame(minWidth: 46, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 15, weight: .semibold))
                        .multilineTextAlignment(.leading)
                    if let location = item.location {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(accent)
                            .lineLimit(1)
                    }
                    if let notes = item.notes {
                        Text(notes)
                            .font(.system(size: 12))
                            .foregroundColor(theme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
            .opacity(enabled ? (isOn ? 1 : 0.55) : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityValue(isOn ? String(localized: "入れる") : String(localized: "入れない"))
    }

    // MARK: - 下のボタン

    private var bottomButton: some View {
        Button {
            if isPreview { Task { await importSelected() } } else { Task { await read() } }
        } label: {
            HStack(spacing: 8) {
                if isReading { ProgressView().tint(.white) }
                Text(isPreview ? (isReading ? String(localized: "場所を探しています…") : String(localized: "\(selectableCount)件を日程に入れる"))
                               : (isReading ? String(localized: "読み取っています…") : String(localized: "読み取る")))
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(ThemePreset.readableText(on: accent))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(accent))
        }
        .buttonStyle(.plain)
        .disabled(isReading || (isPreview ? selectableCount == 0 : text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        .opacity((isPreview ? selectableCount == 0 : text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ? 0.5 : 1)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - 読む・入れる

    private func read() async {
        isTextFocused = false
        isReading = true
        let read = await ItineraryReader.read(text)
        isReading = false
        guard !read.isEmpty else {
            foundNothing = true
            return
        }
        foundNothing = false
        let numbers = ItineraryImport.dayNumbers(for: read, plan: latestPlan, defaultDay: defaultDay)
        withAnimation {
            dayNumbers = numbers
            days = read
            selected = Set(zip(read, numbers).filter { $0.1 != nil }.flatMap { $0.0.items.map(\.id) })
        }
    }

    private func importSelected() async {
        guard let userId = authVM.userId else { return }
        isReading = true
        let coordinates = await ItineraryPlaceFinder.coordinates(for: days.flatMap(\.items).filter { selected.contains($0.id) },
                                                                 near: latestPlan)
        isReading = false
        let base = latestPlan
        let result = ItineraryImport.apply(days, dayNumbers: dayNumbers, selected: selected, to: base,
                                           coordinates: coordinates) { number in
            base.dayTimeZone(number) ?? destinationZone ?? .current
        }
        guard result.added > 0 else { return }
        if isNewPlan {
            viewModel.add(result.plan, userId: userId)
        } else {
            viewModel.update(result.plan, userId: userId)
        }
        onDone(result.added)
        dismiss()
    }

    // MARK: - 書き方

    static func timeText(_ item: ItineraryDraftItem) -> String {
        let start = String(format: "%d:%02d", item.hour, item.minute)
        guard let h = item.endHour, let m = item.endMinute else { return start }
        return start + "〜\n" + String(format: "%d:%02d", h, m)
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M/d（E）", template: "MdE")
        return formatter.string(from: date)
    }
}
