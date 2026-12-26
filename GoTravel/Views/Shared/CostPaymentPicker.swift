import SwiftUI

// MARK: - 人の丸（4.5）

/// 払った人の頭文字を、人ごとの色の丸で出す
struct MemberInitial: View {
    let name: String
    let color: Color
    var size: CGFloat = 32

    var body: some View {
        Circle()
            .fill(color.opacity(0.9))
            .overlay(
                Text(String(name.prefix(1)))
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundColor(.white)
            )
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    /// 人ごとの色。割り勘に入る人の並び順で決める（費用の画面・予約の画面・内訳で同じ色になる）
    static func color(for member: String, in members: [String]) -> Color {
        let palette: [Color] = [.blue, .orange, .green, .pink, .purple, .teal, .indigo, .brown]
        let index = members.firstIndex(of: member) ?? 0
        return palette[index % palette.count]
    }
}

// MARK: - 誰が払った？・誰の分？（4.5）

/// 払った人と、割り勘する人を、人の丸を押して選ぶ。
///
/// 以前は「払った人」「割り勘する人」をチェックの付いた表で選んでいて、分かりにくかった
/// （「操作が分かりにくい・しにくい・Apple そのまま感がある」というご意見から）。
/// 丸を押すだけで選べ、1人分の金額がその場で変わる。費用の画面と予約確認の画面で同じものを使う
struct CostPaymentPicker: View {
    @Binding var payer: String?
    /// 割り勘する人。空なら全員
    @Binding var sharers: Set<String>
    let members: [String]
    let name: (String) -> String
    /// 「まだ払っていない」を選べるか（予定・予約。足した支出はいつも払ったもの）
    var allowsUnpaid = true
    /// 1人分の金額（出せなければ nil）
    var shareText: (String) -> String? = { _ in nil }
    let ink: Color
    let faint: Color
    let tint: Color
    let fill: Color

    private var chosen: Set<String> { sharers.isEmpty ? Set(members) : sharers }
    private var isEveryone: Bool { chosen.count == members.count }
    private var isPayerOnly: Bool { payer.map { chosen == [$0] } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) {
                AppEditorLabel(text: String(localized: "誰が払った？"), icon: "person.fill")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(members, id: \.self) { member in
                            personButton(member, selected: payer == member, caption: nil) {
                                choosePayer(member)
                            }
                        }
                        if allowsUnpaid {
                            unpaidButton
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    AppEditorLabel(text: String(localized: "誰の分？"), icon: "person.2.fill")
                    Spacer()
                    quickChip(String(localized: "全員"), isOn: isEveryone) { sharers = [] }
                    quickChip(String(localized: "払った人だけ"), isOn: isPayerOnly) {
                        if let payer { sharers = members.count == 1 ? [] : [payer] }
                    }
                    .disabled(payer == nil)
                    .opacity(payer == nil ? 0.4 : 1)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(members, id: \.self) { member in
                            let isOn = chosen.contains(member)
                            personButton(member, selected: isOn, caption: isOn ? shareText(member) : String(localized: "なし"),
                                         check: true) {
                                toggle(member)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
            }
        }
    }

    /// 人の丸。選んでいれば色付きで輪が付き、選んでいなければ薄くする
    private func personButton(_ member: String, selected: Bool, caption: String?, check: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    MemberInitial(name: name(member), color: MemberInitial.color(for: member, in: members), size: 50)
                        .saturation(selected ? 1 : 0)
                        .opacity(selected ? 1 : 0.35)
                        .padding(3)
                        .overlay(Circle().stroke(selected ? tint : .clear, lineWidth: 2.5))
                    if check && selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white, tint)
                            .offset(x: 2, y: 2)
                    }
                }
                Text(name(member))
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundColor(selected ? ink : faint)
                    .lineLimit(1)
                if let caption {
                    Text(caption)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundColor(faint)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name(member))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var unpaidButton: some View {
        let selected = payer == nil
        return Button {
            payer = nil
            // 払った人がいなければ「払った人だけ」は使えない
            if isPayerOnly { sharers = [] }
        } label: {
            VStack(spacing: 6) {
                Circle()
                    .strokeBorder(selected ? tint : faint, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .overlay(Text("?").font(.headline).foregroundColor(selected ? tint : faint))
                    .frame(width: 50, height: 50)
                    .padding(3)
                    .overlay(Circle().stroke(selected ? tint : .clear, lineWidth: 2.5))
                Text("まだ")
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundColor(selected ? ink : faint)
            }
            .frame(minWidth: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "まだ払っていない"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func quickChip(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(isOn ? ThemePreset.readableText(on: tint) : tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(isOn ? tint : tint.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// 払った人だけの費用は、払った人を変えると新しく払った人だけの費用にする
    private func choosePayer(_ member: String) {
        let payerOnly = isPayerOnly
        payer = member
        if payerOnly { sharers = [member] }
    }

    /// 押した人を外す・戻す。全員に付いたら「全員」として持つ。最後の1人は外せない
    private func toggle(_ member: String) {
        var next = chosen
        if next.contains(member) {
            guard next.count > 1 else { return }
            next.remove(member)
        } else {
            next.insert(member)
        }
        sharers = next.count == members.count ? [] : next
    }
}
