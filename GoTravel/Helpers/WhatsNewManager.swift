import Foundation

/// アップデート後に一度だけ「新機能のお知らせ」を出すための状態管理。
///
/// リリースノートを読むユーザーはごく一部なので、追加した機能や
/// 意見の送り先はアプリ内でも伝えないと気付かれない。
enum WhatsNewManager {
    private static let lastShownVersionKey = "lastShownWhatsNewVersion"

    /// 動作確認用。true の間は起動のたびにお知らせを出す。
    ///
    /// 本来の「1バージョンにつき1回」の挙動を確認したくなったら false に戻す。
    /// DEBUG ビルド限定なので、消し忘れてもTestFlightやApp Storeには影響しない。
    #if DEBUG
    static let alwaysShowForTesting = false
    #endif

    /// 現在のアプリバージョン（"2.4" など。ビルド番号は含めない）
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// お知らせを出すべきか。
    ///
    /// 新規インストールでは出さない。オンボーディング直後に
    /// 「新機能」と言われても、その人にとっては全部が新機能で意味がないため。
    static var shouldShow: Bool {
        guard WhatsNew.current != nil else { return false }

        #if DEBUG
        if alwaysShowForTesting || WhatsNew.previewVersion != nil { return true }
        #endif

        guard let lastShown = UserDefaults.standard.string(forKey: lastShownVersionKey) else {
            // ここに来るのは、この仕組みを入れる前から使っている人。
            // 新しく入れた人は、オンボーディングを終えた時点で
            // `markAsShown()` により記録が入るので、ここには来ない
            return OnboardingManager.shared.hasCompletedOnboarding
        }
        return lastShown != currentVersion
    }

    /// 前の版から上げてきた人か（新しく入れた人ではないか）。お知らせを出す前に読むこと
    static var isUpdateFromOlderVersion: Bool {
        guard let lastShown = UserDefaults.standard.string(forKey: lastShownVersionKey) else {
            // この仕組みを入れる前から使っている人。新しく入れた人はオンボーディングで記録が入る
            return OnboardingManager.shared.hasCompletedOnboarding
        }
        return lastShown != currentVersion
    }

    /// 表示済みとして記録する
    static func markAsShown() {
        UserDefaults.standard.set(currentVersion, forKey: lastShownVersionKey)
    }

    /// 動作確認用
    static func reset() {
        UserDefaults.standard.removeObject(forKey: lastShownVersionKey)
    }
}

// MARK: - お知らせの中身

/// バージョンごとのお知らせ。リリースのたびにここだけ書き換える
struct WhatsNew: Identifiable {
    struct Item: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let detail: String
    }

    let version: String
    let items: [Item]
    /// 全画面の「こんなことができます」（`WhatsNewShowcaseView`）で見せるか（3.8〜）。false なら文字の一覧
    var showcase = false

    var id: String { version }

    /// 現在のバージョンのお知らせ。用意していないバージョンでは nil（＝表示しない）
    static var current: WhatsNew? {
        let version = previewVersion ?? WhatsNewManager.currentVersion
        return all.first { $0.version == version }
    }

    /// 開発用のビルドだけ、起動引数 `-TravoryWhatsNewPreview 3.8` で、そのバージョンのお知らせを毎回出す（版を上げる前に見るため）
    static var previewVersion: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "TravoryWhatsNewPreview").flatMap { $0.isEmpty ? nil : $0 }
        #else
        return nil
        #endif
    }

    /// 4.3 の項目。4.3.1 でも並べる
    private static let items43: [Item] = [
        Item(icon: "play.rectangle.on.rectangle", title: String(localized: "年末のふり返りをリプレイで見られます"),
             detail: String(localized: "12月に思い出タブに出る「◯年の旅をふり返る」を、1枚ずつ自動で進むリプレイにしました。旅の回数、長かった旅と行った場所のランキング、旅に出た月、使った金額を順に見せます。最後はカードにして送れます。「記録」の画面からは、いつでも見られます。")),
        Item(icon: "envelope.open", title: String(localized: "韓国語の予約メールも読み取れます"),
             detail: String(localized: "「予約を取り込む」で、韓国語の航空券・宿・体験・駐車場などの予約確認メールも読み取れます。ウォンの金額はウォンのまま入り、空港の名前は使っている言語で入ります。")),
        Item(icon: "trash", title: String(localized: "足した支出を長押しで削除できます"),
             detail: String(localized: "費用の画面で「支出を足す」から入れた支出は、長押しするとすぐ削除できます。押して開く画面のいちばん下の「この支出を削除」からも消せます。")),
        Item(icon: "poweron", title: String(localized: "予定の間を線だけにできます"),
             detail: String(localized: "予定と予定の間の＋を押して「線だけ」を選ぶと、移動手段を決めなくても＋が消えて、線だけでつながります。選び直すときは、線を押すか、前の予定の「…」から選べます。")),
        Item(icon: "airplane.arrival", title: String(localized: "海外の空港の時刻を直しました"),
             detail: String(localized: "予約メールを読み取ったとき、台湾・中国・フィリピン・ベトナムの空港の時刻が日本時間で入り、1〜2時間ずれていたのを直しました。")),
    ]

    /// 4.4 の項目
    private static let items44: [Item] = [
        Item(icon: "dollarsign.circle", title: String(localized: "支出も外貨で入れられます"),
             detail: String(localized: "費用の画面の「支出を足す」で、金額の右の「円」を押すと通貨を選べます。ドルやウォンで払った金額をそのまま入れると、旅行のレートで円に直して合計に入ります。")),
        Item(icon: "airplane", title: String(localized: "旅行がカレンダーに帯で出ます"),
             detail: String(localized: "月のカレンダーで、旅行の初日から最終日までを1本の帯でつなぎました。月を見るだけで、いつからいつまで旅行かが分かります。")),
        Item(icon: "calendar.day.timeline.left", title: String(localized: "週と1日の時間割で見られます"),
             detail: String(localized: "カレンダーの右上の表示の切り替えから「週」や「1日」を選ぶと、予定が時刻の目盛りに長さどおりに並びます。空いている時間を押すと、その時刻で予定を作れます。長押ししたまま上下になぞると、なぞった長さで作れます。予定を長押しして動かすと時刻や日を変えられ、下の端を動かすと長さを変えられます。")),
        Item(icon: "flag", title: String(localized: "カレンダーに祝日が出ます"),
             detail: String(localized: "祝日の名前を出し、祝日と日曜の日付を赤くしました。カレンダーの題名を押した一覧の「祝日」で、日本・韓国・アメリカの祝日から選べます。")),
        Item(icon: "magnifyingglass", title: String(localized: "カレンダーで予定を探せます"),
             detail: String(localized: "カレンダーの右上の虫めがねから、予定の名前・場所・メモや旅行の行き先で探せます。押すと、その日へ移ります。")),
        Item(icon: "plus.circle", title: String(localized: "カレンダーからすぐ予定を作れます"),
             detail: String(localized: "カレンダーの＋を押すと、名前と日時だけを入れる画面が開きます。名前を打って改行を押せば、それで保存できます。前に作った予定の名前を打つと候補が出て、同じ時刻やタグで入れられます。場所やメモは「場所やメモも入れる」から続けて入れられます。あわせて、予定の種類の「日常」を「予定」という名前にしました。")),
        Item(icon: "button.programmable", title: String(localized: "アクションボタンで予定を入れる"),
             detail: String(localized: "「明日15時 歯医者」のように1行で打つか話すと、日付と時刻を読み取って予定にします。設定のアクションボタンで「ショートカット」から Travory の「予定を入れる」を選ぶと、押すだけで入れられます。コントロールセンターにも置けます。")),
        Item(icon: "globe", title: String(localized: "予定の時間帯をまとめて変えられます"),
             detail: String(localized: "旅行の予定の時間帯を変えると、その日のほかの予定も同じ時間帯にするか選べます。時刻の数字はそのままです。")),
        Item(icon: "slider.horizontal.3", title: String(localized: "ダイジェストのコマの明るさと色を変えられます"),
             detail: String(localized: "旅のダイジェストで、コマの「編集」から明るさ・コントラスト・あざやかさを変えられます。iPhone で撮った動画が白く飛びすぎていたのも直しました。")),
        Item(icon: "cablecar.fill", title: String(localized: "ロープウェイを選べます"),
             detail: String(localized: "予定と予定の間の移動手段と、「移動」の乗り物に、ロープウェイを足しました。")),
        Item(icon: "map", title: String(localized: "NAVER Map で経路案内できます"),
             detail: String(localized: "プロフィールの「経路案内のアプリ」で NAVER Map を選べます。韓国の旅行で、電車やバスの経路をそのまま見られます。")),
        Item(icon: "bell.badge", title: String(localized: "作るときに通知を選べます"),
             detail: String(localized: "予定を作る画面で、前日の夜・1時間前・10分前など、鳴らす通知をその場で選べるようになりました。")),
        Item(icon: "repeat", title: String(localized: "繰り返しが増えました"),
             detail: String(localized: "予定の繰り返しに、毎日・平日（月〜金）・毎年を足しました。「2週ごと」「3か月ごと」のように間隔も選べます。")),
        Item(icon: "airplane.departure", title: String(localized: "起動の画面を新しくしました"),
             detail: String(localized: "アプリを開いたときの画面を作り直しました。ペンで書くように「Travory」が出て、飛行機が飛行機雲を引いて飛び立ちます。飛行機が抜けたら、すぐにホームが出ます。")),
        Item(icon: "list.number", title: String(localized: "同じ数のものを全部出すようにしました"),
             detail: String(localized: "年末のリプレイのランキングや旅に出た月、「記録」の画面の「いちばん」で、数が同じものが並んだときに1つだけになっていたのを、全部出すようにしました。")),
    ]

    private static let all: [WhatsNew] = [
        // 4.1 からは英語でも出すので、文言は String(localized:) にして Localizable.xcstrings に英語の訳を入れる
        // 4.4.1 は出さずに 4.5 にまとめたので、4.4.1 で直したことも並べる
        WhatsNew(
            version: "4.5",
            items: [
                Item(icon: "yensign.circle", title: String(localized: "割り勘と費用の画面を作り直しました"),
                     detail: String(localized: "費用の画面を「支出」と「精算」に分けました。使った金額を日ごとに見られ、左の丸を押すと払った人をその場で選べます。精算は、新しい旅行では払ったものだけで計算し、誰が誰にいくら払うかを内訳までたどれます。前からある旅行の精算の額は変わりません。")),
                Item(icon: "ticket", title: String(localized: "行きたいイベントを控えられます"),
                     detail: String(localized: "日にちは決めていないけれど行けたら行きたい展示やフェスを、いつまでやっているかと一緒に残せます。終わる日の1週間前と前日にお知らせし、行く日が決まったら、そのまま予定にできます。ホームの上の「ホームをカスタマイズ」から出せます。")),
                Item(icon: "slider.horizontal.3", title: String(localized: "ホームをカスタマイズできます"),
                     detail: String(localized: "ホームに並ぶ旅行計画・行きたいイベント・予定計画を、出す・隠す・並べ替えられます。隠しても中身は消えません。")),
                Item(icon: "arrow.up.left.and.arrow.down.right", title: String(localized: "ダイジェストで写真を丸ごと入れられます"),
                     detail: String(localized: "コマの「編集」で「全体」を押すか、2本の指で縮めると、横向きの写真も切れずに全体が入ります。空いたところは黒になります。")),
                Item(icon: "book.pages", title: String(localized: "旅行日記のページを足せます"),
                     detail: String(localized: "旅行日記の「ページ」から、1日に何ページでも足せます。1ページに入りきらない写真や項目も残せます。")),
                Item(icon: "person.2", title: String(localized: "共有した旅行の変更が消えないようにしました"),
                     detail: String(localized: "同行者が変えた旅行の名前や日付が、自分が別のところを直したときに前の内容へ戻ることがあったのを直しました。2人が同時に保存しても、両方の変更が残ります。圏外で消した共有の旅行も、つながったときにきちんと片付きます。")),
                Item(icon: "photo.on.rectangle", title: String(localized: "旅行の表紙の写真が同行者にも届きます"),
                     detail: String(localized: "共有した旅行で表紙の写真だけを変えると、変えた本人にしか新しい写真が出ていなかったのを直しました。同行者の画面でも、次に開いたときに新しい写真になります。")),
                Item(icon: "airplane", title: String(localized: "予約番号を入れても、フライトの日付がずれません"),
                     detail: String(localized: "日程の移動に予約番号を入れると、予約の日付が入力した日になり、日程から消えることがあったのを直しました。旅行の日付をずらしたあとに直したときも消えません。")),
                Item(icon: "crown", title: String(localized: "購入用アカウントを切り替えても Pro が使えます"),
                     detail: String(localized: "iPhone の「メディアと購入」を別のアカウントに切り替えると、買い切りの Pro が使えなくなっていたのを直しました。買ったアカウントのまま一度 Travory を開いておけば、切り替えたあともその iPhone で使えます。")),
                Item(icon: "calendar", title: String(localized: "週の始まりを選べます"),
                     detail: String(localized: "カレンダーの右上の表示の切り替えから、「月曜はじまり」と「日曜はじまり」を選べます。")),
                Item(icon: "textformat.size", title: String(localized: "文字サイズの設定に合わせて大きくなります"),
                     detail: String(localized: "iPhone の文字サイズを大きくしていると、予定の名前・場所・メモなども合わせて大きくなります。")),
                Item(icon: "wrench.and.screwdriver", title: String(localized: "そのほかの直し"),
                     detail: String(localized: "同行者が旅行の日付を変えるとお知らせも新しい日付に合うようにし、31日の「毎月」の予定が短い月のあとにずれないようにしました。保存できなかったときは画面でお知らせします。写真が多いときの動きも軽くしました。")),
            ]
        ),
        WhatsNew(version: "4.4", items: items44),
        // 4.3 を飛ばして入れた人にも届くよう、4.3 の項目も並べる（4.0.1 と同じ）
        WhatsNew(
            version: "4.3.1",
            items: [
                Item(icon: "play.rectangle.on.rectangle", title: String(localized: "年末のリプレイを見やすくしました"),
                     detail: String(localized: "よく行った場所のランキングで、回数が同じ場所の順番がめまぐるしく入れ替わっていたのを直しました。次の場面へ早めに進むようにし、数字が最後の1つだけ遅れて上がるのも直しました。")),
            ] + items43
        ),
        WhatsNew(version: "4.3", items: items43),
        WhatsNew(
            version: "4.2",
            items: [
                Item(icon: "character.bubble", title: String(localized: "Travory を韓国語でも使えます"),
                     detail: String(localized: "iPhone の言語が韓国語のときは、アプリが韓国語で表示されます。設定アプリの「Travory」→「言語」から、Travory だけ韓国語にすることもできます。旅行計画や予定の中身は、入れた言葉のまま出ます。")),
                Item(icon: "globe.asia.australia.fill", title: String(localized: "世界地図のフォトマップができました"),
                     detail: String(localized: "アルバムの「＋」から「世界地図」を選ぶと作れます。行った国に写真を入れると、国の形に写真が出ます。1つ目は無料です。「日本全国フォトマップ」は「日本地図」という名前にしました。")),
                Item(icon: "map", title: String(localized: "日本・韓国・アメリカの地図も作れます"),
                     detail: String(localized: "アルバムの「＋」から、日本地図・韓国地図・アメリカ地図のどれでも作れます。住んでいる国の地図が先に並びます。それぞれ1つ目は無料です。")),
                Item(icon: "plus.magnifyingglass", title: String(localized: "世界地図を大きく広げられます"),
                     detail: String(localized: "2本の指で広げると、シンガポールのような小さな国まで写真が見られます。")),
                Item(icon: "arrow.uturn.backward", title: String(localized: "フォトマップの写真を消しても元に戻せます"),
                     detail: String(localized: "写真を消すと、下に「元に戻す」が数秒出ます。間違えて消しても、押せば戻ります。写真を長押しすると、すぐに消したり代表にしたりできます。")),
                Item(icon: "photo", title: String(localized: "ウィジェットに旅行の表紙の写真"),
                     detail: String(localized: "ウィジェットに次の旅行の表紙の写真が出ます。大きいサイズも足したので、あと何日かと、これからの予定を一緒に見られます。")),
                Item(icon: "globe", title: String(localized: "国内の旅行でも、海外の時刻で予定を入れられます"),
                     detail: String(localized: "予定の時刻の下の「海外の時刻で入れる」から時間帯を選べます。目的地からは海外と分からない旅行でも、時差を考えた日程を作れます。")),
                Item(icon: "clock", title: String(localized: "時刻を入れやすくしました"),
                     detail: String(localized: "時刻を押すと、キーボードを閉じて、下から時刻の選びが出ます。「完了」で閉じられます。")),
                Item(icon: "creditcard", title: String(localized: "支払い済みと現地で払う分を分けて出します"),
                     detail: String(localized: "費用の画面で費用を押し、「支払い済み」を選ぶと、支払い済みと現地で払う分の合計を分けて出します。予算を決めていれば、予算のうち現地で使える額も出るので、持っていくお金の目安になります。ご要望をいただいて追加しました。")),
                Item(icon: "sparkles", title: String(localized: "AI に営業時間と入場料も聞きます"),
                     detail: String(localized: "「AI と一緒に作る」のお願いの文に、観光地やお店の営業時間と入場料も書いてもらうよう足しました。返事を取り込むと、予定のメモに入ります。ご要望をいただいて追加しました。")),
            ]
        ),
        WhatsNew(
            version: "4.1",
            items: [
                Item(icon: "globe", title: String(localized: "Travory を英語でも使えます"),
                     detail: String(localized: "iPhone の言語が英語のときは、アプリが英語で表示されます。設定アプリの「Travory」→「言語」から、Travory だけ英語にすることもできます。旅行計画や予定の中身は、入れた言葉のまま出ます。")),
                Item(icon: "person.2", title: String(localized: "海外の友達とも計画を共有できます"),
                     detail: String(localized: "共有した旅行計画は、相手の iPhone の言語で表示されます。日付や金額の書き方も、それぞれの言語に合わせます。")),
                Item(icon: "mic", title: String(localized: "Siri に今日の予定・次の予定を聞けます"),
                     detail: String(localized: "「Travory で今日の予定」「Travory で次の予定」と話しかけると、旅行の予定だけでなく、日常の用事やおでかけ、記念日も時刻の順に教えます。")),
                Item(icon: "yensign.circle", title: String(localized: "旅行の予算を自分で決められます"),
                     detail: String(localized: "費用の画面の「予算を決める」から、旅行に使うつもりの金額を入れられます。使った金額と比べて、あといくら使えるかを出します。決めていないときは、予定や予約に入れた金額の合計を「予定の金額」として比べます。レビューでいただいたご意見から直しました。")),
                Item(icon: "hare", title: String(localized: "起動のアニメーションを短くしました"),
                     detail: String(localized: "「Travory」の文字と飛行機のアニメーションは、入れたときとアップデートしたあとの最初の1回だけ全部の長さで出し、2回目からは半分の時間にしました。ご意見をいただいて直しました。")),
            ]
        ),
        WhatsNew(
            version: "4.0.1",
            items: [
                Item(icon: "gift", title: String(localized: "AI の旅程の読み取りが無料になりました"),
                     detail: String(localized: "AI で作った旅程を貼って日程に入れる機能を、Travory Pro でなくても使えるようにしました。読み取りはこの端末の中だけで行います。")),
                Item(icon: "sparkles", title: String(localized: "AI と一緒に旅程を作れます"),
                     detail: String(localized: "予定の追加画面の「AI と一緒に作る」で、一緒に行く人やしたいことを選ぶと、AI に送るお願いの文を作ります。AI の返事を貼ると、場所も含めて日ごとの予定にまとめて入れられます。AI で作った旅程がもうあれば、貼るだけで入ります。文章はこの端末の中だけで読み取ります。ご要望をいただいて追加しました。")),
                Item(icon: "mic", title: String(localized: "Siri に次の旅行を聞けます"),
                     detail: String(localized: "「Travory で次の旅行」「Travory で今日の予定」と話しかけると、日にちや次の予定を教えます。ショートカットのアプリからも使えます。")),
                Item(icon: "square.and.arrow.up", title: String(localized: "共有メニューから、旅程を送れます"),
                     detail: String(localized: "AI のアプリの共有メニューから「Travory」を選び「旅程として送る」と、新しい旅行計画を作るか、今ある旅行に予定を入れられます。旅行の名前や日数も、文章から下書きします。")),
                Item(icon: "crown", title: String(localized: "Travory Pro を年額・月額でも使えます"),
                     detail: String(localized: "年額600円（1週間無料で試せます）、月額300円、買い切り980円から選べます。前に買い切りを購入された方は、そのままお使いいただけます。")),
                Item(icon: "map", title: String(localized: "保存した場所を Google マップで見られます"),
                     detail: String(localized: "場所保存の詳細から、Google マップで口コミや営業時間を見たり、設定で選んだ地図アプリで経路案内をしたりできます。ご要望をいただいて追加しました。")),
                Item(icon: "clock", title: String(localized: "旅行日記の時刻を直せます"),
                     detail: String(localized: "日記の時刻を押すと、時と分を選んで直せます。「時刻を出さない」も選べます。ご要望をいただいて追加しました。")),
                Item(icon: "yensign.circle", title: String(localized: "支払いごとにレートを決められます"),
                     detail: String(localized: "外貨の費用で、カードや払った日によって違うレートを、支払いごとに入れられます。予約と支出には「〇〇カード」「現金」などのメモも書けます。ご要望をいただいて追加しました。")),
                Item(icon: "film.stack", title: String(localized: "旅のダイジェストを選んだ写真だけで作れます"),
                     detail: String(localized: "旅行を選ばずに、写真を選んで1本の動画にできます。色味の「デジカメ」が無料になり、映画のような「シネマ」が増えました（Pro）。")),
            ]
        ),
        WhatsNew(
            version: "4.0",
            items: [
                Item(icon: "sparkles", title: String(localized: "AI と一緒に旅程を作れます"),
                     detail: String(localized: "予定の追加画面の「AI と一緒に作る」で、一緒に行く人やしたいことを選ぶと、AI に送るお願いの文を作ります。AI の返事を貼ると、場所も含めて日ごとの予定にまとめて入れられます。AI で作った旅程がもうあれば、貼るだけで入ります。文章はこの端末の中だけで読み取ります（取り込みは Pro）。ご要望をいただいて追加しました。")),
                Item(icon: "mic", title: String(localized: "Siri に次の旅行を聞けます"),
                     detail: String(localized: "「Travory で次の旅行」「Travory で今日の予定」と話しかけると、日にちや次の予定を教えます。ショートカットのアプリからも使えます。")),
                Item(icon: "square.and.arrow.up", title: String(localized: "共有メニューから、旅程を送れます"),
                     detail: String(localized: "AI のアプリの共有メニューから「Travory」を選び「旅程として送る」と、新しい旅行計画を作るか、今ある旅行に予定を入れられます。旅行の名前や日数も、文章から下書きします（Pro）。")),
                Item(icon: "crown", title: String(localized: "Travory Pro を年額・月額でも使えます"),
                     detail: String(localized: "年額600円（1週間無料で試せます）、月額300円、買い切り980円から選べます。前に買い切りを購入された方は、そのままお使いいただけます。")),
                Item(icon: "map", title: String(localized: "保存した場所を Google マップで見られます"),
                     detail: String(localized: "場所保存の詳細から、Google マップで口コミや営業時間を見たり、設定で選んだ地図アプリで経路案内をしたりできます。ご要望をいただいて追加しました。")),
                Item(icon: "clock", title: String(localized: "旅行日記の時刻を直せます"),
                     detail: String(localized: "日記の時刻を押すと、時と分を選んで直せます。「時刻を出さない」も選べます。ご要望をいただいて追加しました。")),
                Item(icon: "yensign.circle", title: String(localized: "支払いごとにレートを決められます"),
                     detail: String(localized: "外貨の費用で、カードや払った日によって違うレートを、支払いごとに入れられます。予約と支出には「〇〇カード」「現金」などのメモも書けます。ご要望をいただいて追加しました。")),
                Item(icon: "film.stack", title: String(localized: "旅のダイジェストを選んだ写真だけで作れます"),
                     detail: String(localized: "旅行を選ばずに、写真を選んで1本の動画にできます。色味の「デジカメ」が無料になり、映画のような「シネマ」が増えました（Pro）。")),
            ]
        ),
        WhatsNew(
            version: "3.9",
            items: [
                Item(icon: "mappin.and.ellipse", title: "日程の場所を、場所保存にそのまま入れられます",
                     detail: "予定の「…」から、その場所を場所保存の「行きたい」か「行った」に入れられます。旅行の書き出しのメニューから、日程の場所をまとめて入れることもできます。同じ場所は二重に入りません。ご要望をいただいて追加しました。"),
                Item(icon: "film.stack", title: "旅のダイジェストを作りやすくしました",
                     detail: "最初に「旅行全体」か「1日目」などを選び、次の画面では、上に流れる見本を見ながら写真・色味・文字・仕上げを選べます。選んだものが、すぐ見本に出ます。"),
                Item(icon: "arrow.up.arrow.down", title: "ダイジェストの順番と、動画の使う範囲を選べます",
                     detail: "日ごとの「並べ替え」で、流す順番を変えられます。帰りに撮ったお店の看板を、店内の写真の前に置くこともできます。動画はトリミングの画面で、どこからどこまで使うかを選べます。ご要望をいただいて追加しました。"),
                Item(icon: "camera.filters", title: "ダイジェストに、新しい色味が4つ増えました",
                     detail: "昔のデジカメのような「デジカメ」、色あせた「レトロ」、光が差し込む「光もれ」、ほこりやキズの入った「ヴィンテージ」を選べます（Pro）。"),
                Item(icon: "calendar.badge.clock", title: "カメラのような日付を写し込めます",
                     detail: "ダイジェストの文字の出し方で「カメラの日付」を選ぶと、右下に撮った日付と時刻をオレンジで写し込みます。文字を出さない「なし」も選べます。"),
            ]
        ),
        WhatsNew(
            version: "3.8",
            items: [
                Item(icon: "sparkles", title: "旅の写真から、思い出の1枚をつくれます",
                     detail: "思い出タブの「旅の思い出をつくる」から、旅行中に撮った写真で写真コラージュ・旅行ポスター・旅行日記をつくれます。"),
                Item(icon: "square.and.pencil", title: "旅行計画がなくても思い出をつくれます",
                     detail: "名前と期間か、使いたい写真を選ぶだけで、思い出の1枚やダイジェスト動画をつくれます。"),
                Item(icon: "plus.circle.fill", title: "右下の＋から、作るものを選べます",
                     detail: "思い出タブと場所保存の＋を押すと、作れるものや追加のしかたが小さなメニューで開きます。"),
                Item(icon: "person.2.fill", title: "同行者と写真を見せ合えます",
                     detail: "共有した旅行のアルバムで「共有する」を押すと、同行者の写真も同じアルバムに集まります（無料）。"),
                Item(icon: "link", title: "リンクを送るだけで旅行に招待できます",
                     detail: "招待のメッセージのリンクを押すと、コードが入った参加の画面が開きます。"),
                Item(icon: "film.stack", title: "旅のあとも楽しめます",
                     detail: "旅行の次の日の夜に、旅のダイジェスト動画のお知らせが届きます。12月からは、その年の旅をふり返れます。"),
                Item(icon: "tram.fill", title: "予約の乗り物を「移動」の形で出せます",
                     detail: "予約から行程に入れた飛行機や新幹線を、移動1件か、出発と到着の2件かで選べます。2件のときも間に乗り物と時間が出ます。"),
                Item(icon: "text.viewfinder", title: "予約の読み取りを見直しました",
                     detail: "往復や乗り継ぎの航空券、バス・船の予約も読めるようになりました。座席も読み取って入れます。"),
            ],
            showcase: true
        ),
        WhatsNew(
            version: "3.7",
            items: [
                Item(
                    icon: "person.2.fill",
                    title: "共有した旅行のリストを「みんなの」と「自分の」に分けました",
                    detail: "旅行を共有しているときは、持ち物・お土産・やりたいこと・メモが「みんなで持っていく物」「自分の持ち物」のように2つの欄に分かれます。みんなの欄は同行者も見て書けて、自分の欄は自分にだけ見えます。追加する画面で「みんな」か「自分だけ」を選べて、あとから項目の「…」で欄を移すこともできます。今までの項目は、今までどおりの欄に入っています。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "person.crop.circle.badge.checkmark",
                    title: "みんなで持っていく物に、持っていく人を決められます",
                    detail: "「みんなで持っていく物」の項目の「…」から「持っていく人」を選ぶと、誰が持っていくかが名前で出ます。同じ物を2人で持ってきてしまったり、誰も持ってこなかったりするのを防げます。チェックは誰かが付けると全員に付きます。"
                ),
                Item(
                    icon: "arrow.up.arrow.down",
                    title: "メモを好きな順に並べられます",
                    detail: "メモを直しても、いちばん上へ動かなくなりました。メモの「並び替え」を押すと、その場でカードを長押ししてつまみ、好きな順に動かせます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "plus.square.on.square",
                    title: "予定を複製できます",
                    detail: "タイムスケジュールの予定の「…」から「複製」を選ぶと、同じ日やほかの日に同じ予定を入れられます。時刻はそのままで、ほかの日に複製すると日付だけその日になります。ご要望をいただいて追加しました。"
                )
            ]
        ),
        WhatsNew(
            version: "3.6",
            items: [
                Item(
                    icon: "envelope.fill",
                    title: "Gmail のメールや PDF から予約を取り込めます",
                    detail: "Gmail で予約確認メールを開き、右上の「…」（点が縦に3つ並んだボタン）から「印刷」→ 右上の共有ボタン →「Travory」と選ぶと、メールを丸ごと送れます。予約を取り込む画面の「PDFから読み取る」から、eチケットの PDF も読み取れます。取り込む画面の「Gmail のメールを送るには」に送り方を載せています。PDF もこの端末の中だけで読み取り、どこにも送りません（Travory Pro の機能です）。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "text.viewfinder",
                    title: "予約の読み取りが、もっと正確になりました",
                    detail: "英語の航空券の控え（eチケット・itinerary）、日付の下に「Check-In」「Check-Out」が並ぶ宿の確認、スクリーンショットから読んだ金額などを、直さずに入れられることが増えました。在来線の特急の名前も読めるようにしました。"
                ),
                Item(
                    icon: "sparkles",
                    title: "動きと見た目を整えました",
                    detail: "旅行計画やアルバムのカードを押すと、カードから広がるように開きます。持ち物のチェックや合計の金額にも、小さな動きを付けました。「視差効果を減らす」をオンにしているときは動きを控えます。はじめての方への紹介画面も新しくしました。"
                )
            ]
        ),
        WhatsNew(
            version: "3.5",
            items: [
                Item(
                    icon: "globe",
                    title: "共有した旅行を、ウェブでも見られます",
                    detail: "旅行の共有画面で「ウェブでも見られるようにする」をオンにすると、アプリを入れていない人（Android の友達や家族）にも、リンクを送るだけで日程を見てもらえます。見るだけのページなので、書き換えられることはありません。オフにすると、送ったリンクは開けなくなります。ご意見をいただいて追加しました。"
                ),
                Item(
                    icon: "calendar",
                    title: "予定を別の日へ移せます",
                    detail: "予定の「…」から「別の日へ移す」を選ぶと、時刻はそのままで別の日に移せます。行けなかった場所を次の日に回すときに、消して入れ直さなくて済みます。予定を選んで、まとめて移すこともできます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "paperclip",
                    title: "予定に画像や PDF を付けられます",
                    detail: "予定を作る・直す画面の「添付」から、eチケットや予約の控え、地図のスクリーンショットなどを付けられます。日程の予定の下に出て、押すとその場で開けます。添付は自分にだけ見え、旅行を共有していても同行者には送られません（ほかの端末への同期は Travory Pro の機能です）。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "gift.fill",
                    title: "お土産を、渡す相手ごとにまとめられます",
                    detail: "お土産に「渡す相手」を書くと、「お母さん」「会社」のように相手ごとにまとまり、押すと開いたり閉じたりできます。誰の分をいくつ買ったかもひと目で分かります。長押ししてほかの相手へドラッグしたり、同じものを別の相手に複製したりもできます。前の旅行から持ってくるときは、要るものだけ選べるようにしました。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "mappin.and.ellipse",
                    title: "地図アプリや SNS から場所を保存できます",
                    detail: "Google マップや Apple マップ、食べログなどの「共有」から Travory を選ぶと、名前と位置を読み取って「行きたい場所」に保存できます。Instagram や TikTok の投稿のスクリーンショットからも、写っている店名を読み取って探せます（Travory Pro の機能です。3回までお試しいただけます）。場所保存は「行きたい」と「行った」に分けて見られるようになり、保存した場所には住所も出ます。"
                ),
                Item(
                    icon: "square.grid.3x3.fill",
                    title: "カレンダーに予定の名前が並びます",
                    detail: "カレンダーの右上のボタンで、日付のマスに予定の名前が並ぶ「タイル」の見方に切り替えられます。予定の多い日ほど枠が濃くなるので、忙しい日がひと目で分かります。"
                ),
                Item(
                    icon: "figure.walk",
                    title: "おでかけにも「移動」と「時間未定」",
                    detail: "旅行の日程と同じように、おでかけ・日常の予定にも「移動」の予定や、時間を決めない予定を入れられるようになりました。"
                ),
                Item(
                    icon: "textformat",
                    title: "旅のダイジェストの書体を選べます",
                    detail: "旅のダイジェストの仕上げで、文字の書体を「明朝」「丸ゴシック」「エレガント」「タイプライター」から選べるようになりました（Travory Pro の機能です）。"
                ),
                Item(
                    icon: "wrench.and.screwdriver.fill",
                    title: "不具合を直しました",
                    detail: "アラビア語やタイ語などの数字が入った予約メールを読み込むと、アプリが落ちることがあったのを直しました。写真を差し替えるときに、写真が消えてしまうことがあったのも直しました。退会したあとに、共有や写真、通知が残らないようにしました。"
                )
            ]
        ),
        WhatsNew(
            version: "3.4",
            items: [
                Item(
                    icon: "airplane.departure",
                    title: "旅行中、ロック画面に次の予定が出ます",
                    detail: "旅行の日は、ロック画面と Dynamic Island に「次の予定」と時刻、あと何分かが出ます。Apple Watch をお使いなら、スマートスタックにも出ます。予定の時刻を過ぎたら、ロック画面の「更新」を押すと次の予定に切り替わります（アプリを開いても切り替わります）。いらないときは、設定アプリの「Travory」→「ライブアクティビティ」でオフにできます。"
                ),
                Item(
                    icon: "bus.fill",
                    title: "「移動」の予定を入れられます",
                    detail: "予定を足すときに「移動」を選ぶと、電車・バス・飛行機・船などの乗り物と、出発地 → 到着地、便や系統（「市バス 206系統」など）、のりば・番線、座席を入れられます。日程には「京都駅 → 清水寺」のように出て、乗る便はロック画面にも出ます。予約番号を入れると予約の一覧にも入ります。飛行機や新幹線の予約の出発にも、便や座席が添えて出ます。予約の種類にも「バス」「船・フェリー」を足しました。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "questionmark.circle",
                    title: "時間を決めずに予定を入れられます",
                    detail: "予定を足すときに「時間未定」をオンにすると、時刻を決めずに日程へ入れられます。どの予定のあとに入れるかを選べて、あとから並べ替えで前後どこにでも動かせます。時間が決まったら、予定を開いてスイッチを切り、時刻を入れてください。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "globe.asia.australia.fill",
                    title: "行き先を候補から選べます",
                    detail: "旅行の行き先を打つと、「ロンドン / イングランド」のように国や地域つきの候補が出て、選べるようになりました。選ばなかったときも、見つかった場所の名前が出るので、違う場所になっていないか確かめられます。行き先が合っていると、海外の旅行では予定の時刻を現地時間で入れられ、天気も現地のものが出ます。"
                ),
                Item(
                    // 3.3.1 で入れた改善。3.3.1 ではお知らせを出さなかったので、ここで伝える
                    icon: "text.viewfinder",
                    title: "予約の読み取りが正確になりました",
                    detail: "予約確認メールやスクリーンショットから予約を入れるときの読み取りを見直しました。韓国語・中国語（繁体字）の予約画面も読めます。Apple Intelligence に対応した iPhone では、端末の中の AI が読み取りを手伝います。メールや画像はどこにも送りません。ご要望をたくさんいただいていた改善です。"
                ),
                Item(
                    icon: "ipad.landscape",
                    title: "iPad・Mac の大きな画面で見やすくなりました",
                    detail: "iPad を横にしたときや Mac で使うときに、画面いっぱいに引き伸ばされていたのを、読みやすい幅にそろえました。場所保存は2列、アルバムは4列に並びます。iPhone の見た目は変わりません。"
                ),
                Item(
                    icon: "photo.stack.fill",
                    title: "機種変更のあとも写真がそろって出ます",
                    detail: "新しい iPhone に替えたとき、一部の旅行の表紙や場所の写真が出ないままになることがありました。iCloud から写真が届いたら、すぐに出るように直しました（写真の iCloud 保存は Travory Pro の機能です）。"
                ),
                Item(
                    icon: "wrench.and.screwdriver.fill",
                    title: "不具合を直しました",
                    detail: "iOS 26.5 より前の iPhone で、ウィジェットを追加できなかったのを直しました。はじめに出る案内の画面で、小さい iPhone や大きい文字の設定では下が切れて動かせなかったのも直しました。場所保存で、日本の地図を出したまま韓国・台湾の住所を探すと見つからなかったのも直しました。"
                )
            ]
        ),
        WhatsNew(
            version: "3.3",
            items: [
                Item(
                    icon: "photo.on.rectangle.angled",
                    title: "予定の場所の写真や営業時間を見られます",
                    detail: "旅行計画のタイムスケジュールで、場所の名前を押すと、その場所の写真・営業時間・評価などをまとめて見られます。出かける前のわくわくに、現地での確認にお使いください。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "moon.stars.fill",
                    title: "日をまたぐ予定が分かりやすくなりました",
                    detail: "夜行便や夜行バスのように翌日に着く予定は、「22:00〜翌 08:00」と出ます。着く日の予定表のいちばん上にも出るので、朝が乗り物の中から始まることが分かります。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "globe.asia.australia.fill",
                    title: "住んでいる地域の時間帯を選べます",
                    detail: "海外にお住まいの方は、プロフィールの「住んでいる地域の時間帯」でお住まいの地域を選ぶと、何日目かの数え方やウィジェットの日付がずれなくなります。日本にお住まいの方は、そのままで大丈夫です。ご報告をいただいて追加しました。"
                ),
                Item(
                    icon: "arrow.triangle.turn.up.right.diamond.fill",
                    title: "Google マップで施設そのものへ案内します",
                    detail: "経路案内を Google マップで開くと、施設から少しずれた地点に案内されることがありました。場所の名前で開くように直し、施設そのものへ案内されるようにしました。ご報告をいただいて直しました。"
                ),
                Item(
                    icon: "wrench.and.screwdriver.fill",
                    title: "不具合を直しました",
                    detail: "日付変更線をまたぐ日のある旅行で、旅のしおりを作るとアプリが終了していたのを直しました。横長の写真を設定した旅行計画で画面の端が切れていたのも直しました。ご報告いただいた皆さま、ありがとうございました。"
                )
            ]
        ),
        WhatsNew(
            version: "3.2",
            items: [
                Item(
                    icon: "tram.fill",
                    title: "予定と予定の間に移動手段を入れられます",
                    detail: "徒歩・電車・バス・車・タクシー・飛行機・船から選べます。時刻と時刻を線でつなぎ、区間の真ん中に手段とかかる時間が出るので、1日の流れがひと目で分かります。共有した旅行では、相手もTravory 3.2以降が必要です。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "arrow.up.arrow.down",
                    title: "予定の並べ替えと、日にちの入れ替え",
                    detail: "予定を指で動かして順番を変えられます。2日目と3日目を丸ごと入れ替えることもできます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "moon.stars.fill",
                    title: "日付をまたぐ夜の予定を入れられます",
                    detail: "夜行バスや年越しのように、深夜の予定を「24:30」「25:00」としてその日の最後に入れられます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "mappin.circle.fill",
                    title: "予定の地図に順番の番号が付きました",
                    detail: "地図のピンに行程の順の番号が出ます。地図を押すと全画面で大きく見られます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "film.stack.fill",
                    title: "旅のダイジェストを自分好みに仕上げられます",
                    detail: "最初に旅行の題名、最後に行程の地図が入ります。1コマの長さを1.5〜4秒から選べ、1コマずつトリミングもできます。動画は何秒目から使うかも選べます。まだ写真がない旅行でも、日ごとに写真を足せます。"
                ),
                Item(
                    icon: "camera.filters",
                    title: "色味と画面の形（Pro）",
                    detail: "ダイジェストの色味（フィルム・あたたかい・すっきり・白黒）と、正方形・横長の形はTravory Proで使えます。Proでなくても選んで試せます。"
                )
            ]
        ),
        WhatsNew(
            version: "3.1",
            items: [
                Item(
                    icon: "person.2.wave.2.fill",
                    title: "割り勘と精算ができます",
                    detail: "費用ごとに「払った人」と「割り勘する人」を選べます。運転した人を外したり、人ごとに金額を決めたりもできます。最後に「さくら → 自分 ¥3,200」のように、誰が誰にいくら払えばよいかが出て、LINEなどで送れます。予定にしない水やお土産の立て替えも「支出を足す」から入れられます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "star.fill",
                    title: "旅行に「行きたい場所」を持てます",
                    detail: "予定に入れるほどではないけれど気になる場所を、場所保存から旅行に足せます。旅行の地図に ☆ で出て、今いる場所から近い順に並びます。決まったら「予定に入れる」で日程へ。共有した相手にも見えます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "airplane.arrival",
                    title: "着いた先の時刻で入れられます",
                    detail: "海外の旅行で、予定の終了時刻を着いた先の時間帯で入れられます。「パリ 15:00 発 → ドーハ 23:00 着」のように、乗り継ぎの便も正しい時刻で出ます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "banknote.fill",
                    title: "旅行ごとに計算する通貨を選べます",
                    detail: "費用の画面の「計算する通貨」で、予算・合計・割り勘を円以外（ユーロやドルなど）で出せます。海外にお住まいの方の旅行にも使えます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "mappin.and.ellipse",
                    title: "保存した場所を県で絞り込めます",
                    detail: "場所保存の一覧と地図を、県ごとに絞り込めるようにしました。日付を入れずに「いつか行きたい」場所として残すこともできます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "chart.bar.xaxis",
                    title: "旅の記録が見られます",
                    detail: "「思い出」の右上の「記録」から、これまでの旅行の回数・のべ日数・行った都道府県・使った金額を見られます。行った県は日本地図で塗られ、年ごとにも切り替えられます。Travoryを使う前に行った県も「行った県を足す」から足せ、写真に残っている場所から探すこともできます。1年の旅をカードにして送ることもできます。"
                ),
                Item(
                    icon: "map.fill",
                    title: "フォトマップが見やすくなりました",
                    detail: "日本地図を大きく出し、写真を入れた県の数と、地方ごとの一覧で見られるようにしました。写真の無い県を押すと、すぐ写真を選べます。Travory Proなら「カメラロールから自動追加」で、写真に残っている場所から行った県を見つけて、まとめて入れられます。"
                ),
                Item(
                    icon: "photo.fill",
                    title: "旅行計画の写真が大きくなりました",
                    detail: "旅行計画を開いたときの写真を大きくし、下の日程が写真の上にかぶさるように動きます。費用の画面、保存した場所の一覧、新しい旅行計画を作る画面も、見やすく作り直しました。"
                ),
                Item(
                    icon: "paintpalette.fill",
                    title: "新しいテーマ「モカ」（Pro）",
                    detail: "生成りの地に、モカとチャコールを合わせたテーマです。写真が映える落ち着いた色です。Travory Proに含まれます。"
                )
            ]
        ),
        WhatsNew(
            version: "3.0",
            items: [
                Item(
                    icon: "person.2.fill",
                    title: "カレンダーを分けて、友達と共有できます",
                    detail: "カレンダーの題名を押すと、「家族」「友達」のようなカレンダーを作って切り替えられます。共有すれば、その予定を家族や友達と一緒に見て書けます。カレンダーでタグを選ぶと、そのタグの予定だけを表示できます。"
                ),
                Item(
                    icon: "film.stack",
                    title: "旅のダイジェスト動画を作れます",
                    detail: "「アルバム」は「思い出」になりました。旅行中に撮った写真と動画を2秒ずつつないだ短い動画を、1日ごと・旅行全体で作れます。時刻と行った場所の名前が入り、使う写真は選び直したり、あとからもらった写真を足したりでき、文字の位置も選べます。Travory Proなら「Travory」の印なしで、好きな文字も入れられます。"
                ),
                Item(
                    icon: "globe",
                    title: "予定ごとに時間帯を選べます",
                    detail: "何ヶ国も回る旅行でも、予定ごとに現地の時刻で入れられます。場所を選ぶとその場所の時刻になり、日ごとに時間帯も決められます。旅行中に日本時間の予定があれば、現地の時刻に合わせるかをお聞きします。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "calendar.badge.plus",
                    title: "iPhoneのカレンダーに追加できます",
                    detail: "旅行計画や予定を、iPhoneのカレンダーにも追加できます。追加先にGoogleのカレンダーを選べばGoogleカレンダーにも出ます。Travoryで直すと、カレンダーの予定も直ります。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "calendar",
                    title: "iPhoneの予定をTravoryで見られます",
                    detail: "祝日や仕事などのiPhoneのカレンダーの予定を、Travoryのカレンダーに並べて見られます。カレンダーの上のボタンで、iCloud・Googleなどアカウントごとに出し分けられます。"
                ),
                Item(
                    icon: "square.and.arrow.down",
                    title: "ほかのカレンダーの予定を読み込めます",
                    detail: "Googleカレンダーなどから書き出したファイル（.ics）を、メールやファイルから「Travoryで開く」か、カレンダーの題名を押して「ファイル（.ics）から読み込む」で取り込めます。もう一度読み込んでも2重にならず、新しい内容に直ります。"
                ),
                Item(
                    icon: "book.closed.fill",
                    title: "旅のしおりを冊子で作れます（Pro）",
                    detail: "旅行計画を、表紙・日程と地図・持ち物・費用・メモのA5の冊子（PDF）にできます。印刷したり、アプリを入れていない家族にLINEで送ったりできます。デザインは3つから選べます。ホーム画面のアイコンも選べるようになりました。Travory Proに含まれます。"
                ),
                Item(
                    icon: "gift.fill",
                    title: "お土産のリストを同行者と一緒に使えます",
                    detail: "共有した旅行では、お土産のリストを同行者と一緒に見て書けます。家族旅行で、誰が何を買ったかを同じリストで確かめられます。サプライズのお土産は「自分だけ」にできます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "photo.on.rectangle.angled",
                    title: "フォトマップの写真をスライドで見返せます",
                    detail: "日本地図の県を押すと、その県の写真を大きく表示して、横にスライドして見返せるようになりました。写真の追加や削除は、右上の「編集」からできます。ご要望をいただいて改善しました。"
                ),
                Item(
                    icon: "note.text",
                    title: "メモを何枚も書けます",
                    detail: "旅行のメモ帳に、メモを何枚も書けるようになりました。共有した旅行では、メモごとに「みんなで見る」か「自分だけ」を選べます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "externaldrive.fill",
                    title: "データを書き出して保存できます",
                    detail: "プロフィールの「データの書き出し・読み込み」から、旅行計画・予定・場所・写真を1つのファイルにして保存できます。iCloudのデータが失われても、このファイルから戻せます。iPhoneの中にも毎日の控えを残しています。"
                )
            ]
        ),
        WhatsNew(
            version: "2.9.1",
            items: [
                Item(
                    icon: "exclamationmark.icloud.fill",
                    title: "iCloudにつながっていないときにお知らせします",
                    detail: "旅行計画はiCloudに保存されています。iCloudからサインアウトしていたり、確認待ちになっていたりすると、一覧が空に見えることがあります。そのときは旅行計画の上にお知らせを出し、確認のしかたをご案内します。iCloudの容量がいっぱいで保存できていないときもお知らせします。"
                ),
                Item(
                    icon: "doc.text.magnifyingglass",
                    title: "iCloudにつながらなくても予定を確かめられます",
                    detail: "旅行計画の控えを端末にも残すようにしました。iCloudにつながらず一覧が空のときは、ホームの「前回の控えを見る」から、日程・予約番号・持ち物を見られます（見ることだけできます）。旅行中にiCloudが外れても、予定を確かめられます。"
                ),
                Item(
                    icon: "stethoscope",
                    title: "データの診断ができます",
                    detail: "旅行計画が見当たらないときに、端末とiCloudのどちらに残っているかを確かめ、戻し方をご案内します。ホームの「以前の旅行計画が見当たらないときは」や、プロフィールの「ヘルプ・サポート」から開けます。結果はそのまま開発者に送れます（旅行計画の中身は送りません）。"
                ),
                Item(
                    icon: "exclamationmark.icloud",
                    title: "旅行計画が見えなくなったらお知らせします",
                    detail: "削除していないのに旅行計画が1件も見えなくなったときは、ホームでお知らせし、データの診断へご案内します。"
                ),
                Item(
                    icon: "lock.shield",
                    title: "アカウント削除を間違えて押さないようにしました",
                    detail: "アカウント削除をサインアウトと別の画面に分け、消える前に控えを保存でき、「削除」と入力しないと進めないようにしました。iCloudのデータも含めてすべて消える操作のためです。"
                ),
                Item(
                    icon: "mappin.circle.fill",
                    title: "予定の住所が正しく出るようになりました",
                    detail: "予定の詳細で、場所の住所の代わりに現在地の国名が出ていたのを直しました。ご報告をいただいて修正しました。"
                ),
                Item(
                    icon: "pencil",
                    title: "持ち物を1つずつ編集できます",
                    detail: "持ち物・お土産・やりたいことのリストで、項目の右の「…」から名前やメモを書き換えられるようになりました。"
                ),
                Item(
                    icon: "calendar",
                    title: "日程に曜日が出ます",
                    detail: "日程の「Day 1」の日付に、曜日も出るようにしました。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "calendar",
                    title: "カレンダーから旅行計画が開けないことがあったのを直しました",
                    detail: "カレンダーで旅行計画を押すと、詳細が開いてすぐにカレンダーへ戻ってしまうことがありました。"
                )
            ]
        ),
        WhatsNew(
            version: "2.9",
            items: [
                Item(
                    icon: "photo.on.rectangle.angled",
                    title: "スクリーンショットからも予約を入れられます",
                    detail: "予約サイトのアプリの確認画面や e チケットのスクリーンショットから、予約番号・日時・便名・金額を読み取れるようになりました。予約を追加 →「予約メール・画像から取り込む」→「写真から読み取る」で選んでください。メールが届かない予約も取り込めます。画像はこの端末の中だけで読み取ります。Travory Pro に含まれます。"
                ),
                Item(
                    icon: "square.and.arrow.up.fill",
                    title: "共有メニューから Travory に送れます",
                    detail: "メールの本文を選んだり、写真アプリで確認画面のスクリーンショットを開いたりして、共有メニューの「Travory」を選ぶと送れます。Travory を開くと、どの旅行の予約か選んで取り込めます。コピーして貼り付ける手間がなくなります。Travory Pro に含まれます。"
                ),
                Item(
                    icon: "calendar.badge.checkmark",
                    title: "予約と日程がつながりました",
                    detail: "予約に場所（地図）とメモを入れられるようになり、「行程にも追加する」で日程にそのまま入ります。日程で直した時刻・場所・メモも予約に反映されます。予約を直して保存すると、日程で入れた場所やメモが消えていた不具合も直しました。2泊以上の宿やレンタカーは、チェックアウト・返却の日にも予定が入ります。ご報告・ご要望をいただいて対応しました。"
                ),
                Item(
                    icon: "parkingsign.circle.fill",
                    title: "予約に「駐車場」が増えました",
                    detail: "予約の種類に「駐車場」を足しました。入庫と出庫の日時、場所、予約番号を残せます。「行程にも追加する」で入庫と出庫の日の行程に並び、駐車場の予約確認メールからの取り込みにも対応しています。"
                ),
                Item(
                    icon: "mappin.and.ellipse",
                    title: "地図の施設を押して選べます",
                    detail: "地図に出ている「羽田空港」のような施設を押すと、そのまま場所に選んだり、経路や保存ができるようになりました。検索で出ない場所は、地図を長押しするとピンを立てて登録できます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "note.text",
                    title: "旅行ごとのメモ帳",
                    detail: "リストのタブの「メモ」に、旅行のメモを自由に書けます。共有した旅行では、全員で見て書けます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "photo.fill",
                    title: "共有した旅行の写真が全員に出ます",
                    detail: "旅行の写真が、共有コードで参加した人にも出るようになりました。誰かが写真を変えると、全員の写真が変わります。ご要望をいただいて対応しました。"
                ),
                Item(
                    icon: "clock",
                    title: "予定に終了時刻と費用のメモ",
                    detail: "予定に終わる時刻を入れられるようになり、日程に「10:00〜11:30」のように出ます。費用には「2人分」「駐車場代込み」のようなメモを付けられます。予定のメモは、何行でも全部表示するようにしました。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "arrow.up.arrow.down",
                    title: "リストを並び替えられます",
                    detail: "持ち物・お土産・やりたいことのリストで「並び替え」を押すと、旅程や買う順に並べ替えられます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "paintpalette.fill",
                    title: "テーマが4つ増えました",
                    detail: "「ミルクティー」「くすみピンク」「アフタヌーンティー」「ホワイトゴールド」の4つを足しました。カフェのような茶色、ドライフラワーのような大人っぽいピンク、白い器にベリー色、白と金のラグジュアリーです。プロフィールの「アプリ設定」から選べます。Travory Pro に含まれます。"
                ),
                Item(
                    icon: "dollarsign.arrow.circlepath",
                    title: "費用を外貨でも入れられます",
                    detail: "予定や予約の費用の「円」を押すと、ドル・ユーロ・ウォンなどの通貨を選べます。両替したレートを入れると円に直して予算に入ります。レートは旅行ごとに1つで、予算の画面の「為替レート」からまとめて直せます。無料でお使いいただけます。"
                ),
                Item(
                    icon: "hand.draw.fill",
                    title: "横にスライドしてタブを移るかを選べます",
                    detail: "旅行計画の画面で、横にスライドして隣のタブへ移る動きを、プロフィールの「アプリ設定」→「操作」でオフにできるようになりました。日程を横になぞって地図のタブへ移ってしまう、というご意見をいただいて追加しました。"
                )
            ]
        ),
        WhatsNew(
            version: "2.8",
            items: [
                Item(
                    icon: "envelope.open.fill",
                    title: "予約確認メールから予約を入れられます",
                    detail: "予約を追加するときに「予約メールから取り込む」を押して確認メールを貼り付けると、予約番号・日時・便名・金額などを読み取って入力欄に入れます。往復の航空券のように1通に複数の予約があっても、順に開いて登録できます。保存する前に内容を確かめられます。メールはこの端末の中だけで読み取り、どこにも送りません。Travory Pro に含まれます。"
                ),
                Item(
                    icon: "yensign.circle.fill",
                    title: "予約に費用を入れられます",
                    detail: "予約に費用を入れると、予算の合計に入ります。「行程にも追加する」をオンにした予約は、行程の予定の金額としても並び、どちらで直しても同じ金額にそろいます。"
                ),
                Item(
                    icon: "person.2.fill",
                    title: "一緒に行く人ごとの予定を分けて見られます",
                    detail: "共有した旅行計画で、予定ごとに「参加する人」を選べるようになりました。日程と地図の上の「全員 / 自分 / 〇〇」で、その人の予定だけに絞って見られます。出発地が違って現地で集まる旅行でも、それぞれの移動が一目で分かります。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "person.text.rectangle.fill",
                    title: "共有メンバーの名前が出ます",
                    detail: "共有メンバーを名前で表示するようにしました。共有画面の「呼び方を変更」から、その旅行での呼び方（「父」「さくら」など）に変えられます。"
                ),
                Item(
                    icon: "photo.stack.fill",
                    title: "1つの県に何枚も写真を残せます",
                    detail: "日本全国フォトマップで県を選ぶと、その県の写真が一覧で開きます。1つの県に30枚まで追加でき、地図に出す写真は「代表にする」で選べます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "map.fill",
                    title: "フォトマップをいくつも作れます",
                    detail: "「家族旅行」「一人旅」のように、フォトマップを分けて作れるようになりました。アルバムの作成で種類に「フォトマップ」を選んでください。2つ目以降は Travory Pro に含まれます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "checklist.checked",
                    title: "フォトマップの写真をまとめて削除できます",
                    detail: "県の写真の一覧で「選択」を押すと、いくつかの写真を選んでまとめて削除できます。"
                ),
                Item(
                    icon: "icloud.fill",
                    title: "フォトマップの登録がiCloudで引き継がれます",
                    detail: "どの県にどの写真を登録したかを、iCloudで同期するようにしました。これまではアプリを入れ直すと、地図が空に戻ってしまうことがありました。写真そのものの保管は、これまでどおり Travory Pro に含まれます。"
                )
            ]
        ),
        WhatsNew(
            version: "2.7",
            items: [
                Item(
                    icon: "globe.europe.africa.fill",
                    title: "海外旅行の時差に対応しました",
                    detail: "予定や予約の時刻を「現地時間」「日本時間」のどちらで入れるか選べるようになりました。現地時間で入れた予定は、日本にいても現地に着いても入れたとおりの時刻で表示されます。これまでは現地に着くと時差の分だけ時刻がずれていました。飛行機の予約では出発と到着をそれぞれの時間で入れられ、所要時間も時差込みで正しく出ます。ご要望をいただいて対応しました。"
                ),
                Item(
                    icon: "clock.arrow.2.circlepath",
                    title: "これまでの海外旅行も直せます",
                    detail: "以前に作った海外旅行で、現地の時刻のつもりで入れた予定がある場合は、旅行計画のタイムスケジュールの上に「現地時間にそろえる」が表示されます。押すと、時刻の数字はそのままで現地時間として扱います。"
                ),
                Item(
                    icon: "arrow.triangle.turn.up.right.diamond.fill",
                    title: "経路案内でGoogleマップを選べます",
                    detail: "「プロフィール」→「経路案内のアプリ」で、Appleマップ・Googleマップ・毎回選ぶ から選べます。すべての画面の経路案内がこの設定で開きます。Googleマップのアプリが入っていなくても、ブラウザで開きます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "pin.fill",
                    title: "宿や集合場所を、その日の一番上に出せます",
                    detail: "予約にチェックアウトや返却の日時を入れて「日程の一番上に表示」をオンにすると、泊まっている間や借りている間の毎日、日程の一番上に「2泊目 / 全3泊」のように表示されます。予定も「…」から「一番上に固定」を選ぶと、集合場所のようにその日ずっと気にしたいものを上に出せます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "checklist.checked",
                    title: "予定をまとめて削除できます",
                    detail: "予定計画と旅行計画のタイムスケジュールで「選択」を押すと、いくつかの予定を選んでまとめて削除できます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "trash.fill",
                    title: "削除した旅行計画を戻せます",
                    detail: "旅行計画を削除しても、30日間は「最近削除した旅行計画」から戻せるようになりました。旅行計画の一覧の下か、プロフィールから開けます。これまでは削除すると取り戻す方法がありませんでした。"
                ),
                Item(
                    icon: "person.2.badge.gearshape.fill",
                    title: "共有した計画の変更が届くようになりました",
                    detail: "共有した旅行計画に後から予定を足しても、相手には最初の内容のまま表示されることがありました。同行者が自分の持ち物にチェックを入れただけで、古い内容で上書きされてしまっていたためです。お互いの変更が消えずに届くように直しました。ご報告をいただいて修正しました。"
                ),
                Item(
                    icon: "arrow.triangle.2.circlepath",
                    title: "共有の内容が自動で最新になります",
                    detail: "アプリを開き直したときや、旅行計画を開いたときに、同行者の変更を自動で取り込みます。旅行計画の画面を下に引っぱるか、共有ボタンから開く画面の「今すぐ更新」で、いつでも最新の内容にできます。最後に更新した時刻も、共有ボタンから確認できます。"
                ),
                Item(
                    icon: "cloud.sun.fill",
                    title: "天気が表示されないことがあったのを直しました",
                    detail: "出発がちょうど10日後の旅行で、「設定された場所には天気の情報がありませんでした」と出て天気が表示されないことがありました。天気予報は出発の9日前から見られるため、それより前は「出発の9日前になると天気が表示されます」とご案内します。目的地を入力してすぐ保存すると位置が登録されず、天気が出ないことがあった問題も直しました。すでに作った旅行計画も、開くと自動で直ります。"
                )
            ]
        ),
        WhatsNew(
            version: "2.6",
            items: [
                Item(
                    icon: "tag.fill",
                    title: "タグで予定を仕分けられます",
                    detail: "「仕事」「遊び」など、自由に作ったタグで予定を分けられるようになりました。一覧をタグで絞り込めるので、探している予定にすぐたどり着けます。カレンダーに出る点も、タグの色になります。"
                ),
                Item(
                    icon: "bell.badge.fill",
                    title: "通知のタイミングを選べます",
                    detail: "「1週間前」「前日の夜」「1時間前」など、鳴らすタイミングを予定ごとに選べるようになりました。よく使う組み合わせは、種別ごとの初期設定として保存できます。これまでは入れるか消すかしかなく、選んだ内容も残りませんでした。"
                ),
                Item(
                    icon: "paintpalette.fill",
                    title: "テーマが14種類増えました",
                    detail: "色だけでなく、書体や角の形、カードの作りまで変わります。買い切りで、これから増えるぶんも含まれます。桜・瀬戸内・紅葉・雪国は、旬のあいだ購入なしでお使いいただけます。プロフィールの「Travory Pro」から、それぞれの見え方をご覧いただけます。"
                ),
                Item(
                    icon: "icloud.and.arrow.up.fill",
                    title: "写真をiCloudでお預かりします",
                    detail: "これまで写真は端末の中だけにあり、機種変更やアプリの入れ直しで消えてしまっていました。旅行のカバー写真・場所の写真・アルバムの写真を、お客様ご自身のiCloudにも保管します。Travory Proに含まれます。"
                ),
                Item(
                    icon: "list.bullet.clipboard.fill",
                    title: "お土産・やりたいことのリストが増えました",
                    detail: "旅行計画の「リスト」から、持ち物・お土産・やりたいことを切り替えられます。お土産には「誰に」を書いておけるので、お店で迷いません。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "arrow.down.doc.fill",
                    title: "持ち物を前の旅行から持ってこられます",
                    detail: "「前の旅行から」を押すと、以前の旅行のリストをそのまま取り込めます。チェックは外した状態で入り、同じ名前のものは重ねません。「よく使う持ち物」の候補も、自分で追加・削除・並べ替えができるようになりました。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "yensign.circle.fill",
                    title: "画像に実際に使った金額が出ます",
                    detail: "旅行の記録を画像で書き出すとき、実際に使った金額を記録していればそちらを表示します。まだ記録していない項目は予定の金額のままです。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "magnifyingglass",
                    title: "保存した場所をそのまま検索できます",
                    detail: "場所の詳細から、その場所の名前でネット検索できるようになりました。営業時間や口コミを調べるのに、名前をコピーして貼り直す手間が要りません。"
                ),
                Item(
                    icon: "checklist",
                    title: "やることリストが引き継げます",
                    detail: "これまで端末の中だけに保存していたため、アプリを入れ直すと消えてしまっていました。他のデータと同じようにiCloudで同期され、機種を変えてもそのまま残ります。無料でお使いいただけます。"
                ),
                Item(
                    icon: "cloud.sun.fill",
                    title: "旅行中の天気が日ごとに出ます",
                    detail: "複数日の旅行で、1日目・2日目…とそれぞれの日の天気を並べるようにしました。旅行中なのに「10日前になると表示されます」と出てしまう問題も直しています。"
                ),
                Item(
                    icon: "mappin.and.ellipse",
                    title: "場所まわりを使いやすくしました",
                    detail: "訪問場所を先に登録しなくても、タイムスケジュールを追加するときにその場で場所を選べます。登録した場所が複数あるときは、経路案内の行き先を選べるようになりました。"
                ),
                Item(
                    icon: "list.bullet.rectangle",
                    title: "おでかけの画面を整理しました",
                    detail: "詳細・編集・タイムスケジュールの追加を、余白と区切り線で見やすくしました。タイムスケジュールには件数が出ます。"
                ),
                Item(
                    icon: "clock.fill",
                    title: "日常の予定に終わる時刻を入れられます",
                    detail: "始まりだけでなく、終わりの時刻も設定できるようになりました。"
                ),
                Item(
                    icon: "moon.fill",
                    title: "ダークモードを見やすくしました",
                    detail: "背景が真っ黒で境目が分かりにくかったため、少し明るい色に変えました。"
                ),
                Item(
                    icon: "ipad",
                    title: "iPadでの表示を修正",
                    detail: "画面の中身が左の細い列に詰め込まれてしまう問題を直しました。"
                )
            ]
        ),
        WhatsNew(
            version: "2.4",
            items: [
                Item(
                    icon: "checkmark.circle.fill",
                    title: "実際に使った金額を記録できます",
                    detail: "予定をタップして「実際に使った金額」を入力すると、予算との差額が分かります。予算サマリーでは旅行全体の予算と実績を比べられます。ご要望をいただいて追加しました。"
                ),
                Item(
                    icon: "mappin.and.ellipse",
                    title: "登録できる場所が大きく増えました",
                    detail: "検索が表示中の範囲に限られていたため、遠くの場所が見つからない状態でした。全国から探せるようにし、住所でも検索できるようにしました。地図を長押しすれば、検索に出てこない場所も登録できます。"
                ),
                Item(
                    icon: "person.2.fill",
                    title: "割り勘の人数を変えられます",
                    detail: "予算サマリーで人数を自由に増減できるようになりました。アプリを使っていない同行者がいる場合や、共有していない旅行でも割り勘を計算できます。"
                ),
                Item(
                    icon: "lightbulb.fill",
                    title: "ご意見・ご要望を送れるようになりました",
                    detail: "「ヘルプ・サポート」から、欲しい機能や気になった点をそのまま送れます。いただいた声には必ず目を通しています。"
                ),
                Item(
                    icon: "paintpalette.fill",
                    title: "アプリの色を変えられます",
                    detail: "ご存じでしたか？「プロフィール」→「アプリ設定」から、アプリ全体の配色を選べます。白黒やパステルピンクもご用意しています。"
                ),
                Item(
                    icon: "cloud.sun.fill",
                    title: "天気が日本語で表示されます",
                    detail: "「Mostly Cloudy」のような英語表記を、「くもり時々晴れ」のように日本語で表示するようにしました。"
                ),
                Item(
                    icon: "plus.circle.fill",
                    title: "追加しやすくしました",
                    detail: "「旅行計画」「予定計画」は見出しの横に、「場所保存」は画面の右下に追加ボタンを置きました。件数が増えても、下までスクロールせずに追加できます。"
                ),
                Item(
                    icon: "link.badge.plus",
                    title: "共有コードの不具合を修正",
                    detail: "共有コードを送っても相手が参加できないことがある問題を修正しました。コードは発行が完了してから表示されます。海外での時刻表示も修正しました。"
                ),
                Item(
                    icon: "lock.fill",
                    title: "ロック画面ウィジェットの切り替えを調整",
                    detail: "旅行中のタイムテーブルが、予定の時刻から5分後に次の予定へ切り替わるようになりました。"
                )
            ]
        )
    ]
}
