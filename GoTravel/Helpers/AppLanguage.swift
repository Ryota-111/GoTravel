import Foundation

/// アプリの表示言語と、日付や数の書き方（4.1、英語に対応する土台）。
///
/// 今のアプリは日本語だけなので、`locale` はいつも ja_JP、`dateFormat` はいつも日本語の書式を返し、
/// 表示はこれまでと1文字も変わらない（端末を英語にしている人も、これまでどおり日本語の書き方）。
/// 英語の訳を入れると、アプリが英語で開いたときだけ英語の書き方になる。
/// ウィジェットからも使う（WidgetSnapshot.swift）
enum AppLanguage {
    /// アプリが今どの言語で開いているか（"ja" や "en"）。
    /// 訳が日本語しか無いうちは、端末の言語にかかわらず英語にはならない
    nonisolated static var code: String {
        Bundle.main.preferredLocalizations.first ?? "ja"
    }

    /// 英語で開いているか。英語の訳（en.lproj）が入るまでは、いつも false
    nonisolated static var isEnglish: Bool { code.hasPrefix("en") }

    /// 日付・時刻・数・通貨を書くときの決まり。日本語なら今までどおり ja_JP。
    /// 英語なら英語に、地域は端末の設定に合わせる（「12/2」「2 Dec」などの違い）
    nonisolated static var locale: Locale {
        guard isEnglish else { return Locale(identifier: "ja_JP") }
        let region = Locale.current.region?.identifier ?? "US"
        return Locale(identifier: "en_\(region)")
    }

    /// 日付の書式。日本語なら `japanese` をそのまま、英語なら `template`
    ///（`DateFormatter.dateFormat(fromTemplate:)` の部品。例 "MMMdE"）からその地域の書き方を作る
    nonisolated static func dateFormat(_ japanese: String, template: String) -> String {
        guard isEnglish else { return japanese }
        return DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale) ?? japanese
    }
}

extension String {
    /// 保存している日本語の値（テーマ名などの rawValue）を、画面に出すときだけ訳す。
    /// 値そのものは iCloud にこの日本語で入っているので変えない。訳は Localizable.xcstrings に手で入れてある
    nonisolated var localizedForDisplay: String {
        String(localized: String.LocalizationValue(self))
    }
}
