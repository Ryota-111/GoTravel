import SwiftUI

// MARK: - 編集画面の組み（4.5）

/// 編集画面の色。「基本情報を編集」「予約を編集」と同じ
struct AppEditorStyle {
    let theme: ThemePreset
    let colorScheme: ColorScheme

    /// 押せるもの・アイコンの色
    var accent: Color {
        theme.type == .whiteBlack ? .black : theme.primary
    }
    var text: Color { colorScheme == .dark ? theme.accent2 : theme.accent1 }
    var secondary: Color { theme.secondaryText }
    /// 入力欄の地
    var field: Color { colorScheme == .dark ? theme.backgroundDark : theme.backgroundLight }
    var error: Color { theme.error }
    var rule: Color { theme.secondaryText.opacity(0.15) }

    var background: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [theme.backgroundDark, theme.secondaryBackgroundDark]
                : [theme.backgroundLight, theme.secondaryBackgroundLight],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
}

/// 編集画面の外側：上に × と題、下に大きなボタン。アプリのほかの編集画面と同じ形にする
/// （割り勘・支出・精算の内訳が「Apple そのまま」に見えるというご意見から）
struct AppEditorScaffold<Content: View>: View {
    let title: String
    var actionTitle: String = String(localized: "保存")
    var actionIcon: String = "checkmark.circle.fill"
    var canAct = true
    let onClose: () -> Void
    let onAction: () -> Void
    @ViewBuilder let content: () -> Content

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private var style: AppEditorStyle { AppEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme) }

    var body: some View {
        ZStack {
            style.background.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        content()
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
                actionButton
            }
        }
        .readableFormWidth()
    }

    private var header: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .foregroundColor(style.text)
                    .imageScale(.medium)
                    .padding(8)
                    .background(style.text.opacity(0.1))
                    .clipShape(Circle())
            }
            .accessibilityLabel(Text("閉じる"))
            Spacer()
            Text(title)
                .font(.headline)
                .foregroundColor(style.text)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(style.accent.opacity(0.15))
    }

    private var actionButton: some View {
        Button(action: onAction) {
            HStack(spacing: 6) {
                Image(systemName: actionIcon)
                Text(actionTitle)
            }
            .font(.headline.weight(.bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(canAct ? style.accent : style.secondary)
                    .shadow(color: style.accent.opacity(0.4), radius: 8, x: 0, y: 4)
            )
            .animation(.easeInOut(duration: 0.2), value: canAct)
        }
        .buttonStyle(.plain)
        .disabled(!canAct)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(.ultraThinMaterial)
    }
}

/// 1区切り：アイコン付きの見出しと中身、下に薄い線
struct AppEditorSection<Content: View>: View {
    var title: String?
    var icon: String?
    var showsRule = true
    @ViewBuilder let content: () -> Content

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private var style: AppEditorStyle { AppEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                if let title {
                    AppEditorLabel(text: title, icon: icon ?? "circle")
                }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
            if showsRule {
                Rectangle().fill(style.rule).frame(height: 1)
            }
        }
    }
}

/// 見出し：色の付いたアイコンと太字
struct AppEditorLabel: View {
    let text: String
    let icon: String

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme

    private var style: AppEditorStyle { AppEditorStyle(theme: themeManager.currentTheme, colorScheme: colorScheme) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundColor(style.accent)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(style.text)
        }
    }
}
