import SwiftUI
import UIKit

/// 「AI と一緒に作る」画面（4.0）。
///
/// 条件を選ぶと、ChatGPT や Claude に貼るお願いの文を作る。コピーして AI のアプリを開き、
/// 返ってきた旅程を「AI の返事を取り込む」で貼ると、「旅程の文章から取り込む」と同じ確かめる画面に進む。
/// Travory は AI のサービスとつながない（送る文はユーザーが目で見てから、自分で AI に渡す）
struct AIPlanAssistView: View {
    let plan: TravelPlan
    /// AI の返事を貼ったとき（その文章）。呼んだ側で取り込みの画面を開く
    let onReply: (String) -> Void

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var party: ItineraryPrompt.Party?
    @State private var pace: ItineraryPrompt.Pace = .normal
    @State private var interests: [String] = []
    @State private var request = ""
    @State private var includesExisting = false
    @State private var copied = false
    @FocusState private var isRequestFocused: Bool

    private var theme: ThemePreset { themeManager.currentTheme }
    private var accent: Color { theme.actionFill }
    private var cardFill: Color { colorScheme == .dark ? theme.secondaryBackgroundDark : theme.secondaryBackgroundLight }
    private var hasExisting: Bool { plan.daySchedules.contains { !$0.scheduleItems.isEmpty } }

    private var prompt: ItineraryPrompt {
        var prompt = ItineraryPrompt(plan: plan, includesExisting: includesExisting)
        prompt.party = party
        prompt.pace = pace
        prompt.interests = interests
        prompt.request = request
        return prompt
    }

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? theme.backgroundDark : theme.backgroundLight).ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        Text("条件を選ぶと、AI に送るお願いの文を作ります。AI の返事をこの画面に戻って貼ると、日ごとの予定にまとめて入れられます。")
                            .font(.system(size: 13))
                            .foregroundColor(theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        haveReplySection

                        conditionSection
                        promptSection
                        replySection
                    }
                    .padding(20)
                }
            }
            .navigationTitle("AI と一緒に作る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { isRequestFocused = false }.bold()
                }
            }
        }
    }

    // MARK: - 1. 条件

    private var conditionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle(1, "条件を選ぶ")

            label("一緒に行く人")
            AIChipLayout {
                ForEach(ItineraryPrompt.Party.allCases) { option in
                    chip(option.rawValue.localizedForDisplay, isOn: party == option) { party = party == option ? nil : option }
                }
            }

            label("ペース")
            Picker("ペース", selection: $pace) {
                ForEach(ItineraryPrompt.Pace.allCases) { Text($0.rawValue.localizedForDisplay).tag($0) }
            }
            .pickerStyle(.segmented)

            label("したいこと（いくつでも）")
            AIChipLayout {
                ForEach(ItineraryPrompt.interestChoices, id: \.self) { option in
                    chip(option.localizedForDisplay, isOn: interests.contains(option)) {
                        if let index = interests.firstIndex(of: option) { interests.remove(at: index) } else { interests.append(option) }
                    }
                }
            }

            label("お願い（あれば）")
            TextField("例：首里城は必ず行きたい・車は使わない", text: $request, axis: .vertical)
                .focused($isRequestFocused)
                .font(.system(size: 14))
                .lineLimit(1...4)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))

            if hasExisting {
                Toggle(isOn: $includesExisting) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("もう入っている予定も伝える")
                            .font(.system(size: 14, weight: .semibold))
                        Text("飛行機や宿の時間に合わせて組んでもらえます。予定の時刻と名前が、お願いの文に入ります")
                            .font(.system(size: 11))
                            .foregroundColor(theme.secondaryText)
                    }
                }
                .tint(accent)
            }
        }
    }

    // MARK: - 2. お願いの文

    private var promptSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            stepTitle(2, "コピーして AI に送る")

            // 送る文は全部見られるように（途中で切らない）。長いときは枠の中でスクロールする
            ScrollView {
                Text(prompt.text)
                    .font(.system(size: 12))
                    .foregroundColor(theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 240)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
            .accessibilityLabel("お願いの文")

            ForEach(AIService.allCases) { service in
                Button {
                    copy()
                    if let url = service.url(prompt: prompt.text) { UIApplication.shared.open(url) }
                } label: {
                    actionLabel("コピーして \(service.name) を開く", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.plain)
            }

            Button { copy() } label: {
                actionLabel(copied ? "コピーしました" : "コピーだけする（ほかの AI に貼る）",
                            systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.plain)

            Label("この文は、あなたがコピーして AI に送るまで、どこにも送りません。", systemImage: "lock")
                .font(.system(size: 11))
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - もう AI の旅程があるとき

    /// AI で作った旅程が手元にあれば、条件を選ばずにすぐ取り込める（前の「旅程の文章から取り込む」の入口）
    private var haveReplySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AI で作った旅程がもう手元にあるとき")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(theme.text)
            HStack(spacing: 10) {
                PasteButton(payloadType: String.self) { strings in
                    guard let reply = strings.first, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    Task { @MainActor in
                        onReply(reply)
                        dismiss()
                    }
                }
                .tint(accent)
                .labelStyle(.titleAndIcon)
                Button("文章を入力する") {
                    onReply("")
                    dismiss()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(theme.tintedLabel(on: cardFill))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(cardFill))
    }

    // MARK: - 3. 返事を取り込む

    private var replySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            stepTitle(3, "AI の返事を取り込む")
            Text("AI の返事の旅程の枠にある「コピー」を押してから、ここを押してください。AI のアプリの共有メニューから「Travory」→「旅程として送る」でも取り込めます。")
                .font(.system(size: 12))
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            PasteButton(payloadType: String.self) { strings in
                guard let reply = strings.first, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                Task { @MainActor in
                    onReply(reply)
                    dismiss()
                }
            }
            .tint(accent)
            .labelStyle(.titleAndIcon)
        }
    }

    // MARK: - 部品

    private func copy() {
        UIPasteboard.general.string = prompt.text
        withAnimation { copied = true }
    }

    private func stepTitle(_ number: Int, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(ThemePreset.readableText(on: accent))
                .frame(width: 22, height: 22)
                .background(Circle().fill(accent))
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(theme.text)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(theme.secondaryText)
    }

    private func chip(_ text: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(isOn ? ThemePreset.readableText(on: accent) : theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(isOn ? accent : cardFill))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// AI を開くボタンはどれも同じ見た目（どの AI が上ということはないので）
    private func actionLabel(_ text: LocalizedStringKey, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(theme.tintedLabel(on: cardFill))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(accent.opacity(0.12)))
    }
}

/// お願いの文を渡す先の AI。文を最初から入れた状態で開けるアドレス（開けないときも、文はコピーしてある）
enum AIService: String, CaseIterable, Identifiable {
    case chatGPT
    case claude

    var id: String { rawValue }

    var name: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .claude: return "Claude"
        }
    }

    func url(prompt: String) -> URL? {
        var components: URLComponents?
        switch self {
        case .chatGPT: components = URLComponents(string: "https://chatgpt.com/")
        case .claude: components = URLComponents(string: "https://claude.ai/new")
        }
        components?.queryItems = [URLQueryItem(name: "q", value: prompt)]
        return components?.url
    }
}

/// 選ぶボタンを、幅に合わせて折り返して並べる
private struct AIChipLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
