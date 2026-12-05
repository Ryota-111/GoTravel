import Foundation
import SwiftUI

struct ThemePreset {
    // MARK: - Season
    /// 季節テーマ。その季節のあいだは未購入でも使える。
    enum Season: String, Codable, CaseIterable {
        case spring, summer, autumn, winter

        var displayName: String {
            switch self {
            case .spring: return String(localized: "春")
            case .summer: return String(localized: "夏")
            case .autumn: return String(localized: "秋")
            case .winter: return String(localized: "冬")
            }
        }

        var months: [Int] {
            switch self {
            case .spring: return [3, 4, 5]
            case .summer: return [6, 7, 8]
            case .autumn: return [9, 10, 11]
            case .winter: return [12, 1, 2]
            }
        }

        func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
            months.contains(calendar.component(.month, from: date))
        }
    }

    // MARK: - Theme Type
    enum ThemeType: String, Codable, CaseIterable {
        // 無料。既存ユーザーの見た目を変えないため、この3つは触らない。
        case originalColor = "デフォルトカラー"
        case whiteBlack = "白黒(白色メイン)"
        case pastelPink = "パステルピンク"

        // 有料。やわらかく大人っぽい配色（2.9 で追加）。
        // 新しいテーマを見つけてもらえるよう、追加テーマの先頭に置く（一覧はこの順に並ぶ）
        /// 3.1 で追加（名前と無料・有料は、作ってみてから決める。保存される値なので rawValue は変えない）
        case mocha = "モカ"
        case milkTea = "ミルクティー"
        case dustyRose = "くすみピンク"
        case afternoonTea = "アフタヌーンティー"
        case whiteGold = "ホワイトゴールド"

        // 有料。色だけで成立するもの。
        case aiKinari = "藍と生成り"
        case sumi = "墨"
        case sakura = "桜"
        case momiji = "紅葉"
        case setouchi = "瀬戸内"
        case yukiguni = "雪国"
        case yakouRessha = "夜行列車"

        // 有料。書体と形も変わるもの。
        case retroTravel = "レトロ・トラベル"
        case guidebook = "ガイドブック"
        case passport = "パスポート"
        case film = "フィルム"
        case morningAirport = "早朝の空港"
        case mountainHut = "山小屋"
        case neonNight = "ネオン夜市"


        var displayName: String { rawValue.localizedForDisplay }

        /// 追加テーマかどうか。既存の3つは無料のまま据え置く。
        var isPremium: Bool {
            switch self {
            case .originalColor, .whiteBlack, .pastelPink: return false
            default: return true
            }
        }

        /// 季節テーマなら、その季節。
        var season: Season? {
            switch self {
            case .sakura: return .spring
            case .setouchi: return .summer
            case .momiji: return .autumn
            case .yukiguni: return .winter
            default: return nil
            }
        }

        var subtitle: String {
            switch self {
            case .originalColor: return String(localized: "標準の配色")
            case .whiteBlack: return String(localized: "白と黒だけ")
            case .pastelPink: return String(localized: "やわらかいピンク")
            case .aiKinari: return String(localized: "藍染の濃淡と、晒していない布の色")
            case .sumi: return String(localized: "色を使わず、濃さで分ける。朱は記念日だけ")
            case .sakura: return String(localized: "桜と若草と藤。春のいろ")
            case .momiji: return String(localized: "柿・黄金・臙脂。秋のいろ")
            case .setouchi: return String(localized: "凪いだ海と砂。夏のいろ")
            case .yukiguni: return String(localized: "ほとんど無彩色。冬のいろ")
            case .yakouRessha: return String(localized: "濃紺の車内に、琥珀の読書灯")
            case .retroTravel: return String(localized: "紙の色に朱と藍。切符とスタンプ")
            case .guidebook: return String(localized: "紙の地図の配色。道路の黄、水の青")
            case .passport: return String(localized: "旅券の濃紺と、箔押しの金")
            case .film: return String(localized: "退色したシアンと、黄ばんだ紙")
            case .morningAirport: return String(localized: "白とガラスの青。影を持たない")
            case .mountainHut: return String(localized: "深緑と樹皮、地形図の紙")
            case .neonNight: return String(localized: "黒地にシアンとマゼンタ。常に暗い")
            case .mocha: return String(localized: "生成りの地に、モカとチャコール。写真が映える")
            case .milkTea: return String(localized: "ミルクティーとラテ、キャラメルとココア。茶色だけで")
            case .dustyRose: return String(localized: "ドライフラワーのくすんだ薔薇。ピンクの濃淡で")
            case .afternoonTea: return String(localized: "白い器にフランボワーズ。金の縁取り")
            case .whiteGold: return String(localized: "白と金だけ。ホテルのラウンジのように")
            }
        }

        /// 明暗の扱い。
        ///
        /// **追加テーマはダークモードに対応しない。** 紙・切符・旅券といった
        /// 「そのものの色」を写した配色なので、暗く沈めると成立しなくなる。
        /// 端末の設定にかかわらず、いつも同じ見た目になるよう明暗を固定する。
        /// 暗いことが前提のネオン夜市だけダーク固定。
        ///
        /// 既定の3テーマ（デフォルトカラー）だけがシステムに従う。
        var preferredColorScheme: ColorScheme? {
            switch self {
            case .originalColor: return nil     // システムに従う
            case .neonNight: return .dark       // 暗いことが前提の配色
            default: return .light              // 追加テーマと白黒・パステルはライト固定
            }
        }

        static var freeCases: [ThemeType] { allCases.filter { !$0.isPremium } }
        static var premiumCases: [ThemeType] { allCases.filter { $0.isPremium } }
    }

    // MARK: - Properties
    let type: ThemeType

    // MARK: - 主カラー
    var primary: Color
    var secondary: Color
    var tertiary: Color
    
    // MARK: - 逆主カラー(反転)
    var xprimary: Color
    var xsecondary: Color
    
    // MARK: - 逆主カラー
    var yprimary: Color
    var ysecondary: Color

    // MARK: - ボックスの背景の色
    var backgroundLight: Color
    var secondaryBackgroundLight: Color
    var backgroundDark: Color
    var secondaryBackgroundDark: Color
    var tertiaryBackground: Color
    var separatorLight: Color
    var separatorDark: Color

    // MARK: - テキストの色
    var text: Color
    var secondaryText: Color
    var tertiaryText: Color
    var budgetLightText: Color
    var budgetDarkText: Color

    // MARK: - Accent Colors
    var accent1: Color
    var accent2: Color
    var accent3: Color

    // MARK: - Functional Colors
    var success: Color
    var warning: Color
    var error: Color
    var info: Color

    // MARK: - カードの背景や縁や影の色
    var cardBackground1: Color
    var cardBackground2: Color
    var cardBorder: Color
    var shadow: Color

    // MARK: - グラデーションの色（ライトモードとダークモード）
    var gradientLight: Color
    var gradientDark: Color
    var light: Color
    var dark: Color
    
    // MARK: - plansの予定
    var dailyPlanColor: Color
    /// 記念日。青（おでかけ）とオレンジ（日常）のどちらとも衝突しない3つ目
    var anniversaryPlanColor: Color = Color(red: 1.0, green: 0.18, blue: 0.33)
    var outingPlanColor: Color
    var travelColor: Color
    
    // MARK: - Album Color
    var japan: Color
    var travel: Color
    var family: Color
    var landscape: Color
    var food: Color
    var custom: Color

    // MARK: - Initializer
    init(type: ThemeType) {
        self.type = type

        switch type {
        case .originalColor:
            primary = Color.blue
            secondary = Color.orange
            tertiary = Color.white
            
            xprimary = Color.blue
            xsecondary = Color.orange
            
            yprimary = Color.blue
            ysecondary = Color.orange
            
            backgroundLight = Color(red: 1, green: 1, blue: 1)
            secondaryBackgroundLight = Color(red: 0.95, green: 0.95, blue: 0.97)
            // 純黒(0.0)をやめる。白文字がにじんで読みにくいうえ、
            // ダークモードで影を消している画面（`colorScheme == .dark ? .clear : ...`）が多く、
            // カードとの差が色だけで付く。地を持ち上げたぶん、カード側も少し上げて段差を保つ
            backgroundDark = Color(red: 0.07, green: 0.07, blue: 0.08)
            secondaryBackgroundDark = Color(red: 0.13, green: 0.13, blue: 0.14)
            tertiaryBackground = Color(red: 0.85, green: 0.88, blue: 0.96)
            separatorLight = Color(red: 0.24, green: 0.24, blue: 0.26).opacity(0.29)
            separatorDark = Color(red: 0.33, green: 0.33, blue: 0.35).opacity(0.6)
            
            text = Color(white: 0.1)
            secondaryText = Color(white: 0.4)
            tertiaryText = Color(white: 0.6)
            budgetLightText = Color(white: 0.4)
            budgetDarkText = Color.white.opacity(0.7)
            
            accent1 = Color.black
            accent2 = Color.white
            accent3 = Color.gray
            
            success = Color.green
            warning = Color.orange
            error = Color.red
            info = Color.blue
            
            cardBackground1 = Color.white.opacity(0.08)
            cardBackground2 = Color.white.opacity(0.6)
            cardBorder = Color.blue.opacity(0.3)
            shadow = Color.blue.opacity(0.2)
            
            gradientLight = Color.blue.opacity(0.6)
            gradientDark = Color.blue.opacity(0.7)
            light = Color.white
            dark = Color.black
            
            dailyPlanColor = Color.orange
            outingPlanColor = Color.blue
            travelColor = Color.green
            
            japan = Color.blue
            travel = Color.orange
            family = Color.pink
            landscape = Color.green
            food = Color.red
            custom = Color.purple
            
        case .whiteBlack:
            primary = Color.white
            secondary = Color.black
            tertiary = Color.white
            
            xprimary = Color.black
            xsecondary = Color.black
            
            yprimary = Color.white
            ysecondary = Color.white
            
            backgroundLight = Color(red: 1, green: 1, blue: 1)
            secondaryBackgroundLight = Color(red: 0.95, green: 0.95, blue: 0.97)
            backgroundDark = Color(red: 1, green: 1, blue: 1)
            secondaryBackgroundDark = Color(red: 0.95, green: 0.95, blue: 0.97)
            tertiaryBackground = Color(white: 0.9)
            separatorLight = Color(red: 0.24, green: 0.24, blue: 0.26).opacity(0.29)
            separatorDark = Color(red: 0.24, green: 0.24, blue: 0.26).opacity(0.29)
            
            text = Color.black
            secondaryText = Color.gray
            tertiaryText = Color(white: 0.5)
            budgetLightText = Color(white: 0.4)
            budgetDarkText = Color(white: 0.4)
            
            accent1 = Color.black
            accent2 = Color.black
            accent3 = Color.gray
            
            success = Color.green
            warning = Color.orange
            error = Color.red
            info = Color.blue
            
            cardBackground1 = Color.black.opacity(0.08)
            cardBackground2 = Color.black.opacity(0.08)
            cardBorder = Color.black.opacity(0.3)
            shadow = Color.black.opacity(0.15)
            
            gradientLight = Color.white
            gradientDark = Color.white
            light = Color.white
            dark = Color.white
            
            dailyPlanColor = Color.orange
            outingPlanColor = Color.blue
            travelColor = Color.green
            
            japan = Color.black
            travel = Color.black
            family = Color.black
            landscape = Color.black
            food = Color.black
            custom = Color.black
            
        case .pastelPink:
            // primary/secondary は白文字を載せるボタン・バッジの塗りに使われるため、
            // 白文字が読める濃さのローズピンクにする（薄いピンクだと白文字が消える）
            primary = Color(red: 0.85, green: 0.38, blue: 0.52)
            secondary = Color(red: 0.89, green: 0.44, blue: 0.57)
            tertiary = Color(red: 1.0, green: 0.92, blue: 0.94)

            xprimary = Color(red: 0.85, green: 0.38, blue: 0.52)
            xsecondary = Color(red: 0.89, green: 0.44, blue: 0.57)

            yprimary = Color(red: 0.85, green: 0.38, blue: 0.52)
            ysecondary = Color(red: 0.89, green: 0.44, blue: 0.57)

            backgroundLight = Color(red: 1, green: 1, blue: 1)
            secondaryBackgroundLight = Color(red: 0.98, green: 0.94, blue: 0.96)
            backgroundDark = Color(red: 1, green: 1, blue: 1)
            secondaryBackgroundDark = Color(red: 0.98, green: 0.94, blue: 0.96)
            tertiaryBackground = Color(red: 1.0, green: 0.88, blue: 0.85)
            separatorLight = Color(red: 0.24, green: 0.24, blue: 0.26).opacity(0.29)
            separatorDark = Color(red: 0.24, green: 0.24, blue: 0.26).opacity(0.29)

            text = Color(red: 0.2, green: 0.2, blue: 0.2)
            secondaryText = Color(red: 0.5, green: 0.4, blue: 0.45)
            tertiaryText = Color(red: 0.6, green: 0.5, blue: 0.55)
            budgetLightText = Color(white: 0.4)
            budgetDarkText = Color(white: 0.4)

            accent1 = Color(red: 0.2, green: 0.2, blue: 0.2)
            // このテーマは背景（gradientDark/dark）が白のため、
            // accent2 を白にすると文字が背景に溶けて見えなくなる。
            // 白背景で読め、かつ白文字を載せられる濃いローズにする
            accent2 = Color(red: 0.78, green: 0.33, blue: 0.45)
            accent3 = Color(red: 0.5, green: 0.4, blue: 0.45)

            success = Color.green
            warning = Color.orange
            error = Color.red
            info = Color.blue

            cardBackground1 = Color(red: 255/255, green: 209/255, blue: 220/255).opacity(0.08)
            cardBackground2 = Color(red: 255/255, green: 209/255, blue: 220/255).opacity(0.08)
            cardBorder = Color(red: 0.89, green: 0.44, blue: 0.57).opacity(0.4)
            shadow = Color(red: 0.85, green: 0.38, blue: 0.52).opacity(0.15)
            
            gradientLight = Color.white
            gradientDark = Color.white
            light = Color.white
            dark = Color.white
            
            dailyPlanColor = Color.orange
            outingPlanColor = Color.blue
            travelColor = Color.green
            
            japan    = Color(red: 0.87, green: 0.37, blue: 0.50)   // ローズ
            travel   = Color(red: 0.55, green: 0.52, blue: 0.85)   // ラベンダーブルー
            family   = Color(red: 0.95, green: 0.60, blue: 0.42)   // コーラルピーチ
            landscape = Color(red: 0.40, green: 0.72, blue: 0.55)  // セージグリーン
            food     = Color(red: 0.90, green: 0.38, blue: 0.38)   // ウォームレッド
            custom   = Color(red: 0.70, green: 0.50, blue: 0.88)   // ライラック

        default:
            // 追加テーマは Palette から組み立てる。
            // 1テーマあたり13色を決めれば、残りはここで導出される。
            let p = Palette.forType(type)

            primary = p.accent
            secondary = p.planDaily
            tertiary = p.surfaceLight

            xprimary = p.accent
            xsecondary = p.planDaily

            yprimary = p.accent
            ysecondary = p.planDaily

            backgroundLight = p.bgLight
            secondaryBackgroundLight = p.paper2 ?? p.surfaceLight
            backgroundDark = p.bgDark
            secondaryBackgroundDark = p.surfaceDark
            tertiaryBackground = p.accent.opacity(0.12)
            separatorLight = p.rule ?? p.ink.opacity(0.14)
            separatorDark = Color.white.opacity(0.16)

            text = p.ink
            secondaryText = p.ink2
            tertiaryText = p.ink3
            budgetLightText = p.ink2
            budgetDarkText = p.inkDark.opacity(0.7)

            // accent1 はライトモード、accent2 はダークモードの文字色として使われている
            accent1 = p.ink
            accent2 = p.inkDark
            accent3 = p.ink3

            // 機能色は意味が伝わることが優先なので、テーマに寄せすぎない
            success = Color.green
            warning = Color.orange
            error = Color.red
            info = p.accent

            cardBackground1 = p.accent.opacity(0.08)
            cardBackground2 = p.surfaceLight
            cardBorder = p.rule ?? p.accent.opacity(0.28)
            shadow = p.accent.opacity(0.18)

            gradientLight = p.bgLight
            gradientDark = p.surfaceLight
            light = p.bgLight
            dark = p.bgDark

            dailyPlanColor = p.planDaily
            outingPlanColor = p.planOuting
            travelColor = p.planTravel

            japan = p.album[0]
            travel = p.album[1]
            family = p.album[2]
            landscape = p.album[3]
            food = p.album[4]
            custom = p.album[5]
        }
    }
}

// MARK: - Identifiable
extension ThemePreset.ThemeType: Identifiable {
    var id: String { rawValue }
}

// MARK: - Palette
extension ThemePreset {
    /// 追加テーマの配色。ここに1組足せばテーマが1つ増える。
    struct Palette {
        var bgLight: Color
        var surfaceLight: Color
        var bgDark: Color
        var surfaceDark: Color

        var ink: Color
        var ink2: Color
        var ink3: Color

        /// ダークモードでの文字色。accent2 として使われる
        var inkDark: Color
        var inkDark2: Color

        /// 主役の色。ボタンや選択状態に使われる
        var accent: Color

        /// 予定の3種類。並んだときに判別できることが条件
        var planOuting: Color
        var planDaily: Color
        var planTravel: Color

        /// アルバムの6色。japan / travel / family / landscape / food / custom の順
        var album: [Color]

        /// 罫と破線の色。紙もののテーマは、文字を薄めた色ではなく専用の色を持つ。
        /// 指定しなければ ink から導出する
        var rule: Color? = nil

        /// 地色とは別の、もう一段沈んだ紙の色。タブバーなどに敷く。
        /// 指定しなければ surfaceLight を使う
        var paper2: Color? = nil

        static func forType(_ type: ThemeType) -> Palette {
            switch type {
            case .aiKinari:
                return Palette(
                    bgLight: hex(0xF4F1E8), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x10161D), surfaceDark: hex(0x1A2129),
                    ink: hex(0x1B2733), ink2: hex(0x6B7683), ink3: hex(0x9AA3AD),
                    inkDark: hex(0xEDEFF2), inkDark2: hex(0x8D97A2),
                    accent: hex(0x21456E),
                    planOuting: hex(0x21456E), planDaily: hex(0x4E8A8B), planTravel: hex(0xA33B4B),
                    album: [hex(0x21456E), hex(0x4E8A8B), hex(0xA33B4B),
                            hex(0x5C7A4E), hex(0xB5793A), hex(0x6B5B8E)]
                )

            case .sumi:
                return Palette(
                    bgLight: hex(0xFAFAF8), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x0B0C0E), surfaceDark: hex(0x16181B),
                    ink: hex(0x14161A), ink2: hex(0x70747A), ink3: hex(0x9CA0A6),
                    inkDark: hex(0xF2F2F0), inkDark2: hex(0x8A8D92),
                    accent: hex(0x3A3F47),
                    planOuting: hex(0x3A3F47), planDaily: hex(0x8B9098), planTravel: hex(0xB03A2E),
                    album: [hex(0x2A2E35), hex(0x4A4F57), hex(0x6A6F77),
                            hex(0x8B9098), hex(0xB03A2E), hex(0xA8ADB4)]
                )

            case .sakura:
                return Palette(
                    bgLight: hex(0xFBF6F5), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x161014), surfaceDark: hex(0x211A20),
                    ink: hex(0x2B2028), ink2: hex(0x7A6C74), ink3: hex(0xA79AA1),
                    inkDark: hex(0xF5EEF1), inkDark2: hex(0xA2949B),
                    accent: hex(0xC96F8B),
                    planOuting: hex(0xC96F8B), planDaily: hex(0x8AA65B), planTravel: hex(0x8C7BB5),
                    album: [hex(0xC96F8B), hex(0x8AA65B), hex(0x8C7BB5),
                            hex(0xD98F7A), hex(0x6F9BB5), hex(0xB58BA8)]
                )

            case .momiji:
                return Palette(
                    bgLight: hex(0xF6F1EA), surfaceLight: hex(0xFFFDF9),
                    bgDark: hex(0x1A1512), surfaceDark: hex(0x241D19),
                    ink: hex(0x2A211C), ink2: hex(0x77685F), ink3: hex(0xA4968C),
                    inkDark: hex(0xF2E9E0), inkDark2: hex(0xA2938A),
                    accent: hex(0xC05621),
                    planOuting: hex(0xC05621), planDaily: hex(0xC99A2E), planTravel: hex(0x7E2536),
                    album: [hex(0xC05621), hex(0xC99A2E), hex(0x7E2536),
                            hex(0x6B7A3A), hex(0x8A5A3C), hex(0x9C6B4A)]
                )

            case .setouchi:
                return Palette(
                    bgLight: hex(0xF4F7F5), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x0C1315), surfaceDark: hex(0x16211F),
                    ink: hex(0x1B2A2E), ink2: hex(0x66787C), ink3: hex(0x95A4A7),
                    inkDark: hex(0xEAF1EF), inkDark2: hex(0x8DA09E),
                    accent: hex(0x3E8FA8),
                    planOuting: hex(0x3E8FA8), planDaily: hex(0xC9A66B), planTravel: hex(0xD96A5C),
                    album: [hex(0x3E8FA8), hex(0xC9A66B), hex(0xD96A5C),
                            hex(0x5FA88C), hex(0x7F9AB5), hex(0xB58A5C)]
                )

            case .yukiguni:
                return Palette(
                    bgLight: hex(0xF7F9FB), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x0D1218), surfaceDark: hex(0x171E26),
                    ink: hex(0x1A2430), ink2: hex(0x6D7885), ink3: hex(0x9AA4AF),
                    inkDark: hex(0xEEF3F8), inkDark2: hex(0x909BA6),
                    accent: hex(0x3E76A6),
                    planOuting: hex(0x3E76A6), planDaily: hex(0x8C8F98), planTravel: hex(0xA94E67),
                    album: [hex(0x3E76A6), hex(0x8C8F98), hex(0xA94E67),
                            hex(0x5B8C8C), hex(0x7A6E96), hex(0x9C8B7A)]
                )

            case .yakouRessha:
                return Palette(
                    bgLight: hex(0xE9ECF2), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x10131A), surfaceDark: hex(0x1A1F2A),
                    ink: hex(0x171B24), ink2: hex(0x6A7181), ink3: hex(0x99A0AE),
                    inkDark: hex(0xE8EAF0), inkDark2: hex(0x8E96A6),
                    accent: hex(0xC98A2E),
                    planOuting: hex(0xC98A2E), planDaily: hex(0x6E8CB5), planTravel: hex(0xC4566A),
                    album: [hex(0xC98A2E), hex(0x6E8CB5), hex(0xC4566A),
                            hex(0x5C8C7A), hex(0x8A7BA8), hex(0xA88A5C)]
                )

            case .retroTravel:
                return Palette(
                    // 値はデザイン案の実測値をそのまま入れている
                    bgLight: hex(0xEFE6D3), surfaceLight: hex(0xFAF4E6),
                    bgDark: hex(0x1B2229), surfaceDark: hex(0x242D35),
                    ink: hex(0x22303A), ink2: hex(0x4E5F69), ink3: hex(0x9AA39E),
                    inkDark: hex(0xEDE3CE), inkDark2: hex(0x9A968C),
                    accent: hex(0xB24A34),
                    planOuting: hex(0x2E6B62), planDaily: hex(0xB8862F), planTravel: hex(0xB24A34),
                    album: [hex(0x2E6B62), hex(0xB8862F), hex(0xB24A34),
                            hex(0x6B7A4A), hex(0x8A6A45), hex(0x6B5B7A)],
                    rule: hex(0xC7B99F), paper2: hex(0xE5D9C0)
                )

            case .guidebook:
                return Palette(
                    bgLight: hex(0xFBF8F0), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x14140F), surfaceDark: hex(0x1E1E17),
                    ink: hex(0x2A2A24), ink2: hex(0x74746A), ink3: hex(0xA0A096),
                    inkDark: hex(0xF1F1E8), inkDark2: hex(0x98988C),
                    accent: hex(0x2E7D9A),
                    planOuting: hex(0x2E7D9A), planDaily: hex(0xC79A1E), planTravel: hex(0xC4453A),
                    album: [hex(0x2E7D9A), hex(0xC79A1E), hex(0xC4453A),
                            hex(0x5C9A55), hex(0x7A6E96), hex(0xB5793A)]
                )

            case .passport:
                return Palette(
                    bgLight: hex(0xF2F0EA), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x0B0E1A), surfaceDark: hex(0x141931),
                    ink: hex(0x1A2340), ink2: hex(0x6A7085), ink3: hex(0x9AA0B0),
                    inkDark: hex(0xEDEFF6), inkDark2: hex(0x8E93A8),
                    accent: hex(0x24305C),
                    planOuting: hex(0x24305C), planDaily: hex(0xA8843C), planTravel: hex(0x9E3B34),
                    album: [hex(0x24305C), hex(0xA8843C), hex(0x9E3B34),
                            hex(0x3D6B5A), hex(0x6B5B8E), hex(0x8A6A45)]
                )

            case .film:
                return Palette(
                    bgLight: hex(0xEDE8DE), surfaceLight: hex(0xF6F2E9),
                    bgDark: hex(0x17150F), surfaceDark: hex(0x201D16),
                    ink: hex(0x2B2823), ink2: hex(0x77726A), ink3: hex(0xA39D93),
                    inkDark: hex(0xEFE9DC), inkDark2: hex(0x9C9588),
                    accent: hex(0x5E8C8E),
                    planOuting: hex(0x5E8C8E), planDaily: hex(0xD8A93F), planTravel: hex(0xB85C4A),
                    album: [hex(0x5E8C8E), hex(0xD8A93F), hex(0xB85C4A),
                            hex(0x7A8C5E), hex(0x8A7B6E), hex(0xA88A6E)]
                )

            case .morningAirport:
                return Palette(
                    bgLight: hex(0xF2F6FA), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x0A0F16), surfaceDark: hex(0x131A24),
                    ink: hex(0x16202B), ink2: hex(0x667484), ink3: hex(0x94A0AD),
                    inkDark: hex(0xEDF2F7), inkDark2: hex(0x8B98A6),
                    accent: hex(0x2C7BE5),
                    planOuting: hex(0x2C7BE5), planDaily: hex(0x34ADB4), planTravel: hex(0xE08A2E),
                    album: [hex(0x2C7BE5), hex(0x34ADB4), hex(0xE08A2E),
                            hex(0x4CAF7D), hex(0x8A7BC4), hex(0xE0645A)]
                )

            case .mountainHut:
                return Palette(
                    bgLight: hex(0xF1EEE7), surfaceLight: hex(0xFAF8F3),
                    bgDark: hex(0x12150F), surfaceDark: hex(0x1C2018),
                    ink: hex(0x23291F), ink2: hex(0x6E7367), ink3: hex(0x9BA093),
                    inkDark: hex(0xEDEFE7), inkDark2: hex(0x979C8E),
                    accent: hex(0x3D6B45),
                    planOuting: hex(0x3D6B45), planDaily: hex(0x8A6A45), planTravel: hex(0xA5432F),
                    album: [hex(0x3D6B45), hex(0x8A6A45), hex(0xA5432F),
                            hex(0x5C7A8A), hex(0x7A6E4A), hex(0x8A5B6E)]
                )

            case .neonNight:
                // ダーク固定なので、明暗どちらの側も暗い値を入れる
                return Palette(
                    bgLight: hex(0x0A0A10), surfaceLight: hex(0x15131F),
                    bgDark: hex(0x0A0A10), surfaceDark: hex(0x15131F),
                    ink: hex(0xF2EEF8), ink2: hex(0x9B93AC), ink3: hex(0x6E6480),
                    inkDark: hex(0xF2EEF8), inkDark2: hex(0x9B93AC),
                    accent: hex(0x2FE0D0),
                    planOuting: hex(0x2FE0D0), planDaily: hex(0xFF4D8D), planTravel: hex(0xFFD23F),
                    album: [hex(0x2FE0D0), hex(0xFF4D8D), hex(0xFFD23F),
                            hex(0x7B5CFF), hex(0x4DFF9A), hex(0xFF7A3D)]
                )

            case .mocha:
                // 生成り・サンド・モカ・チャコールの4色。茶色だけのミルクティーと分けるため、
                // 文字と予定の1つはチャコールで締め、モカはボタンと印に使う
                return Palette(
                    bgLight: hex(0xF1ECE6), surfaceLight: hex(0xFBF8F4),
                    bgDark: hex(0x1C1A18), surfaceDark: hex(0x272421),
                    ink: hex(0x2A2623), ink2: hex(0x786B62), ink3: hex(0xB2A598),
                    inkDark: hex(0xF1ECE6), inkDark2: hex(0xB2A598),
                    accent: hex(0x8A5F43),
                    planOuting: hex(0x2F2B28), planDaily: hex(0xA88D74), planTravel: hex(0x8A5F43),
                    album: [hex(0x8A5F43), hex(0x2F2B28), hex(0xA88D74),
                            hex(0x6B5446), hex(0xC4AE98), hex(0x4C4541)],
                    rule: hex(0xDDD2C6)
                )

            case .milkTea:
                // カフェのミルクティー。茶色だけでまとめる（ミルクティー・ラテ・キャラメル・ココア）。
                // 赤みを入れると、アフタヌーンティーと見分けがつかなくなる
                return Palette(
                    bgLight: hex(0xEEE2D4), surfaceLight: hex(0xFBF5EE),
                    bgDark: hex(0x1E1712), surfaceDark: hex(0x2A211B),
                    ink: hex(0x3B2A1F), ink2: hex(0x82695A), ink3: hex(0xB09B8A),
                    inkDark: hex(0xEEE2D4), inkDark2: hex(0xB09B8A),
                    accent: hex(0x84552F),
                    planOuting: hex(0x84552F), planDaily: hex(0xB08D6C), planTravel: hex(0xA4703F),
                    album: [hex(0x84552F), hex(0xB08D6C), hex(0xA4703F),
                            hex(0x6B5243), hex(0xC9A47C), hex(0x947766)],
                    rule: hex(0xD6C2AC)
                )

            case .dustyRose:
                // ドライフラワー。くすんだ薔薇を主役に、ピンクの濃淡（ローズ・ピーチ・モーヴ）だけで分ける。
                // 地もほんのり薔薇色にする
                return Palette(
                    bgLight: hex(0xF5E8E8), surfaceLight: hex(0xFFF8F8),
                    bgDark: hex(0x1C1517), surfaceDark: hex(0x271E21),
                    ink: hex(0x3E2A30), ink2: hex(0x8D7278), ink3: hex(0xB9A0A6),
                    inkDark: hex(0xF5E8E8), inkDark2: hex(0xB9A0A6),
                    accent: hex(0xA65D6E),
                    planOuting: hex(0xC48394), planDaily: hex(0xD4998C), planTravel: hex(0xA65D6E),
                    album: [hex(0xA65D6E), hex(0xC48394), hex(0xD4998C),
                            hex(0x9A7088), hex(0xE0AFB3), hex(0x8E5361)],
                    rule: hex(0xE8CDD1)
                )

            case .afternoonTea:
                // ホテルのアフタヌーンティー。白に近いアイボリーの地に、主役はフランボワーズ。
                // 金は縁取りの罫だけに使う（茶色でまとめたミルクティーと見分けるため）
                return Palette(
                    bgLight: hex(0xFCFAF6), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x1A1714), surfaceDark: hex(0x24201B),
                    ink: hex(0x2B2527), ink2: hex(0x7A6F72), ink3: hex(0xA99FA2),
                    inkDark: hex(0xFCFAF6), inkDark2: hex(0xA99FA2),
                    accent: hex(0x9C3454),
                    planOuting: hex(0x9C3454), planDaily: hex(0x5F8579), planTravel: hex(0xB2426A),
                    album: [hex(0x9C3454), hex(0x5F8579), hex(0xB2426A),
                            hex(0x4F6A8F), hex(0xC9A35C), hex(0x7E5A86)],
                    rule: hex(0xCBAA62)
                )

            case .whiteGold:
                // 白と金だけで組むラグジュアリー。黒や灰色は使わず、金の濃淡（シャンパン〜アンティーク）で分ける。
                // 文字も金になじむ焦げ茶寄りの黒にする。
                // 金はそのまま文字にすると白地で薄いので、差し色はやや深い金にしている
                return Palette(
                    bgLight: hex(0xFFFDF8), surfaceLight: hex(0xFFFFFF),
                    bgDark: hex(0x15130F), surfaceDark: hex(0x1F1C17),
                    ink: hex(0x2E2616), ink2: hex(0x8A7A55), ink3: hex(0xB9AB86),
                    inkDark: hex(0xFFFDF8), inkDark2: hex(0xB9AB86),
                    accent: hex(0x9C7A2B),
                    planOuting: hex(0x9C7A2B), planDaily: hex(0xC9AE6A), planTravel: hex(0xB89443),
                    album: [hex(0xB89443), hex(0xD7C08A), hex(0x9C7A2B),
                            hex(0xE6D6AA), hex(0x7E6127), hex(0xC7A25E)],
                    rule: hex(0xD9C285)
                )

            case .originalColor, .whiteBlack, .pastelPink:
                // 無料の3つは init 側で直接定義しているので、ここには来ない
                return Palette(
                    bgLight: .white, surfaceLight: .white,
                    bgDark: .black, surfaceDark: .black,
                    ink: .black, ink2: .gray, ink3: .gray,
                    inkDark: .white, inkDark2: .gray,
                    accent: .blue,
                    planOuting: .blue, planDaily: .orange, planTravel: .green,
                    album: [.blue, .orange, .pink, .green, .red, .purple]
                )
            }
        }

        private static func hex(_ value: UInt32) -> Color {
            Color(
                red: Double((value & 0xFF0000) >> 16) / 255.0,
                green: Double((value & 0x00FF00) >> 8) / 255.0,
                blue: Double(value & 0x0000FF) / 255.0
            )
        }
    }
}

// MARK: - コントラストを保証する色

extension ThemePreset {
    /// primary の代わりに使う、背景と必ず差がつく色。
    /// 塗りつぶしボタンの背景のほか、背景の上に直接置く文字・枠線・選択状態にも使う。
    /// 白黒テーマの primary は白で、背景も白いため、そのまま使うと消える
    var actionFill: Color {
        switch type {
        case .whiteBlack: return .black
        default:
            // 明るい地のテーマで primary が地に近すぎるときは、読める濃さまで寄せる。
            // 夜行列車の金色（地との比 2.48）がこれにあたり、リンクの文字も塗りのボタンも読みにくかった。
            // 色相と鮮やかさは保つので、テーマの印象は変わらない
            guard type.preferredColorScheme == .light,
                  Self.contrastRatio(primary, backgroundLight) < 3.0 else { return primary }
            return Self.readableTint(primary, on: backgroundLight)
        }
    }

    /// 差し色を薄く敷いた面（`actionFill.opacity(0.12)`）に、差し色の文字を置くときの色。
    /// そのまま置くと、明るい差し色のテーマで比が 3 を切る（デフォルトカラーで 2.76）
    func tintedLabel(on base: Color, opacity: CGFloat = 0.12) -> Color {
        Self.readableTint(actionFill, on: Self.composite(actionFill, over: base, opacity: opacity))
    }

    /// 半透明の色を、下の色に重ねたときの色（比を測るために使う）
    static func composite(_ color: Color, over base: Color, opacity: CGFloat = 1) -> Color {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        UIColor(base).getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        UIColor(color).getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let a = a2 * opacity
        return Color(red: r1 + (r2 - r1) * a, green: g1 + (g2 - g1) * a, blue: b1 + (b2 - b1) * a)
    }

    /// `cardBackground2`（半透明）を敷いたカードの上の文字色。
    /// デフォルトカラーのダークモードでは白を 60% 重ねた明るい灰色になるので、
    /// `adaptiveText`（明るい文字）だと比 2.6 しかなかった
    func textOnCardBackground2(for scheme: ColorScheme) -> Color {
        let ground = scheme == .dark ? backgroundDark : backgroundLight
        return Self.readableText(on: Self.composite(cardBackground2, over: ground))
    }

    /// `cardBackground2` のカードの上の、控えめな文字（右に出す値・矢印）の色。
    /// デフォルトカラーのダークモードでは明るい灰色のカードに灰色の文字となり、比 2.2 しかなかった
    func secondaryTextOnCardBackground2(for scheme: ColorScheme) -> Color {
        let ground = scheme == .dark ? backgroundDark : backgroundLight
        return Self.readableTintEitherWay(secondaryText, on: Self.composite(cardBackground2, over: ground))
    }

    /// 画面の地に直接置く、控えめな文字（見出しなど）の色
    func secondaryTextOnScreen(for scheme: ColorScheme) -> Color {
        Self.readableTintEitherWay(secondaryText, on: scheme == .dark ? backgroundDark : backgroundLight)
    }

    /// 一覧（`List`）の行の色。システムの色（ライトは白、ダークは #1C1C1E）
    static func listRowBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.11) : .white
    }

    /// 一覧（`List`）の行に置く差し色（アイコン・チェック・操作の文字）。
    /// accent1 はデフォルトカラーで黒なので、ダークモードの行（暗い灰色）に溶けていた（比 1.2）
    func listTint(for scheme: ColorScheme) -> Color {
        let row = Self.listRowBackground(for: scheme)
        return Self.contrastRatio(accent1, row) >= 4.5 ? accent1 : Self.readableText(on: row)
    }

    /// 入力や共有の画面（新しい旅行・共有）に敷く地。
    ///
    /// 以前はどのテーマでも「明るい面の色 → ダークモードの地の色」のグラデーションを敷き、
    /// 文字はダークモード用の明るい色に決め打ちしていた。追加テーマでは白から濃い色へ変わる地に
    /// 白い文字が載り、上のほうが読めなかった（藍と生成りで報告）。
    /// デフォルトカラーは今の青い見た目を残して明暗に合わせ、ほかはふだんの画面と同じ地にする
    func screenGradient(for scheme: ColorScheme) -> LinearGradient {
        let colors: [Color]
        switch type {
        case .originalColor:
            colors = scheme == .dark ? [gradientDark, dark] : [gradientLight, light]
        case .whiteBlack:
            colors = [Color(white: 0.97), Color(white: 0.84)]
        default:
            return backgroundGradient(for: scheme)
        }
        return LinearGradient(gradient: Gradient(colors: colors), startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// `screenGradient` の、文字が載るあたり（上側）の色。文字や差し色は、この色から決める
    func screenGround(for scheme: ColorScheme) -> Color {
        switch type {
        case .originalColor:
            return Self.composite(scheme == .dark ? gradientDark : gradientLight, over: scheme == .dark ? .black : .white)
        case .whiteBlack:
            return Color(white: 0.97)
        default:
            return scheme == .dark ? backgroundDark : backgroundLight
        }
    }

    /// 一覧のカード（予定・保存した場所）の面。縁は引かず、面の色だけで地と見分ける。
    ///
    /// ライトでは地（`backgroundLight` から始まるグラデーション）と同じ色だったので、白いテーマでは
    /// カードと地の差が影だけになり、影の弱いテーマではほとんど見えなかった。縁で囲むと浮いて見えたので、
    /// - 白い地：文字の色をごく薄く敷いた灰色の面（設定画面のまとまりのように）
    /// - 色のある地：地より少し明るい面
    func listCardSurface(for scheme: ColorScheme) -> Color {
        if scheme == .dark { return secondaryBackgroundDark }
        let ground = backgroundLight
        // 地はグラデーション（上：backgroundLight、下：secondaryBackgroundLight）。どちらの端とも見分けられること
        let grounds = [backgroundLight, secondaryBackgroundLight]
        func distinct(_ color: Color) -> Bool {
            grounds.allSatisfy { Self.contrastRatio(color, $0) >= Self.listCardMinimumContrast }
        }
        // 1. 色のある地なら、地より明るくしてみる。
        //    白に近い地では、白いカードを載せても地と似た色になって見えにくかったので、ここは通さない
        if Self.luminance(of: ground) < 0.75 {
            for opacity in stride(from: 0.6, through: 1.0, by: 0.1) {
                let lighter = Self.composite(.white, over: ground, opacity: opacity)
                if distinct(lighter) { return lighter }
            }
        }
        // 2. 白に近い地（と、明るくしても差が出ない地）は、文字の色を薄く敷いた灰色の面にする
        let ink = Self.readableText(on: ground)
        var opacity = 0.04
        var tinted = Self.composite(ink, over: ground, opacity: opacity)
        while !distinct(tinted) && opacity < 0.2 {
            opacity += 0.01
            tinted = Self.composite(ink, over: ground, opacity: opacity)
        }
        return tinted
    }

    /// 一覧のカードと地の差の目安（コントラスト比）。縁を引かずに形が分かる最低限
    static let listCardMinimumContrast = 1.15

    /// 2つ目のテーマ色（secondary）を薄く敷いた面に、その色で文字を置くときの色。
    /// オレンジや薄い色はそのままだと地と差が出ない（カレンダーの共有の案内・タグの絞り込みで比 1.0〜2.9）
    func secondaryLabel(on base: Color, opacity: CGFloat) -> Color {
        Self.readableTintEitherWay(secondary, on: Self.composite(secondary, over: base, opacity: opacity))
    }

    /// `readableTint` の、中くらいの明るさの地でも届くもの。
    ///
    /// `readableTint` は地の明るさで「明るくする」か「暗くする」かを1つに決めるので、
    /// 明るくも暗くもない地（デフォルトカラーのダークモードの、明るい灰色のカードや青い画面の上）では
    /// 反対の向きに寄せてしまい、比 3 に届かなかった。届かなければ反対にも寄せ、それでも足りなければ黒か白にする
    static func readableTintEitherWay(_ color: Color, on background: Color, minimum: Double = 3.0) -> Color {
        let first = readableTint(color, on: background)
        if contrastRatio(first, background) >= minimum { return first }

        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return readableText(on: background)
        }
        // readableTint と反対の向き
        let darken = luminance(of: background) <= 0.4
        var adjusted = color
        for _ in 0..<15 where contrastRatio(adjusted, background) < minimum {
            brightness = darken ? max(brightness - 0.07, 0) : min(brightness + 0.07, 1)
            adjusted = Color(UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: alpha))
        }
        return contrastRatio(adjusted, background) >= minimum ? adjusted : readableText(on: background)
    }

    /// カレンダーの画面の上のほう（共有の案内・タグの絞り込みが載るあたり）の地の色。
    /// 地はテーマ色のグラデーションを、システムの地（白か黒）に重ねたもの
    func calendarScreenTop(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Self.composite(gradientDark, over: .black) : Self.composite(gradientLight, over: .white)
    }

    /// テーマ色を薄く敷いた上に、その色で文字を置くときの色。
    ///
    /// オレンジのような明るい色はそのまま載せると読めない
    /// （デフォルトカラーの「共有に参加」で比 1.95 しかなかった）。
    /// 十分な差が出るまで暗く（暗い背景なら明るく）して返す。
    static func readableTint(_ color: Color, on background: Color) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return color
        }

        let backgroundIsLight = luminance(of: background) > 0.4
        var adjusted = color

        // 4.5 まで寄せると色がかなり沈むため、色味を残すことを優先して 4.0 とする。
        // 同じ色を薄く敷いた上に載るので、実際の比は 3.6 前後になる。
        // 太さのある短い文言に使う前提での妥協点
        // 段階的に寄せる。色相と鮮やかさは保つので、テーマの印象は変わらない
        for _ in 0..<14 where contrastRatio(adjusted, background) < 4.0 {
            brightness = backgroundIsLight
                ? max(brightness - 0.07, 0.05)
                : min(brightness + 0.07, 1.0)
            adjusted = Color(UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: alpha))
        }
        return adjusted
    }

    static func contrastRatio(_ a: Color, _ b: Color) -> Double {
        let la = luminance(of: a), lb = luminance(of: b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static func luminance(of color: Color) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)

        func channel(_ value: CGFloat) -> Double {
            let v = Double(value)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    /// 明るい背景でも暗い背景でも読める文字色。
    /// accent1 は黒固定のため、ダークモードで背景に溶ける
    func adaptiveText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? accent2 : accent1
    }

    /// 画面の地に敷くグラデーション。詳細画面はすべてこれを使う。
    ///
    /// 以前は画面ごとに `dark`（＝純黒）を直に敷いたり、同じ式を各画面に写したりしていた。
    /// テーマ側の背景色を調整しても効かない画面が出るので、ここに1つだけ置く。
    ///
    /// 白黒テーマだけ別扱いなのは、このテーマが `backgroundDark` に白を入れていて、
    /// ダークモードでも明るい画面を保つ作りになっているため
    func backgroundGradient(for colorScheme: ColorScheme) -> LinearGradient {
        let colors: [Color]
        switch type {
        case .whiteBlack:
            colors = [Color(white: 0.96), Color(white: 0.91)]
        default:
            colors = colorScheme == .dark
                ? [backgroundDark, secondaryBackgroundDark]
                : [backgroundLight, secondaryBackgroundLight]
        }
        return LinearGradient(gradient: Gradient(colors: colors), startPoint: .top, endPoint: .bottom)
    }

    /// 地の上に重ねる面（下部シートなど）の色。
    /// 地と同じ色にすると、境目が影だけになって見えなくなる
    func elevatedSurface(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? secondaryBackgroundDark : light
    }

    /// 指定した背景色の上で必ず読める文字色。
    ///
    /// テーマによっては colorScheme と実際の明暗が一致しない：
    /// - 背景グラデーション（gradientDark→dark）はデフォルトカラーだけ暗く、
    ///   白黒・パステルピンクは白。ライトモードでも暗い背景になる
    /// - secondaryBackgroundDark は白黒(0.95)・パステルピンク(0.98)では
    ///   ダークモードなのに白いカードになる
    ///
    /// そのため colorScheme で判断すると背景に文字が溶ける。
    /// 背景そのものの明るさから決めることで、テーマが増えても破綻しない。
    static func readableText(on background: Color) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(background).getRed(&r, green: &g, blue: &b, alpha: &a)
        let brightness = 0.299 * r + 0.587 * g + 0.114 * b
        let ink = Color(white: 0.12), paper = Color(white: 0.97)
        let chosen = brightness > 0.6 ? ink : paper
        // 中くらいの明るさの色（金色など）では、明るさだけで選ぶと比が 3 を切ることがある。
        // そのときは、もう一方のほうが読めるなら入れ替える
        let other = brightness > 0.6 ? paper : ink
        if contrastRatio(chosen, background) < 3.0, contrastRatio(other, background) > contrastRatio(chosen, background) {
            return other
        }
        return chosen
    }
}
