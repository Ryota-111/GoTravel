import Foundation
import SwiftUI
import MapKit

/// 共有メニューから「旅程として送る」で送られた文章の続き（4.0、ご要望から）。
///
/// ChatGPT などのアプリで作った旅程を共有メニューから Travory に送ると、次にアプリを開いたときにここが出る。
/// 新しい旅行計画を作るか、今ある旅行計画に入れるかを選び、読み取った予定を確かめてから入れる
/// （確かめる画面は、予定の追加画面の「旅程の文章から取り込む」と同じ `ItineraryImportView`）
struct SharedItineraryInboxView: View {
    @State var items: [SharedImportInbox.Item]

    @EnvironmentObject var viewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @ObservedObject private var proStore = ProStore.shared
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    /// 予定を入れる旅行（今ある旅行、または作る前の新しい旅行）
    @State private var target: ImportTarget?
    @State private var importedCount = 0
    @State private var showsNewPlanForm = false
    /// 新しい旅行の形が決まったら、フォームを閉じてから確かめる画面を開く（シートを2枚同時には出せない）
    @State private var pendingNewPlan: TravelPlan?
    @State private var showsProSheet = false

    private struct ImportTarget: Identifiable {
        let plan: TravelPlan
        let isNew: Bool
        var id: String { plan.id ?? "" }
    }

    private var current: SharedImportInbox.Item? { items.first }
    private var theme: ThemePreset { themeManager.currentTheme }
    private var accent: Color { theme.actionFill }
    private var cardFill: Color { colorScheme == .dark ? theme.secondaryBackgroundDark : theme.secondaryBackgroundLight }
    private var textColor: Color { ThemePreset.readableText(on: cardFill) }

    private var currentText: String {
        if case .text(let text) = current?.content { return text }
        return ""
    }

    private var sortedPlans: (upcoming: [TravelPlan], past: [TravelPlan]) {
        let today = Calendar.current.startOfDay(for: Date())
        let upcoming = viewModel.travelPlans.filter { $0.endDate >= today }.sorted { $0.startDate < $1.startDate }
        let past = viewModel.travelPlans.filter { $0.endDate < today }.sorted { $0.startDate > $1.startDate }
        return (upcoming, past)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? theme.backgroundDark : theme.backgroundLight).ignoresSafeArea()
                if let current {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            preview(current)
                            if proStore.isPurchased {
                                newPlanButton
                                planChooser
                            } else {
                                proNotice
                            }
                            discardButton(current)
                        }
                        .padding(20)
                    }
                }
            }
            .navigationTitle(items.count > 1 ? String(localized: "共有された旅程（あと\(items.count)件）") : String(localized: "共有された旅程"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    // 捨てずに閉じる。次に開いたときにまた出す
                    Button("あとで") { dismiss() }
                        .foregroundColor(accent)
                }
            }
            .sheet(isPresented: $showsNewPlanForm, onDismiss: {
                if let plan = pendingNewPlan {
                    pendingNewPlan = nil
                    target = ImportTarget(plan: plan, isNew: true)
                }
            }) {
                NewPlanFromItineraryForm(text: currentText) { plan in pendingNewPlan = plan }
            }
            .sheet(item: $target, onDismiss: finishImport) { target in
                ItineraryImportView(plan: target.plan, defaultDay: 1, initialText: currentText,
                                    isNewPlan: target.isNew) { count in importedCount = count }
                    .environmentObject(viewModel)
                    .environmentObject(authVM)
            }
            .sheet(isPresented: $showsProSheet) {
                ProSheet(highlighted: nil, dismissesOnPurchase: true)
            }
        }
    }

    // MARK: - 送られたもの

    private func preview(_ item: SharedImportInbox.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.sentAt.formatted(.dateTime.month().day().hour().minute()) + String(localized: " に送った旅程"))
                .font(.caption.weight(.semibold))
                .foregroundColor(theme.secondaryText)
            Text(currentText.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 12))
                .foregroundColor(textColor)
                .lineLimit(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
        }
    }

    // MARK: - 新しい旅行を作る・今ある旅行に入れる

    private var newPlanButton: some View {
        Button {
            showsNewPlanForm = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 20))
                VStack(alignment: .leading, spacing: 2) {
                    Text("新しい旅行計画を作る")
                        .font(.system(size: 15, weight: .semibold))
                    Text("名前と出発日を確かめて、この旅程の予定を入れた旅行を作ります")
                        .font(.caption2)
                        .foregroundColor(theme.secondaryText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(theme.secondaryText)
            }
            .foregroundColor(theme.tintedLabel(on: cardFill))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var planChooser: some View {
        let plans = sortedPlans
        if !plans.upcoming.isEmpty || !plans.past.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("今ある旅行に入れる")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(theme.adaptiveText(for: colorScheme))
                ForEach(plans.upcoming) { plan in planRow(plan) }
                if !plans.past.isEmpty {
                    Text("過去の旅行")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(theme.secondaryText)
                        .padding(.top, 6)
                    ForEach(plans.past.prefix(10)) { plan in planRow(plan) }
                }
            }
        }
    }

    private func planRow(_ plan: TravelPlan) -> some View {
        Button {
            target = ImportTarget(plan: plan, isNew: false)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(plan.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textColor)
                        .lineLimit(1)
                    Text(dateRangeText(plan) + "・" + plan.destination)
                        .font(.system(size: 12))
                        .foregroundColor(theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(theme.secondaryText)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
        }
        .buttonStyle(.plain)
    }

    private func dateRangeText(_ plan: TravelPlan) -> String {
        let start = plan.startDate.formatted(.dateTime.month().day())
        let end = plan.endDate.formatted(.dateTime.month().day())
        return start == end ? start : "\(start)〜\(end)"
    }

    // MARK: - 買っていない人

    private var proNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("旅程の文章からの取り込みは、Travory Pro の機能です。")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(theme.adaptiveText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
            Text("買うと、このまま新しい旅行を作るか、今ある旅行に予定を入れられます。予定は手で入れることもできます（無料）。")
                .font(.system(size: 12))
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                showsProSheet = true
            } label: {
                Text("Travory Pro について")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(ThemePreset.readableText(on: accent))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(accent))
            }
            .buttonStyle(.plain)
        }
    }

    private func discardButton(_ item: SharedImportInbox.Item) -> some View {
        Button(role: .destructive) {
            SharedImportInbox.remove(item)
            moveToNext()
        } label: {
            Text("取り込まずに捨てる")
                .font(.system(size: 14))
                .frame(maxWidth: .infinity)
        }
        .padding(.top, 4)
    }

    // MARK: - 流れ

    /// 予定を入れたら、送られた旅程は受け取り箱から消す。入れずに閉じたときは残す（選び直せるように）
    private func finishImport() {
        defer { importedCount = 0 }
        guard importedCount > 0, let current else { return }
        SharedImportInbox.remove(current)
        moveToNext()
    }

    private func moveToNext() {
        items.removeFirst()
        if items.isEmpty { dismiss() }
    }
}

/// 旅程から新しい旅行を作るときの、名前・行き先・出発日・日数（4.0）。
/// 文章から候補を入れておき、確かめてもらう
private struct NewPlanFromItineraryForm: View {
    let text: String
    let onDecide: (TravelPlan) -> Void

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var destination = ""
    @State private var startDate = Calendar.current.startOfDay(for: Date())
    @State private var days = 1
    @State private var isSaving = false
    @State private var didPrefill = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("旅行の名前（例：沖縄 2泊3日）", text: $title)
                    TextField("行き先（例：沖縄）", text: $destination)
                } footer: {
                    Text("行き先は、地図や天気に使います。")
                }
                Section {
                    DatePicker("出発日", selection: $startDate, displayedComponents: .date)
                        .environment(\.locale, AppLanguage.locale)
                    Stepper("\(days)日間", value: $days, in: 1...30)
                } footer: {
                    Text("旅程の「1日目」が出発日に入ります。")
                }
            }
            .navigationTitle("新しい旅行計画")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("次へ") { Task { await decide() } }
                        .bold()
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .onAppear(perform: prefill)
        }
    }

    private func prefill() {
        guard !didPrefill else { return }
        didPrefill = true
        let parsed = ItineraryTextParser.parse(text)
        title = ItineraryImport.suggestedTitle(from: text) ?? ""
        days = ItineraryImport.suggestedDayCount(for: parsed)
        if let start = ItineraryImport.suggestedStartDate(for: parsed) { startDate = start }
    }

    /// 行き先の座標を探してから、旅行の形を渡す（保存は予定を選んだあと、まとめて）
    private func decide() async {
        isSaving = true
        let name = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        var coordinate: CLLocationCoordinate2D?
        if !name.isEmpty {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = name
            coordinate = try? await MKLocalSearch(request: request).start().mapItems.first?.placemark.coordinate
        }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.date(byAdding: .day, value: days - 1, to: start) ?? start
        var plan = TravelPlan(id: UUID().uuidString, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                              startDate: start, endDate: end, destination: name,
                              latitude: coordinate?.latitude, longitude: coordinate?.longitude,
                              cardColor: themeManager.currentTheme.primary)
        plan.currencyCode = CurrencyCatalog.preferredTripCurrency
        isSaving = false
        onDecide(plan)
        dismiss()
    }
}
