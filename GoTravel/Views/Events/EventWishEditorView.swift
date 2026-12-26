import SwiftUI

/// 行きたいイベントを足す・直す画面（4.5）。名前だけでも残せる
struct EventWishEditorView: View {
    /// 直すイベント。新しく足すときは nil
    let editing: EventWish?
    let onSave: (EventWish) -> Void
    var onDelete: ((EventWish) -> Void)?

    private enum Period: String, CaseIterable, Identifiable {
        case range, single, none
        var id: String { rawValue }
        var title: String {
            switch self {
            case .range: return String(localized: "期間")
            case .single: return String(localized: "1日だけ")
            case .none: return String(localized: "決まっていない")
            }
        }
    }

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var period: Period
    @State private var start: Date
    @State private var end: Date
    @State private var placeName: String
    @State private var place: PlannedPlace?
    @State private var linkURL: String
    @State private var memo: String
    @State private var notifies: Bool
    @State private var showsMap = false
    @State private var confirmsDelete = false
    @FocusState private var isTitleFocused: Bool

    init(editing: EventWish?, onSave: @escaping (EventWish) -> Void, onDelete: ((EventWish) -> Void)? = nil) {
        self.editing = editing
        self.onSave = onSave
        self.onDelete = onDelete
        let today = Calendar.current.startOfDay(for: Date())
        let first = editing?.startDate ?? editing?.endDate ?? today
        // 新しく足すときは1週間後まで。同じ日のままだと、終わる日を入れ忘れたときに「今日まで」になる
        let last = editing.map { $0.endDate ?? first } ?? Calendar.current.date(byAdding: .day, value: 7, to: first) ?? first
        _title = State(initialValue: editing?.title ?? "")
        _start = State(initialValue: first)
        _end = State(initialValue: last)
        _placeName = State(initialValue: editing?.placeName ?? "")
        _place = State(initialValue: editing?.place)
        _linkURL = State(initialValue: editing?.linkURL ?? "")
        _memo = State(initialValue: editing?.memo ?? "")
        _notifies = State(initialValue: editing?.notifiesBeforeEnd != false)
        if let editing {
            let hasDate = editing.startDate != nil || editing.endDate != nil
            _period = State(initialValue: !hasDate ? .none
                            : (Calendar.current.isDate(first, inSameDayAs: last) ? .single : .range))
        } else {
            _period = State(initialValue: .range)
        }
    }

    private var style: AppEditorStyle { AppEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme) }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        AppEditorScaffold(title: editing == nil ? String(localized: "行きたいイベントを追加") : String(localized: "行きたいイベントを編集"),
                          canAct: !trimmedTitle.isEmpty, onClose: { dismiss() }, onAction: save) {
            AppEditorSection(title: String(localized: "イベントの名前"), icon: "ticket") {
                field(String(localized: "例：クリスマスマーケット"), text: $title)
                    .focused($isTitleFocused)
            }
            AppEditorSection(title: String(localized: "いつやっているか"), icon: "calendar") {
                HStack(spacing: 8) {
                    ForEach(Period.allCases) { periodChip($0) }
                }
                if period != .none {
                    VStack(spacing: 0) {
                        dateRow(period == .single ? String(localized: "開催日") : String(localized: "始まる日"), selection: $start)
                        if period == .range {
                            Rectangle().fill(style.rule).frame(height: 1)
                            dateRow(String(localized: "終わる日"), selection: $end, from: start)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(style.field))

                    Toggle(isOn: $notifies) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(period == .single ? String(localized: "近づいたら知らせる") : String(localized: "終わりが近づいたら知らせる"))
                                .font(.subheadline)
                                .foregroundColor(style.text)
                            Text(period == .single ? String(localized: "1週間前と前日に通知します") : String(localized: "終わる日の1週間前と前日に通知します"))
                                .font(.caption)
                                .foregroundColor(style.secondary)
                        }
                    }
                    .tint(style.accent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(style.field))
                }
            }
            AppEditorSection(title: String(localized: "場所（任意）"), icon: "mappin.circle.fill") {
                HStack(spacing: 10) {
                    field(String(localized: "例：〇〇公園"), text: $placeName)
                    Button { showsMap = true } label: {
                        Image(systemName: "map")
                            .font(.body.weight(.semibold))
                            .foregroundColor(style.accent)
                            .frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(style.accent.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("地図から選ぶ")
                }
                if let address = place?.address, !address.isEmpty {
                    Text(address)
                        .font(.caption)
                        .foregroundColor(style.secondary)
                }
            }
            AppEditorSection(title: String(localized: "リンク（任意）"), icon: "link") {
                field("https://example.com", text: $linkURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            AppEditorSection(title: String(localized: "メモ（任意）"), icon: "note.text", showsRule: false) {
                field(String(localized: "例：入場は17時まで・前売りあり"), text: $memo, axis: .vertical)
            }
            if editing != nil, onDelete != nil {
                Button(role: .destructive) { confirmsDelete = true } label: {
                    Label("このイベントを削除", systemImage: "trash")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(style.error)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: AppRadius.large).fill(style.error.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
            }
        }
        .onAppear { if editing == nil { isTitleFocused = true } }
        // 場所の名前を打ち直したら、前に地図で選んだ位置は別の場所になるので外す
        .onChange(of: placeName) { _, name in
            if let place, place.name != name { self.place = nil }
        }
        .onChange(of: start) { _, value in
            if end < value { end = value }
        }
        .fullScreenCover(isPresented: $showsMap) {
            MapPlaceSearchView(title: String(localized: "地図から検索"), startRegion: TravelPlan.japanRegion, accent: style.accent) { picked in
                place = PlannedPlace(name: picked.name, latitude: picked.latitude, longitude: picked.longitude, address: picked.address)
                placeName = picked.name
            }
        }
        .alert("このイベントを削除しますか？", isPresented: $confirmsDelete) {
            Button("キャンセル", role: .cancel) {}
            Button("削除", role: .destructive) {
                if let editing { onDelete?(editing) }
                dismiss()
            }
        }
    }

    private func field(_ placeholder: String, text: Binding<String>, axis: Axis = .horizontal) -> some View {
        TextField(placeholder, text: text, axis: axis)
            .lineLimit(axis == .vertical ? 3...8 : 1...1)
            .foregroundColor(style.text)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(style.field))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.medium).stroke(style.accent.opacity(0.3), lineWidth: 1))
    }

    private func periodChip(_ value: Period) -> some View {
        let isSelected = period == value
        return Button { withAnimation(.easeInOut(duration: 0.2)) { period = value } } label: {
            Text(value.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundColor(isSelected ? .white : style.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Capsule().fill(isSelected ? style.accent : style.field))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func dateRow(_ label: String, selection: Binding<Date>, from lower: Date? = nil) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundColor(style.text)
            Spacer()
            Group {
                if let lower {
                    DatePicker("", selection: selection, in: lower..., displayedComponents: .date)
                } else {
                    DatePicker("", selection: selection, displayedComponents: .date)
                }
            }
            .labelsHidden()
            .tint(style.accent)
            .environment(\.locale, AppLanguage.locale)
            .accessibilityLabel(label)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func save() {
        var event = editing ?? EventWish(title: "")
        event.title = trimmedTitle
        event.startDate = period == .none ? nil : start
        event.endDate = period == .none ? nil : (period == .single ? start : max(start, end))
        event.placeName = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        event.place = place
        event.notifiesBeforeEnd = notifies ? nil : false
        event.linkURL = linkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        event.memo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(event)
        dismiss()
    }
}
