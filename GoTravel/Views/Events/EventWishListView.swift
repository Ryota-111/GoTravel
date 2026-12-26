import SwiftUI

/// ホームの「行きたいイベント」の一覧（4.5）。終わりが近い順。
/// ホームが長くならないよう、はじめは3件だけ出す。終わった・予定にしたものは下にまとめてしまっておく
struct EventWishListView: View {
    let events: [EventWish]
    let onOpen: (EventWish) -> Void
    let onMakePlan: (EventWish) -> Void
    let onDelete: (EventWish) -> Void

    static let collapsedCount = 3
    @State private var showsAll = false
    @State private var showsDone = false
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private var active: [EventWish] { EventWish.sorted(events.filter { !$0.isDone() }) }
    private var done: [EventWish] { EventWish.sorted(events.filter { $0.isDone() }).reversed() }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(showsAll ? active : Array(active.prefix(Self.collapsedCount))) { event in
                EventWishRow(event: event, onOpen: { onOpen(event) }, onMakePlan: { onMakePlan(event) }, onDelete: { onDelete(event) })
            }
            if active.count > Self.collapsedCount {
                toggle(showsAll ? String(localized: "たたむ") : String(localized: "すべて見る（\(active.count)）"), isOpen: $showsAll)
            }
            if !done.isEmpty {
                toggle(String(localized: "終わった・予定にしたもの（\(done.count)）"), isOpen: $showsDone)
                if showsDone {
                    ForEach(done) { event in
                        EventWishRow(event: event, onOpen: { onOpen(event) }, onMakePlan: { onMakePlan(event) }, onDelete: { onDelete(event) })
                            .opacity(0.7)
                    }
                }
            }
        }
    }

    private func toggle(_ title: String, isOpen: Binding<Bool>) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isOpen.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 5) {
                Text(title).font(.caption.weight(.semibold))
                Image(systemName: isOpen.wrappedValue ? "chevron.up" : "chevron.down").font(.caption2.weight(.bold))
            }
            .foregroundColor(themeManager.currentTheme.adaptiveText(for: colorScheme).opacity(0.7))
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// イベント1件。押すと直す画面、「予定にする」で日を選んで予定にする
struct EventWishRow: View {
    let event: EventWish
    let onOpen: () -> Void
    let onMakePlan: () -> Void
    let onDelete: () -> Void

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private var theme: ThemePreset { themeManager.currentTheme }
    private var text: Color { theme.textOnCardBackground2(for: colorScheme) }
    private var accent: Color { ThemePreset.readableTint(theme.xprimary, on: theme.cardBackground2) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 5) {
                    statusLabel
                    Text(event.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(text)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if let period = event.periodText { detail(period, icon: "calendar") }
                    if !event.placeName.isEmpty { detail(event.placeName, icon: "mappin.and.ellipse") }
                    if !event.memo.isEmpty { detail(event.memo, icon: "note.text") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("押すと直せます")

            VStack(alignment: .trailing, spacing: 10) {
                Menu {
                    if event.planId == nil {
                        Button(action: onMakePlan) { Label("予定にする", systemImage: "calendar.badge.plus") }
                    }
                    if let url = LinkChip.normalized(event.linkURL) {
                        Link(destination: url) { Label("リンクを開く", systemImage: "safari") }
                    }
                    Button(action: onOpen) { Label("編集", systemImage: "pencil") }
                    Button(role: .destructive, action: onDelete) { Label("削除", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(text.opacity(0.6))
                        .frame(width: 36, height: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("\(event.title)のメニュー")

                if !event.isDone() {
                    Button(action: onMakePlan) {
                        Text("予定にする")
                            .font(.caption.weight(.bold))
                            .foregroundColor(accent)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(accent.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .themedCard(.large)
    }

    private func detail(_ value: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption2).frame(width: 14)
            Text(value).font(.caption).lineLimit(1)
        }
        .foregroundColor(text.opacity(0.7))
    }

    private var statusLabel: some View {
        let isUrgent = event.planId == nil && event.isClosingSoon()
        let color = isUrgent ? ThemePreset.readableTint(theme.error, on: theme.cardBackground2) : text.opacity(0.65)
        return Text(statusText)
            .font(.caption2.weight(.bold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private var statusText: String {
        if event.planId != nil { return String(localized: "予定にしました") }
        switch event.status() {
        case .undated: return String(localized: "期間は未定")
        case .upcoming(let days): return String(localized: "あと\(days)日で始まる")
        case .open(daysLeft: 0): return String(localized: "今日まで")
        case .open(let days): return String(localized: "開催中・あと\(days)日")
        case .ended: return String(localized: "終了")
        }
    }
}
