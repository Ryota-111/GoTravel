import Foundation

// MARK: - Travory でできること（4.4。ご要望から）
//
// アプリでできることを1か所にまとめ、映像で実際の使い方を見せる。
// 映像はアプリに入れず、公式サイト（travory-web）の `/media/features/` に置いて読む。
// アプリの大きさを増やさず、アプリを出し直さなくても映像を差し替えたり、英語・韓国語の画面の映像を足したりできる。
// ネットにつながっていなければ、映像の代わりに説明の文だけを見せる

/// 機能1つ
struct FeatureTourItem: Identifiable, Hashable {
    /// 映像のファイル名にもする（`<id>.mp4`・`<id>.jpg`）
    let id: String
    let icon: String
    let title: String
    let summary: String
    /// 使い方の手順（画面の名前は実際の画面の文言に合わせる）
    let steps: [String]
    /// Travory Pro で使える機能
    var isPro = false
}

/// 機能のまとまり
struct FeatureTourGroup: Identifiable {
    let id: String
    let title: String
    let items: [FeatureTourItem]
}

enum FeatureTour {
    /// 映像の置き場所
    static var mediaBase: URL {
        #if DEBUG
        // ウェブに置く前に、Mac の中の映像で確かめる（`-TravoryFeatureMediaDir <フォルダ>`）
        if let directory = UserDefaults.standard.string(forKey: "TravoryFeatureMediaDir"), !directory.isEmpty {
            return URL(fileURLWithPath: directory, isDirectory: true)
        }
        #endif
        return URL(string: "https://travory-web.pages.dev/media/features/")!
    }

    /// 映像の URL。英語・韓国語は、その言語の画面で撮った映像（`<id>-en.mp4`）。
    /// 無ければ日本語の映像を使う（`fallbackVideoURL`）
    static func videoURL(for item: FeatureTourItem, languageCode: String? = AppLanguage.featureVideoSuffix) -> URL {
        let suffix = languageCode.map { "-\($0)" } ?? ""
        return mediaBase.appendingPathComponent("\(item.id)\(suffix).mp4")
    }

    /// 日本語の画面で撮った映像（どの言語でも、まずこれはある）
    static func fallbackVideoURL(for item: FeatureTourItem) -> URL {
        mediaBase.appendingPathComponent("\(item.id).mp4")
    }

    /// 映像を読むまで出す、最初のコマの絵
    static func posterURL(for item: FeatureTourItem) -> URL {
        mediaBase.appendingPathComponent("\(item.id).jpg")
    }

    static var allItems: [FeatureTourItem] { groups.flatMap(\.items) }

    static var groups: [FeatureTourGroup] {
        [
            FeatureTourGroup(id: "plan", title: String(localized: "計画を立てる"), items: [
                FeatureTourItem(
                    id: "trip", icon: "airplane.departure",
                    title: String(localized: "旅行の計画を作る"),
                    summary: String(localized: "名前・行き先・日にちを入れるだけで、旅行の計画ができます。出発が近づくと、日ごとの天気も出ます。"),
                    steps: [String(localized: "「計画」の「旅行計画」の右の＋を押す"),
                            String(localized: "名前・行き先・日にちを順に入れる"),
                            String(localized: "表紙の写真を選んで保存する（あとからでも変えられる）")]),
                FeatureTourItem(
                    id: "schedule", icon: "list.bullet.rectangle",
                    title: String(localized: "日程に予定を並べる"),
                    summary: String(localized: "日ごとに予定を時刻の順に並べます。予定と予定の間に移動手段を入れたり、地図で順番に見たりできます。"),
                    steps: [String(localized: "旅行を開き、「日程」で Day を選ぶ"),
                            String(localized: "「追加」から予定を足す（時刻・場所・費用・メモ）"),
                            String(localized: "予定の間の＋で、電車や徒歩などの移動手段を選ぶ"),
                            String(localized: "「地図」で、その日の予定を順番に見る")]),
                FeatureTourItem(
                    id: "reservation", icon: "envelope.open",
                    title: String(localized: "予約メールから取り込む"),
                    summary: String(localized: "ホテルや飛行機の予約確認メールを貼り付けると、日時や場所を読み取って予約と日程に入れます。"),
                    steps: [String(localized: "旅行を開き、「予約確認」の「予約を追加」を押す"),
                            String(localized: "「予約メール・画像から取り込む」で、メールの文を貼り付けて「読み取る」を押す"),
                            String(localized: "読み取った内容を確かめて保存する")],
                    isPro: true),
                FeatureTourItem(
                    id: "ai", icon: "sparkles",
                    title: String(localized: "AI と一緒に旅程を作る"),
                    summary: String(localized: "一緒に行く人やペース、したいことを選ぶと、AI へのお願いの文を作ります。AI が返した旅程を貼ると、そのまま日程に入ります。"),
                    steps: [String(localized: "日程の「追加」から「AI と一緒に作る」を押す"),
                            String(localized: "一緒に行く人・ペース・したいことを選び、お願いの文をコピーする"),
                            String(localized: "ChatGPT などに送り、返ってきた旅程を「文章を入力する」に貼って読み取る")]),
                FeatureTourItem(
                    id: "lists", icon: "checklist",
                    title: String(localized: "持ち物・お土産のリスト"),
                    summary: String(localized: "持ち物、お土産、やりたいこと、メモを旅行ごとにまとめられます。お土産は渡す人ごとに分けられます。"),
                    steps: [String(localized: "旅行を開き、「リスト」を選ぶ"),
                            String(localized: "上で「持ち物」「お土産」「やりたいこと」「メモ」を切り替える"),
                            String(localized: "項目を足し、用意できたらチェックする")]),
                FeatureTourItem(
                    id: "share", icon: "person.2.fill",
                    title: String(localized: "みんなで計画する"),
                    summary: String(localized: "共有コードを送るだけで、一緒に行く人と同じ計画を見たり直したりできます。アプリが無い人も、ウェブのページで見られます。"),
                    steps: [String(localized: "旅行を開き、右上の人のマークを押す"),
                            String(localized: "「コードを送る」で、LINE などで共有コードを送る"),
                            String(localized: "受け取った人は「計画」の「共有に参加」でコードを入れる")]),
            ]),
            FeatureTourGroup(id: "money", title: String(localized: "お金"), items: [
                FeatureTourItem(
                    id: "money", icon: "yensign.circle",
                    title: String(localized: "費用と割り勘"),
                    summary: String(localized: "使ったお金を記録し、予算と比べられます。外貨で払った分も円に直し、誰が誰にいくら払えばよいかも計算します。"),
                    steps: [String(localized: "旅行を開き、「費用」を選ぶ"),
                            String(localized: "「支出を足す」で金額と払った人を入れる"),
                            String(localized: "「割り勘」に一緒に行く人を足すと、「精算」に誰が誰にいくら払うかが出る")]),
            ]),
            FeatureTourGroup(id: "calendar", title: String(localized: "カレンダー"), items: [
                FeatureTourItem(
                    id: "calendar", icon: "calendar",
                    title: String(localized: "カレンダーで予定を見る"),
                    summary: String(localized: "旅行は帯で、ふだんの予定や記念日も一緒に並びます。週や1日の時間割でも見られ、予定を長押しして動かせます。"),
                    steps: [String(localized: "「カレンダー」で日にちを押すと、その日の予定が下に出る"),
                            String(localized: "右上の表示の切り替えで「週の時間割で見る」「1日の時間割で見る」を選ぶ"),
                            String(localized: "予定を長押しして動かすと、時刻や日を変えられる")]),
                FeatureTourItem(
                    id: "quickadd", icon: "text.cursor",
                    title: String(localized: "1行ですぐ予定を入れる"),
                    summary: String(localized: "「明日15時 歯医者」のように1行で打つと、日付と時刻を読み取って予定にします。アクションボタンからも入れられます。"),
                    steps: [String(localized: "カレンダーの右上の＋で、1行で入れる画面を開く"),
                            String(localized: "「明日15時 歯医者」のように打ち、「保存」を押す"),
                            String(localized: "アクションボタンやコントロールセンターに Travory の「予定を入れる」を置くと、すぐ開ける")]),
            ]),
            FeatureTourGroup(id: "memories", title: String(localized: "場所と思い出"), items: [
                FeatureTourItem(
                    id: "places", icon: "mappin.and.ellipse",
                    title: String(localized: "行きたい場所を保存する"),
                    summary: String(localized: "気になるお店や景色を保存して、地図で見られます。コピーしたリンクやスクリーンショットからも入れられます。"),
                    steps: [String(localized: "「場所保存」の＋から「地図で探す」を選ぶ"),
                            String(localized: "「コピーしたリンクから」「スクリーンショットから」でも入れられる"),
                            String(localized: "右上の地図のボタンで、保存した場所を地図で見る")]),
                FeatureTourItem(
                    id: "photomap", icon: "map.fill",
                    title: String(localized: "フォトマップ"),
                    summary: String(localized: "行った都道府県を、写真で塗っていく地図です。世界地図や韓国・アメリカの地図もあります。"),
                    steps: [String(localized: "「思い出」のアルバムにある地図を開く"),
                            String(localized: "都道府県を押して、そこで撮った写真を選ぶ"),
                            String(localized: "「カメラロールから自動追加」で、撮った場所からまとめて入れることもできる")]),
                FeatureTourItem(
                    id: "digest", icon: "film.stack",
                    title: String(localized: "旅のダイジェスト動画"),
                    summary: String(localized: "旅行中に撮った写真と動画から、日程の場所の名前が入った短い動画を作ります。"),
                    steps: [String(localized: "「思い出」の旅のダイジェストで旅行を選ぶ"),
                            String(localized: "旅行全体か1日分を選び、「この範囲で作る」を押す"),
                            String(localized: "使う写真や動画を確かめて「作る」を押す"),
                            String(localized: "コマの「編集」で、トリミングや明るさを直せる")]),
                FeatureTourItem(
                    id: "keepsakes", icon: "photo.on.rectangle.angled",
                    title: String(localized: "思い出の1枚と旅行日記"),
                    summary: String(localized: "旅の写真から、コラージュやポスター、旅行日記を作れます。"),
                    steps: [String(localized: "「思い出」の「旅の思い出をつくる」で、写真コラージュ・旅行ポスター・旅行日記を選ぶ"),
                            String(localized: "旅行を選ぶと、その旅行の写真がはめ込まれる"),
                            String(localized: "下の見本を押して形を変え、「書き出す」で保存する")]),
                FeatureTourItem(
                    id: "record", icon: "chart.bar.fill",
                    title: String(localized: "旅の記録と年末のリプレイ"),
                    summary: String(localized: "旅に出た回数や行った都道府県、使った金額をまとめて見られます。年末には1年のふり返りを流します。"),
                    steps: [String(localized: "「思い出」の右上の「旅の記録」を開く"),
                            String(localized: "「リプレイを見る」で、1年のふり返りを流す")]),
            ]),
        ]
    }
}

/// 機能の紹介の映像を、受け取って端末（Caches）にしまう。
///
/// 映像のサーバーは範囲を指定した読み込みに応えないので、AVPlayer に URL を直接渡すと流れない。
/// まるごと受け取ってから流す。しまった映像は1週間で受け取り直す（ウェブ側の差し替えに追いつくため）
@MainActor
final class FeatureTourVideoStore {
    static let shared = FeatureTourVideoStore()

    /// 受け取り直すまでの日数（ウェブの /media/* のキャッシュと同じ1週間）
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    private let directory: URL
    private var inFlight: [URL: Task<URL, Error>] = [:]

    init(directory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FeatureTour", isDirectory: true)) {
        self.directory = directory
    }

    enum StoreError: Error { case notFound }

    /// 映像のファイル。Mac の中のファイル（開発版の確かめ）はそのまま返す
    func localFile(for url: URL, now: Date = Date()) async throws -> URL {
        if url.isFileURL {
            guard FileManager.default.fileExists(atPath: url.path) else { throw StoreError.notFound }
            return url
        }
        let file = directory.appendingPathComponent(url.lastPathComponent)
        if let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
           let modified = attributes[.modificationDate] as? Date,
           now.timeIntervalSince(modified) < Self.maxAge {
            return file
        }
        if let running = inFlight[url] { return try await running.value }
        let directory = directory
        let task = Task<URL, Error> {
            let (downloaded, response) = try await URLSession.shared.download(from: url)
            // その言語の映像が無いと 404 になる。そのときは日本語の映像へ
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.mimeType?.hasPrefix("video/") ?? false else {
                try? FileManager.default.removeItem(at: downloaded)
                throw StoreError.notFound
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: downloaded, to: file)
            return file
        }
        inFlight[url] = task
        defer { inFlight[url] = nil }
        return try await task.value
    }

    func discard(_ file: URL) {
        guard file.path.hasPrefix(directory.path) else { return }
        try? FileManager.default.removeItem(at: file)
    }
}

extension AppLanguage {
    /// 機能の紹介の映像の言語（英語は `en`、韓国語は `ko`、日本語は nil）
    static var featureVideoSuffix: String? {
        if isKorean { return "ko" }
        if isEnglish { return "en" }
        return nil
    }
}
