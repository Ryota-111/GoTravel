import Foundation
import SwiftUI
import StoreKit

/// Travory Pro の紹介ページ。
///
/// これまで買い切りへの入口は「アプリ設定 → テーマ」の中だけで、
/// テーマを選びに行った人しか存在に気づけなかった。
/// **何が入っているのかを一枚で説明する場所**として独立させ、
/// プロフィールから直接開けるようにしている。
///
/// 購入の処理そのものは `ProStore` が持つ。ここは説明と入口だけ。
struct ProView: View {

    /// テーマ一覧から「このテーマを使いたい」で開かれたときに、そのテーマ名を見出しに出す。
    /// プロフィールから開いたときは nil
    var highlighted: ThemePreset.ThemeType? = nil
    /// 買えたらすぐ閉じるか。使いたい機能から開かれたとき（予約メールの取り込みなど）は、
    /// 買ったその場で元の画面に戻して使ってもらう
    var dismissesOnPurchase = false

    @ObservedObject private var store = ProStore.shared
    /// 月額・年額の管理（App Store の画面）を出しているか（4.0）
    @State private var showsManageSubscriptions = false
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    private var theme: ThemePreset { themeManager.currentTheme }

    /// この画面の差し色。
    ///
    /// **`primary` を直接使わないこと。** 白黒テーマは `primary` が白で、
    /// 背景も白なので、アイコンも購入ボタンも見えなくなる。
    /// `actionFill` は白黒のときだけ黒を返す
    private var accent: Color { theme.actionFill }

    /// 差し色で塗った面の上に置く文字の色。
    /// 白地に白文字（白黒テーマ）を出さないために、明るさから決める
    private var onAccent: Color { ThemePreset.readableText(on: accent) }

    var body: some View {
        // iPad・Mac の広い画面では、中身を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
    }

    @ViewBuilder private var editorBody: some View {
        // 上で「できること」を一覧で見せ、押すと下の詳しい説明へ飛ぶ（4.0）
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 24) {
                // Travory の青とオレンジの表紙。値段と購入も表紙の中に置く（読み終えなくても買える）
                hero

                overview { feature in
                    withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(feature, anchor: .top) }
                }
                comparison

                detailHeading
                // 予約メールの取り込みを先頭に置く（Pro の目玉）
                featureReservationEmail.id(ProFeature.reservation)
                featurePlaceScreenshot.id(ProFeature.place)
                featureBooklet.id(ProFeature.booklet)
                featureRecap.id(ProFeature.digest)
                featureMemories.id(ProFeature.memories)
                featurePhotoMapScan.id(ProFeature.photoMap)
                featurePhotoSync.id(ProFeature.photoSync)
                featureThemes.id(ProFeature.themes)
                onceOnlyCard

                if !store.isPurchased {
                    purchaseArea
                }

                footnote
            }
            .padding(20)
        }
        }
        .background(theme.backgroundLight.ignoresSafeArea())
        .navigationTitle("Travory Pro")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store.isPurchased) { _, purchased in
            guard purchased else { return }
            // テーマから開かれていたら、買えたその場で当てる
            if let highlighted {
                themeManager.setTheme(highlighted)
                dismiss()
            } else if dismissesOnPurchase {
                dismiss()
            }
        }
    }

    // MARK: - 入っているもの②：テーマ

    private var featureThemes: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "paintpalette.fill",
                title: String(localized: "テーマが19種類増えます"),
                detail: String(localized: "色だけではありません。書体・角の丸み・縁・影・カードの形まで変わるので、")
                      + String(localized: "同じアプリでも別物のように見えます。")
            )

            // 色の点だけでは、どんな画面になるのかが伝わらない。
            // 買う前にいちばん知りたいのはそこなので、実際の見え方を並べる
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(ThemePreset.ThemeType.premiumCases, id: \.self) { type in
                        let preset = ThemePreset(type: type)

                        VStack(alignment: .leading, spacing: 7) {
                            ThemePreviewCard(preset: preset, width: 132)

                            HStack(spacing: 5) {
                                Text(type.displayName)
                                    .font(.caption.bold())
                                    .foregroundColor(theme.text)
                                    .lineLimit(1)

                                if let season = type.season {
                                    Text(season.displayName)
                                        .font(.caption2.bold())
                                        .foregroundColor(theme.secondaryText)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(
                                            Capsule().fill(theme.secondaryText.opacity(0.12))
                                        )
                                }
                            }

                            Text(type.subtitle)
                                .font(.caption2)
                                .foregroundColor(theme.tertiaryText)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(width: 132, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
            }
            // 広い画面の余白（readableFormWidth）が、この横の並びの中にまで入らないようにする
            .resetFormMargins()
            // カードの内側の余白を打ち消して、見本を端まで流す
            .padding(.horizontal, -16)

            bullet(String(localized: "季節のテーマ（桜・瀬戸内・紅葉・雪国）は、旬のあいだ購入なしでもお試しいただけます。ご購入いただくと一年中お使いいただけます。"))
            bullet(String(localized: "これから増えるテーマも、追加のお支払いなしで使えます。"))
            bullet(String(localized: "ホーム画面のアイコンも、旅の計画・空と地球・窓の景色・空と海から選べます。"))
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：旅のしおり（PDF）

    private var featureBooklet: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "book.closed.fill",
                title: String(localized: "旅のしおりを、冊子で作れます"),
                detail: String(localized: "表紙・日ごとの日程と地図・持ち物とお土産・費用・メモを、A5 の冊子（PDF）にまとめます。")
                      + String(localized: "印刷して持って行ったり、アプリを入れていない家族に LINE で送ったりできます。")
            )
            bullet(String(localized: "デザインは「シンプル」「かわいい」「和風」の3つから選べます。"))
            bullet(String(localized: "入れるページは選べます。自分だけのお土産やメモ、予約番号は入りません。"))
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 表紙（4.0）

    private var hero: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(LinearGradient(colors: [Self.softBlue, .orange.opacity(0.8)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("travel, upgraded")
                .font(MemoryFont.hand(24))
                .foregroundColor(.orange.opacity(0.85))
            Text(highlighted.map { String(localized: "「\($0.displayName)」を使う") } ?? "Travory Pro")
                .font(MemoryFont.serif(32, weight: .semibold))
                .foregroundColor(theme.text)
                .multilineTextAlignment(.center)
                .padding(.top, -8)
            Text(store.isPurchased ? String(localized: "下の8つが使えます。") : String(localized: "下の8つが使えます。\n年額・月額・買い切りから選べます。"))
                .font(.subheadline)
                .foregroundColor(theme.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if store.isPurchased {
                Label("ご利用中です。ありがとうございます", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Self.softBlue)
                    .padding(.top, 8)
                subscriptionStatus
            } else {
                heroPurchase
                    .padding(.top, 8)
                    .padding(.horizontal, 12)
            }
        }
        .padding(.top, 18)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        // 枠は付けず、ページの上がふんわり色づくだけにする（青とオレンジの淡い光）
        .background(
            ZStack {
                RadialGradient(colors: [Self.softBlue.opacity(0.22), .clear],
                               center: UnitPoint(x: 0.15, y: 0.1), startRadius: 0, endRadius: 260)
                RadialGradient(colors: [Color.orange.opacity(0.16), .clear],
                               center: UnitPoint(x: 0.9, y: 0.35), startRadius: 0, endRadius: 240)
            }
            .padding(.horizontal, -20)
            .padding(.top, -120)
            .allowsHitTesting(false)
        )
    }

    /// やさしい青（表紙とボタン）
    private static let softBlue = Color(red: 0.29, green: 0.56, blue: 0.97)

    /// 表紙の中の買うところ（年額・月額・買い切りを選んで買う。やさしい青）
    private var heroPurchase: some View {
        ProPlanPicker(accent: Self.softBlue)
    }

    /// 月額・年額で使っている人に、次の更新日と、解約や変更をするところを出す（4.0）
    @ViewBuilder
    private var subscriptionStatus: some View {
        if let plan = store.activePlan, plan.isSubscription {
            VStack(spacing: 6) {
                if let date = store.renewalDate {
                    Text(store.willExpire
                         ? String(localized: "\(plan.name)・\(Self.dayText(date))まで使えます（自動更新はオフ）")
                         : String(localized: "\(plan.name)・次の更新日は\(Self.dayText(date))"))
                        .font(.caption)
                        .foregroundColor(theme.secondaryText)
                }
                Button("サブスクリプションを管理") { showsManageSubscriptions = true }
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(Self.softBlue)
            }
            .manageSubscriptionsSheet(isPresented: $showsManageSubscriptions)
        }
    }

    private static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("yyyy年M月d日", template: "yMMMd")
        return formatter.string(from: date)
    }

    // MARK: - 一覧（4.0）

    /// Pro でできることの一覧。色付きのアイコンと一言を、まとまりごとに1枚に並べる。押すと下の詳しい説明へ飛ぶ
    private func overview(onSelect: @escaping (ProFeature) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(ProFeature.Group.allCases, id: \.self) { group in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.title)
                            .font(theme.displayFont(.headline))
                            .foregroundColor(theme.text)
                        Text(group.english)
                            .font(MemoryFont.hand(17))
                            .foregroundColor(.orange)
                    }
                    .padding(.leading, 4)
                    let features = ProFeature.allCases.filter { $0.group == group }
                    VStack(spacing: 0) {
                        ForEach(Array(features.enumerated()), id: \.element) { index, feature in
                            if index > 0 { Divider().padding(.leading, 58) }
                            Button { onSelect(feature) } label: { row(feature) }
                                .buttonStyle(.plain)
                        }
                    }
                    .themedCard()
                }
            }
        }
    }

    private func row(_ feature: ProFeature) -> some View {
        HStack(spacing: 14) {
            Image(systemName: feature.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(feature.color.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(theme.text)
                Text(feature.subtitle)
                    .font(.caption)
                    .foregroundColor(theme.secondaryText)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(theme.tertiaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("押すと詳しい説明へ移ります")
    }

    /// 無料と Pro のちがい。買わなくても使えるものを、並べて見せる
    private var comparison: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(String(localized: "無料と Pro のちがい"))
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("").frame(width: 76, alignment: .leading)
                    Text("無料").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Pro").foregroundColor(accent).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption.bold())
                .foregroundColor(theme.secondaryText)
                .padding(.vertical, 8)
                ForEach(Array(ProFeature.comparisonRows.enumerated()), id: \.offset) { index, row in
                    Divider()
                    HStack(alignment: .top, spacing: 8) {
                        Text(row.name)
                            .font(.caption.bold())
                            .foregroundColor(theme.text)
                            .frame(width: 76, alignment: .leading)
                        Text(row.free)
                            .font(.caption)
                            .foregroundColor(theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.pro)
                            .font(.caption.bold())
                            .foregroundColor(theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 9)
                }
            }
            Text("旅行計画・予定・場所の保存・アルバム・共有・やることリスト・費用と割り勘は、買わなくてもすべて使えます。")
                .font(.caption2)
                .foregroundColor(theme.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .themedCard()
    }

    private var detailHeading: some View {
        sectionTitle(String(localized: "くわしく"))
            .padding(.top, 4)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(theme.displayFont(.headline))
            .foregroundColor(theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 入っているもの：写真コラージュ・旅行ポスター・旅行日記（4.0 で説明を足した）

    private var featureMemories: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "square.grid.3x3.square",
                title: String(localized: "コラージュ・ポスター・日記の、すべてのデザイン"),
                detail: String(localized: "旅行中に撮った写真から作る写真コラージュ・旅行ポスター・旅行日記で、Pro のデザインが使えます。")
                      + String(localized: "作ったものに「Travory」の印も入りません。")
            )
            bullet(String(localized: "写真コラージュ：マガジン・ミニマル・チケット・フォトブース・ジャーナル"))
            bullet(String(localized: "旅行ポスター：ヴィンテージ・マガジン表紙・文字の切り抜き・スプリット・デュオトーン"))
            bullet(String(localized: "旅行日記：ジャーナル"))
            bullet(String(localized: "作るのは無料です。コラージュのポラロイド・フィルム・グリッド、ポスターのエディトリアル・フレーム・ポストカード、日記のスクラップブックは、買わなくても使えます。"))
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：旅の振り返り

    private var featureRecap: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "film.stack",
                title: String(localized: "色味と好きな形で、自分だけの旅の動画に"),
                detail: String(localized: "旅行中に撮った写真と動画から、1日ごと・旅行全体の短い動画を作ります。")
                      + String(localized: "Pro なら、全部のコマを同じ色味にそろえ、正方形や横長でも作れます。")
            )
            // 色味は言葉では伝わらないので、同じ絵にかけて並べる
            DigestLookShowcase()
            bullet(String(localized: "色味は「フィルム」「あたたかい」「すっきり」「白黒」「レトロ」「光もれ」「ヴィンテージ」「シネマ」の8種。形は縦長に加えて、投稿向けの正方形と、テレビで見る横長。"))
            bullet(String(localized: "右下と最後の「Travory」の印が入らず、場所の名前の代わりに好きな文字も入れられます。"))
            bullet(String(localized: "文字の書体も「明朝」「丸ゴシック」「エレガント」「タイプライター」から選べます。"))
            bullet(String(localized: "動画を作るのは無料です。昔のデジカメのような「デジカメ」の色味とカメラの日付、題名と行程の地図のカード、トリミング、1コマの長さも、無料でお使いいただけます。"))
            bullet(String(localized: "撮り直しは要りません。カメラロールから自動で選び、自分で選び直すこともできます。動画は iPhone の中だけで作ります。"))
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの③：写真の保管

    private var featurePhotoSync: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "icloud.and.arrow.up.fill",
                title: String(localized: "写真をiCloudでお預かりします"),
                detail: String(localized: "旅行計画のカバー写真、保存した場所の写真、アルバムの写真を、")
                      + String(localized: "お客様ご自身のiCloudにも保管します。")
            )

            bullet(String(localized: "**機種変更やアプリの入れ直しでも写真が残ります。** これまで写真は端末の中だけにあり、端末を変えると記録は残っても写真が消えていました。"))
            bullet(String(localized: "同じApple Accountの端末どうしで、同じ写真が見られます。"))
            bullet(String(localized: "預け先はお客様のiCloudです。開発者が見ることはできません。"))
            bullet(String(localized: "ご購入いただいた時点で、それまでに保存した写真もまとめてお預かりします。"))
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：スクリーンショットから行きたい場所を保存（3.5）

    private var featurePlaceScreenshot: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "text.viewfinder",
                title: String(localized: "SNSのスクショから、行きたい場所を保存"),
                detail: String(localized: "Instagram や TikTok で見つけたお店・景色の投稿をスクリーンショットして送ると、")
                      + String(localized: "写っている店名や「📍」の場所を読み取って地図で探し、候補を見せます。押すだけで「行きたい場所」に入ります。")
            )
            bullet(String(localized: "場所保存の「＋」→「スクリーンショットから」で、5枚までまとめて読めます。写真アプリの共有メニューから「Travory」を選んでも送れます。"))
            bullet(String(localized: "違う場所が出たときは、読み取った言葉を押して探し直せます。店名が写っていない投稿や、文字が小さい画像では見つからないことがあります。"))
            bullet(String(localized: "画像はこの iPhone の中だけで読み取り、どこにも送りません。"))
            bullet(String(localized: "買う前に\(PlaceScreenshotTrial.limit)回まで試せます。地図で探す・Google マップなどのリンクを共有して保存するのは、これまでどおり無料です。"))
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：フォトマップの「カメラロールから自動追加」（3.1）

    private var featurePhotoMapScan: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "sparkle.magnifyingglass",
                title: String(localized: "カメラロールから、行った県を自動で追加"),
                detail: String(localized: "日本全国フォトマップの「カメラロールから自動追加」で、写真に残っている場所から行った県を見つけます。")
                      + String(localized: "県ごと・撮った年ごとに写真が並ぶので、選んでまとめて地図に入れられます。")
            )
            bullet(String(localized: "入れた県は、写真を撮った年で旅の記録にも入ります。Travory を使う前の旅行も、写真があれば記録に残せます。"))
            bullet(String(localized: "同じ県でも年が違えば別の旅行として分かれるので、選びやすくなっています。"))
            bullet(String(localized: "写真はこの iPhone の中だけで調べ、どこにも送りません。"))
            bullet(String(localized: "県を押して1枚ずつ写真を入れるのは、これまでどおり無料です。"))
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの①：予約メールの取り込み（目玉）

    private var featureReservationEmail: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("おすすめ")
                .font(.caption2.bold())
                .foregroundColor(onAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(accent))

            featureHeading(
                icon: "envelope.open.fill",
                title: String(localized: "予約確認メールやスクショから、予約の入力を手伝います"),
                detail: String(localized: "飛行機・新幹線・宿・レストラン・チケットの予約確認メールや、予約の確認画面のスクリーンショットから、")
                      + String(localized: "予約番号・日時・便名・金額などを読み取り、読み取れた項目を入力欄に入れます。打ち直す手間が減ります。")
            )

            // 何が起きるのかは、文章より見本のほうが早く伝わる
            reservationEmailDemo

            bullet(String(localized: "往復の航空券のように、1通に複数の予約があっても順に登録できます。"))
            bullet(String(localized: "海外の空港や宿は、現地の時間で入ります。"))
            bullet(String(localized: "予約サイトのアプリで確認していてメールが無い予約も、画面のスクリーンショットから読み取れます。"))
            // 必ず読めるとは言わない（3.8。「全く読み込まない」というレビューから）
            bullet(String(localized: "メールの書き方や画像の写り方によっては、読み取れない項目があります。そのときは手で入れてください。"))
            bullet(String(localized: "メールアプリや写真アプリの共有メニューから「Travory」を選ぶだけでも送れます。"))
            // 4.0：旅程の文章（ご要望から）
            bullet(String(localized: "ChatGPT などで作った旅程の文章を貼ると、日ごとの予定にまとめて入れられます。"))
            bullet(String(localized: "ChatGPT などのアプリの共有メニューから「Travory」を選び「旅程として送る」と、新しい旅行計画を作るか、今ある旅行に予定を入れられます。"))
            bullet(String(localized: "保存する前に内容を確かめられます。メールや画像はこの端末の中だけで読み取り、どこにも送りません。"))
            bullet(String(localized: "予約を手で入力する機能は、これまでどおり無料です。"))
        }
        .padding(16)
        .themedCard()
    }

    /// 確認メール → 予約 の見本。実際の予約カードに近い見た目にする
    private var reservationEmailDemo: some View {
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Label("確認メール", systemImage: "envelope")
                    .font(.caption2.bold())
                    .foregroundColor(theme.secondaryText)
                Text("2026年10月6日　SKY 111便\n神戸 07:30 → 那覇 09:35\n予約番号：K7Q2PX\nお支払金額：12,800円")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: AppRadius.medium).fill(theme.secondaryText.opacity(0.08)))

            Image(systemName: "arrow.down")
                .font(.caption.bold())
                .foregroundColor(accent)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "airplane")
                        .font(.system(size: 13))
                        .foregroundColor(accent)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(accent.opacity(0.14)))
                    Text("SKY111")
                        .font(.subheadline.bold())
                        .foregroundColor(theme.text)
                    Spacer()
                    Text("¥12,800")
                        .font(.caption.bold())
                        .foregroundColor(theme.secondaryText)
                }
                HStack {
                    demoEndpoint(String(localized: "神戸空港"), "07:30")
                    Spacer()
                    Image(systemName: "airplane")
                        .font(.caption)
                        .foregroundColor(accent)
                    Spacer()
                    demoEndpoint(String(localized: "那覇空港"), "09:35")
                }
                Text("予約番号  K7Q2PX")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.text)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.medium)
                    .fill(accent.opacity(0.06))
                    .overlay(RoundedRectangle(cornerRadius: AppRadius.medium).stroke(accent.opacity(0.35), lineWidth: 1))
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("見本：確認メールの便名・時刻・予約番号・金額が、そのまま予約に入ります")
    }

    private func demoEndpoint(_ place: String, _ time: String) -> some View {
        VStack(spacing: 1) {
            Text(place)
                .font(.caption.bold())
                .foregroundColor(theme.text)
            Text(time)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(theme.text)
        }
    }

    // MARK: - 買い方の説明

    private var onceOnlyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            benefitRow(
                icon: "checkmark.circle",
                title: String(localized: "年額・月額・買い切りから選べます"),
                detail: String(localized: "年額は1週間無料で試せます。年額と月額はいつでも解約でき、買い切りは一度だけのお支払いでずっと使えます。前に買い切りを購入された方は、そのままお使いいただけます。")
            )
            benefitRow(
                icon: "iphone",
                title: String(localized: "同じApple Accountの端末で使えます"),
                detail: String(localized: "買い直しは不要です。機種を変えたら「購入を復元」から戻せます。")
            )
            benefitRow(
                icon: "arrow.uturn.backward.circle",
                title: String(localized: "年額・月額をやめても、記録は消えません"),
                detail: String(localized: "旅行計画や作った思い出はそのまま残ります。Pro の機能が使えなくなり、テーマは標準に戻ります。")
            )
            benefitRow(
                icon: "lock.open",
                title: String(localized: "買わなくても、記録と計画の機能はすべて使えます"),
                detail: String(localized: "旅行計画・予定・場所の保存・アルバム・共有・やることリストは無料のままです。標準のテーマも3種類そのままお使いいただけます。")
            )
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 部品

    private func featureHeading(icon: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundColor(accent)
                Text(title)
                    .font(theme.displayFont(.headline))
                    .foregroundColor(theme.text)
            }

            Text(detail)
                .font(.subheadline)
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 行頭に点を置いた説明文。**強調** はそのまま太字になる
    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(accent.opacity(0.45))
                .frame(width: 5, height: 5)
                .padding(.top, 6)

            Text(.init(text))
                .font(.caption)
                .foregroundColor(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func benefitRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundColor(accent)
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundColor(theme.text)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Purchase

    private var purchaseArea: some View {
        ProPlanPicker(accent: accent)
    }

    private var footnote: some View {
        Text("お支払いはAppleが取り扱います。開発者がクレジットカード番号などを受け取ることはありません。")
            .font(.caption2)
            .foregroundColor(theme.tertiaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - シートで開くとき

/// テーマ一覧から開かれる購入画面。
/// 中身は `ProView` そのままで、閉じるボタンだけ足す
struct ProSheet: View {
    let highlighted: ThemePreset.ThemeType?
    var dismissesOnPurchase = false

    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // iPad・Mac の広い画面では、中身を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
    }

    @ViewBuilder private var editorBody: some View {
        NavigationStack {
            ProView(highlighted: highlighted, dismissesOnPurchase: dismissesOnPurchase)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("閉じる") { dismiss() }
                            .foregroundColor(themeManager.currentTheme.secondaryText)
                    }
                }
        }
    }
}

// MARK: - Pro でできること（一覧と、無料とのちがい。4.0）

/// Pro の機能。一覧のタイルと、下の詳しい説明の場所（スクロールの目印）に使う
enum ProFeature: Hashable, CaseIterable {
    case reservation, place, booklet
    case digest, memories, photoMap
    case photoSync, themes

    enum Group: CaseIterable {
        case plan, memories, comfort
        var title: String {
            switch self {
            case .plan: return String(localized: "計画")
            case .memories: return String(localized: "思い出")
            case .comfort: return String(localized: "安心と見た目")
            }
        }
        var english: String {
            switch self {
            case .plan: return "plan"
            case .memories: return "remember"
            case .comfort: return "keep & style"
            }
        }
    }

    /// 一覧のアイコンの色
    var color: Color {
        switch self {
        case .reservation: return .blue
        case .place: return .orange
        case .booklet: return .green
        case .digest: return .purple
        case .memories: return .pink
        case .photoMap: return .teal
        case .photoSync: return .cyan
        case .themes: return .indigo
        }
    }

    /// 一覧の小さな説明
    var subtitle: String {
        switch self {
        case .reservation: return String(localized: "飛行機・宿・お店の予約を読み取って入力")
        case .place: return String(localized: "Instagram や TikTok の投稿から地図へ")
        case .booklet: return String(localized: "印刷したり、家族に送ったり")
        case .digest: return String(localized: "レトロ・シネマなど8種、正方形と横長も")
        case .memories: return String(localized: "コラージュ・ポスター・日記、印なし")
        case .photoMap: return String(localized: "写真の場所から、日本全国フォトマップへ")
        case .photoSync: return String(localized: "機種変更しても写真が残る")
        case .themes: return String(localized: "色も書体も変わる19種と、アイコン")
        }
    }

    var group: Group {
        switch self {
        case .reservation, .place, .booklet: return .plan
        case .digest, .memories, .photoMap: return .memories
        case .photoSync, .themes: return .comfort
        }
    }

    var icon: String {
        switch self {
        case .reservation: return "envelope.open.fill"
        case .place: return "text.viewfinder"
        case .booklet: return "book.closed.fill"
        case .digest: return "film.stack"
        case .memories: return "square.grid.3x3.square"
        case .photoMap: return "sparkle.magnifyingglass"
        case .photoSync: return "icloud.and.arrow.up.fill"
        case .themes: return "paintpalette.fill"
        }
    }

    /// タイルの一言
    var title: String {
        switch self {
        case .reservation: return String(localized: "予約メールから自動で入力")
        case .place: return String(localized: "スクショから行きたい場所を保存")
        case .booklet: return String(localized: "旅のしおりを冊子（PDF）に")
        case .digest: return String(localized: "旅の動画を、好きな色味と形で")
        case .memories: return String(localized: "思い出のデザインが全部使える")
        case .photoMap: return String(localized: "行った県を自動で地図に")
        case .photoSync: return String(localized: "写真を iCloud にも保管")
        case .themes: return String(localized: "テーマとアイコンを着せ替え")
        }
    }

    /// 無料と Pro のちがいの表
    static let comparisonRows: [(name: String, free: String, pro: String)] = [
        (String(localized: "予約"), String(localized: "手で入力"), String(localized: "メール・スクショから自動入力")),
        (String(localized: "行きたい場所"), String(localized: "地図で探す・リンクから保存"), String(localized: "SNSのスクショから保存")),
        (String(localized: "旅のしおり"), String(localized: "なし"), String(localized: "PDFの冊子に")),
        (String(localized: "ダイジェスト"), String(localized: "縦長で作れる（色味はデジカメも）"), String(localized: "色味8種・正方形と横長・書体・印なし")),
        (String(localized: "コラージュなど"), String(localized: "基本のデザイン（印あり）"), String(localized: "すべてのデザイン・印なし")),
        (String(localized: "フォトマップ"), String(localized: "県ごとに写真を入れる"), String(localized: "カメラロールから自動追加")),
        (String(localized: "写真の保管"), String(localized: "この端末の中"), String(localized: "iCloudにも保管")),
        (String(localized: "テーマ"), String(localized: "標準の3種"), String(localized: "19種と、アプリのアイコン")),
    ]
}
