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
                title: "テーマが19種類増えます",
                detail: "色だけではありません。書体・角の丸み・縁・影・カードの形まで変わるので、"
                      + "同じアプリでも別物のように見えます。"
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

            bullet("季節のテーマ（桜・瀬戸内・紅葉・雪国）は、旬のあいだ購入なしでもお試しいただけます。ご購入いただくと一年中お使いいただけます。")
            bullet("これから増えるテーマも、追加のお支払いなしで使えます。")
            bullet("ホーム画面のアイコンも、旅の計画・空と地球・窓の景色・空と海から選べます。")
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：旅のしおり（PDF）

    private var featureBooklet: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "book.closed.fill",
                title: "旅のしおりを、冊子で作れます",
                detail: "表紙・日ごとの日程と地図・持ち物とお土産・費用・メモを、A5 の冊子（PDF）にまとめます。"
                      + "印刷して持って行ったり、アプリを入れていない家族に LINE で送ったりできます。"
            )
            bullet("デザインは「シンプル」「かわいい」「和風」の3つから選べます。")
            bullet("入れるページは選べます。自分だけのお土産やメモ、予約番号は入りません。")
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
            Text(highlighted.map { "「\($0.displayName)」を使う" } ?? "Travory Pro")
                .font(MemoryFont.serif(32, weight: .semibold))
                .foregroundColor(theme.text)
                .multilineTextAlignment(.center)
                .padding(.top, -8)
            Text("一度の購入で、下の8つがずっと使えます。\n月額や年額はありません。")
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

    /// 表紙の中の購入ボタン（やさしい青の大きなボタンと、購入を復元）
    @ViewBuilder
    private var heroPurchase: some View {
        VStack(spacing: 4) {
            switch store.loadingState {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: 52)
            case .failed:
                Button("価格を読み込み直す") { Task { await store.loadProduct() } }
                    .font(.subheadline.bold())
                    .foregroundColor(Self.softBlue)
                    .frame(maxWidth: .infinity, minHeight: 52)
            case .loaded:
                Button {
                    Task { await store.purchase() }
                } label: {
                    Group {
                        if store.purchaseState == .purchasing {
                            ProgressView().tint(.white)
                        } else {
                            Text(store.displayPrice.map { "\($0) で購入" } ?? "購入")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(Self.softBlue))
                    .foregroundColor(.white)
                    .shadow(color: Self.softBlue.opacity(0.3), radius: 10, y: 4)
                }
                .disabled(store.purchaseState == .purchasing || store.purchaseState == .restoring)
                Button {
                    Task { await store.restore() }
                } label: {
                    Text(store.purchaseState == .restoring ? "復元しています…" : "購入を復元")
                        .font(.footnote)
                        .foregroundColor(theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .disabled(store.purchaseState == .purchasing || store.purchaseState == .restoring)
            }
            if case .failed(let message) = store.purchaseState {
                Text(message)
                    .font(.caption)
                    .foregroundColor(theme.error)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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
            sectionTitle("無料と Pro のちがい")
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
        sectionTitle("くわしく")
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
                title: "コラージュ・ポスター・日記の、すべてのデザイン",
                detail: "旅行中に撮った写真から作る写真コラージュ・旅行ポスター・旅行日記で、Pro のデザインが使えます。"
                      + "作ったものに「Travory」の印も入りません。"
            )
            bullet("写真コラージュ：マガジン・ミニマル・チケット・フォトブース・ジャーナル")
            bullet("旅行ポスター：ヴィンテージ・マガジン表紙・文字の切り抜き・スプリット・デュオトーン")
            bullet("旅行日記：ジャーナル")
            bullet("作るのは無料です。コラージュのポラロイド・フィルム・グリッド、ポスターのエディトリアル・フレーム・ポストカード、日記のスクラップブックは、買わなくても使えます。")
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：旅の振り返り

    private var featureRecap: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "film.stack",
                title: "色味と好きな形で、自分だけの旅の動画に",
                detail: "旅行中に撮った写真と動画から、1日ごと・旅行全体の短い動画を作ります。"
                      + "Pro なら、全部のコマを同じ色味にそろえ、正方形や横長でも作れます。"
            )
            // 色味は言葉では伝わらないので、同じ絵にかけて並べる
            DigestLookShowcase()
            bullet("色味は「フィルム」「あたたかい」「すっきり」「白黒」「レトロ」「光もれ」「ヴィンテージ」「シネマ」の8種。形は縦長に加えて、投稿向けの正方形と、テレビで見る横長。")
            bullet("右下と最後の「Travory」の印が入らず、場所の名前の代わりに好きな文字も入れられます。")
            bullet("文字の書体も「明朝」「丸ゴシック」「エレガント」「タイプライター」から選べます。")
            bullet("動画を作るのは無料です。昔のデジカメのような「デジカメ」の色味とカメラの日付、題名と行程の地図のカード、トリミング、1コマの長さも、無料でお使いいただけます。")
            bullet("撮り直しは要りません。カメラロールから自動で選び、自分で選び直すこともできます。動画は iPhone の中だけで作ります。")
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの③：写真の保管

    private var featurePhotoSync: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "icloud.and.arrow.up.fill",
                title: "写真をiCloudでお預かりします",
                detail: "旅行計画のカバー写真、保存した場所の写真、アルバムの写真を、"
                      + "お客様ご自身のiCloudにも保管します。"
            )

            bullet("**機種変更やアプリの入れ直しでも写真が残ります。** これまで写真は端末の中だけにあり、端末を変えると記録は残っても写真が消えていました。")
            bullet("同じApple Accountの端末どうしで、同じ写真が見られます。")
            bullet("預け先はお客様のiCloudです。開発者が見ることはできません。")
            bullet("ご購入いただいた時点で、それまでに保存した写真もまとめてお預かりします。")
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：スクリーンショットから行きたい場所を保存（3.5）

    private var featurePlaceScreenshot: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "text.viewfinder",
                title: "SNSのスクショから、行きたい場所を保存",
                detail: "Instagram や TikTok で見つけたお店・景色の投稿をスクリーンショットして送ると、"
                      + "写っている店名や「📍」の場所を読み取って地図で探し、候補を見せます。押すだけで「行きたい場所」に入ります。"
            )
            bullet("場所保存の「＋」→「スクリーンショットから」で、5枚までまとめて読めます。写真アプリの共有メニューから「Travory」を選んでも送れます。")
            bullet("違う場所が出たときは、読み取った言葉を押して探し直せます。店名が写っていない投稿や、文字が小さい画像では見つからないことがあります。")
            bullet("画像はこの iPhone の中だけで読み取り、どこにも送りません。")
            bullet("買う前に\(PlaceScreenshotTrial.limit)回まで試せます。地図で探す・Google マップなどのリンクを共有して保存するのは、これまでどおり無料です。")
        }
        .padding(16)
        .themedCard()
    }

    // MARK: - 入っているもの：フォトマップの「カメラロールから自動追加」（3.1）

    private var featurePhotoMapScan: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureHeading(
                icon: "sparkle.magnifyingglass",
                title: "カメラロールから、行った県を自動で追加",
                detail: "日本全国フォトマップの「カメラロールから自動追加」で、写真に残っている場所から行った県を見つけます。"
                      + "県ごと・撮った年ごとに写真が並ぶので、選んでまとめて地図に入れられます。"
            )
            bullet("入れた県は、写真を撮った年で旅の記録にも入ります。Travory を使う前の旅行も、写真があれば記録に残せます。")
            bullet("同じ県でも年が違えば別の旅行として分かれるので、選びやすくなっています。")
            bullet("写真はこの iPhone の中だけで調べ、どこにも送りません。")
            bullet("県を押して1枚ずつ写真を入れるのは、これまでどおり無料です。")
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
                title: "予約確認メールやスクショから、予約の入力を手伝います",
                detail: "飛行機・新幹線・宿・レストラン・チケットの予約確認メールや、予約の確認画面のスクリーンショットから、"
                      + "予約番号・日時・便名・金額などを読み取り、読み取れた項目を入力欄に入れます。打ち直す手間が減ります。"
            )

            // 何が起きるのかは、文章より見本のほうが早く伝わる
            reservationEmailDemo

            bullet("往復の航空券のように、1通に複数の予約があっても順に登録できます。")
            bullet("海外の空港や宿は、現地の時間で入ります。")
            bullet("予約サイトのアプリで確認していてメールが無い予約も、画面のスクリーンショットから読み取れます。")
            // 必ず読めるとは言わない（3.8。「全く読み込まない」というレビューから）
            bullet("メールの書き方や画像の写り方によっては、読み取れない項目があります。そのときは手で入れてください。")
            bullet("メールアプリや写真アプリの共有メニューから「Travory」を選ぶだけでも送れます。")
            // 4.0：旅程の文章（ご要望から）
            bullet("ChatGPT などで作った旅程の文章を貼ると、日ごとの予定にまとめて入れられます。")
            bullet("ChatGPT などのアプリの共有メニューから「Travory」を選び「旅程として送る」と、新しい旅行計画を作るか、今ある旅行に予定を入れられます。")
            bullet("保存する前に内容を確かめられます。メールや画像はこの端末の中だけで読み取り、どこにも送りません。")
            bullet("予約を手で入力する機能は、これまでどおり無料です。")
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
                    demoEndpoint("神戸空港", "07:30")
                    Spacer()
                    Image(systemName: "airplane")
                        .font(.caption)
                        .foregroundColor(accent)
                    Spacer()
                    demoEndpoint("那覇空港", "09:35")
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
                title: "買い切りです",
                detail: "月額・年額の支払いはありません。一度だけです。"
            )
            benefitRow(
                icon: "iphone",
                title: "同じApple Accountの端末で使えます",
                detail: "買い直しは不要です。機種を変えたら「購入を復元」から戻せます。"
            )
            benefitRow(
                icon: "lock.open",
                title: "買わなくても、記録と計画の機能はすべて使えます",
                detail: "旅行計画・予定・場所の保存・アルバム・共有・やることリストは無料のままです。標準のテーマも3種類そのままお使いいただけます。"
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

    @ViewBuilder
    private var purchaseArea: some View {
        VStack(spacing: 12) {
            switch store.loadingState {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 54)

            case .failed(let message):
                VStack(spacing: 10) {
                    Text("価格を読み込めませんでした")
                        .font(.subheadline.bold())
                        .foregroundColor(theme.text)
                    Text(message)
                        .font(.caption)
                        .foregroundColor(theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("もう一度読み込む") {
                        Task { await store.loadProduct() }
                    }
                    .font(.subheadline.bold())
                    .foregroundColor(accent)
                }
                .frame(maxWidth: .infinity)
                .padding(16)

            case .loaded:
                Button {
                    Task { await store.purchase() }
                } label: {
                    HStack(spacing: 8) {
                        if store.purchaseState == .purchasing {
                            ProgressView().tint(onAccent)
                        } else {
                            Text(store.displayPrice.map { "\($0) で購入" } ?? "購入")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(
                        RoundedRectangle(cornerRadius: theme.radius(.large)).fill(accent)
                    )
                    .foregroundColor(onAccent)
                }
                .disabled(store.purchaseState == .purchasing || store.purchaseState == .restoring)

                Button {
                    Task { await store.restore() }
                } label: {
                    Text(store.purchaseState == .restoring ? "復元しています…" : "購入を復元")
                        .font(.subheadline)
                        .foregroundColor(theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(store.purchaseState == .purchasing || store.purchaseState == .restoring)
            }

            if case .failed(let message) = store.purchaseState {
                Text(message)
                    .font(.caption)
                    .foregroundColor(theme.error)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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
            case .plan: return "計画"
            case .memories: return "思い出"
            case .comfort: return "安心と見た目"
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
        case .reservation: return "飛行機・宿・お店の予約を読み取って入力"
        case .place: return "Instagram や TikTok の投稿から地図へ"
        case .booklet: return "印刷したり、家族に送ったり"
        case .digest: return "レトロ・シネマなど8種、正方形と横長も"
        case .memories: return "コラージュ・ポスター・日記、印なし"
        case .photoMap: return "写真の場所から、日本全国フォトマップへ"
        case .photoSync: return "機種変更しても写真が残る"
        case .themes: return "色も書体も変わる19種と、アイコン"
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
        case .reservation: return "予約メールから自動で入力"
        case .place: return "スクショから行きたい場所を保存"
        case .booklet: return "旅のしおりを冊子（PDF）に"
        case .digest: return "旅の動画を、好きな色味と形で"
        case .memories: return "思い出のデザインが全部使える"
        case .photoMap: return "行った県を自動で地図に"
        case .photoSync: return "写真を iCloud にも保管"
        case .themes: return "テーマとアイコンを着せ替え"
        }
    }

    /// 無料と Pro のちがいの表
    static let comparisonRows: [(name: String, free: String, pro: String)] = [
        ("予約", "手で入力", "メール・スクショから自動入力"),
        ("行きたい場所", "地図で探す・リンクから保存", "SNSのスクショから保存"),
        ("旅のしおり", "なし", "PDFの冊子に"),
        ("ダイジェスト", "縦長で作れる（色味はデジカメも）", "色味8種・正方形と横長・書体・印なし"),
        ("コラージュなど", "基本のデザイン（印あり）", "すべてのデザイン・印なし"),
        ("フォトマップ", "県ごとに写真を入れる", "カメラロールから自動追加"),
        ("写真の保管", "この端末の中", "iCloudにも保管"),
        ("テーマ", "標準の3種", "19種と、アプリのアイコン"),
    ]
}
