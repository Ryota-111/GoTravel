import SwiftUI

/// ホームの欄を、出す・隠す・並べ替える画面（4.5、ご要望から）。変えたらすぐホームに反映する
struct HomeLayoutView: View {
    @AppStorage(HomeLayout.storageKey) private var layout = HomeLayout()
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    private var style: AppEditorStyle { AppEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme) }

    var body: some View {
        AppEditorScaffold(title: String(localized: "ホームをカスタマイズ"), actionTitle: String(localized: "完了"),
                          onClose: { dismiss() }, onAction: { dismiss() }) {
            Text("ホームに出す欄と、その順番を選べます。隠しても、入れた内容は消えません。")
                .font(.footnote)
                .foregroundColor(style.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 14)
            VStack(spacing: 10) {
                ForEach(layout.order) { row($0) }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: layout)
            Button("はじめの並びに戻す") { layout = HomeLayout() }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(style.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                .disabled(layout == HomeLayout())
                .opacity(layout == HomeLayout() ? 0.4 : 1)
        }
    }

    private func row(_ section: HomeSection) -> some View {
        let isVisible = layout.isVisible(section)
        return HStack(spacing: 12) {
            VStack(spacing: 2) {
                moveButton(section, by: -1, icon: "chevron.up", label: String(localized: "\(section.title)を上へ"))
                moveButton(section, by: 1, icon: "chevron.down", label: String(localized: "\(section.title)を下へ"))
            }
            Image(systemName: section.icon)
                .font(.body.weight(.semibold))
                .foregroundColor(isVisible ? style.accent : style.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(section.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(style.text)
                Text(section.detail)
                    .font(.caption)
                    .foregroundColor(style.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Toggle(section.title, isOn: Binding(get: { layout.isVisible(section) },
                                                set: { layout.setVisible($0, section) }))
                .labelsHidden()
                .tint(style.accent)
                .disabled(isVisible && !layout.canHide(section))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(style.field))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.medium).stroke(style.accent.opacity(isVisible ? 0.3 : 0.1), lineWidth: 1))
    }

    private func moveButton(_ section: HomeSection, by offset: Int, icon: String, label: String) -> some View {
        let canMove = layout.order.firstIndex(of: section).map { layout.order.indices.contains($0 + offset) } ?? false
        return Button { layout.move(section, by: offset) } label: {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundColor(style.text.opacity(canMove ? 0.8 : 0.2))
                .frame(width: 34, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canMove)
        .accessibilityLabel(label)
    }
}
