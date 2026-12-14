import SwiftUI
import UIKit

/// 「◯年の旅のリプレイ」（4.3）。音楽アプリの1年のふり返りのように、1枚ずつ自動で進むストーリーで見せる。
///
/// 右を押すと次へ、左を押すと前へ、押したままにすると止まる。下へなぞると閉じる。
/// VoiceOver を使っているあいだは自動で進めない
struct YearReplayView: View {
    let year: Int
    /// 記録の画面から開いたときは、最後の「詳しい記録を見る」を出さない（同じ画面を重ねないため）
    var showsStatsLink = true

    @EnvironmentObject private var travelPlanViewModel: TravelPlanViewModel
    @EnvironmentObject private var plansViewModel: PlansViewModel
    @EnvironmentObject private var authVM: AuthViewModel
    @StateObject private var placesVM = PlacesViewModel()
    @ObservedObject private var resolver = TripRegionResolver.shared
    @ObservedObject private var albumManager = AlbumManager.shared
    @ObservedObject private var visitedStore = VisitedPrefectureStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var index = 0
    @State private var progress: Double = 0
    @State private var paused = false
    @State private var pressStart: Date?
    @State private var covers: [String: UIImage] = [:]
    @State private var sharing = false
    @State private var showingStats = false

    private var now: Date { Date() }
    private var plans: [TravelPlan] { travelPlanViewModel.travelPlans }

    private var summary: TripStats.Summary {
        _ = resolver.version
        let photoMap = Set(albumManager.albums.filter(\.isJapanPhotoMap).flatMap(\.photoFileNames)
            .compactMap(PhotoMapFiles.prefecture(of:)))
        return TripStats.summary(plans: plans, places: placesVM.places, outings: plansViewModel.plans,
                                 photoMapPrefectures: photoMap, visitedPrefectures: visitedStore.records,
                                 region: { resolver.region($0, $1) }, period: .year(year), now: now)
    }

    private var replay: YearReplay {
        YearReplay.make(plans: plans, summary: summary, year: year, region: { resolver.region($0, $1) }, now: now)
    }

    var body: some View {
        let replay = replay
        let slides = ReplaySlide.slides(for: replay, coverCount: covers.count)
        let current = slides[min(index, slides.count - 1)]

        return GeometryReader { geo in
            ZStack {
                current.background
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.5), value: index)

                ReplaySlideContent(slide: current, replay: replay, covers: covers, reduceMotion: reduceMotion)
                    .id(current)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94)),
                                                                     removal: .opacity))
                    .padding(.top, 64)
                    .padding(.horizontal, 28)
                    .padding(.bottom, current == .outro ? 210 : 40)
                    .allowsHitTesting(false)

                gestureLayer(width: geo.size.width, slideCount: slides.count)

                if current == .outro {
                    outroButtons
                        .padding(.horizontal, 28)
                        .padding(.bottom, 28)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }

                topBar(slideCount: slides.count)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .light), trigger: index)
        .accessibilityAction(named: Text("次へ")) { go(to: index + 1, count: slides.count) }
        .accessibilityAction(named: Text("前へ")) { go(to: index - 1, count: slides.count) }
        .task {
            if let userId = authVM.userId { placesVM.setupFetchedResultsController(userId: userId) }
            loadCovers(replay)
            await resolver.resolve(TripStats.lookupCoordinates(plans: TripStats.finishedTrips(plans, now: now)))
        }
        .task(id: "\(index)|\(slides.count)") {
            await run(current, slideCount: slides.count)
        }
        .sheet(isPresented: $sharing) {
            let s = summary
            TripStatsShareSheet(summary: s, periodMark: String(year), periodTitle: String(localized: "\(String(year))年"),
                                heroPlan: plan(s.tripIds.first), longestPlan: plan(s.longestPlanId))
        }
        .sheet(isPresented: $showingStats) {
            TripStatsView(initialPeriod: .year(year), showsReplay: false)
                .environmentObject(travelPlanViewModel)
                .environmentObject(plansViewModel)
                .environmentObject(authVM)
        }
    }

    // MARK: - 進め方

    private func run(_ slide: ReplaySlide, slideCount: Int) async {
        progress = 0
        guard let duration = slide.duration else { progress = 1; return }
        let step = 0.05
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(Int(step * 1000)))
            if Task.isCancelled { return }
            if paused || voiceOver || sharing || showingStats { continue }
            progress += step / duration
            if progress >= 1 {
                go(to: index + 1, count: slideCount)
                return
            }
        }
    }

    private func go(to newIndex: Int, count: Int) {
        guard newIndex >= 0 else { progress = 0; return }
        guard newIndex < count else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { index = newIndex }
    }

    private func gestureLayer(width: CGFloat, slideCount: Int) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    // 指が触れているあいだは進めない（4.3。押したまま読めるように）
                    .onChanged { _ in
                        if pressStart == nil { pressStart = Date() }
                        paused = true
                    }
                    .onEnded { value in
                        let held = pressStart.map { Date().timeIntervalSince($0) } ?? 0
                        pressStart = nil
                        paused = false
                        let dx = value.translation.width, dy = value.translation.height
                        if dy > 120, abs(dy) > abs(dx) {
                            dismiss()
                        } else if dx < -60 {
                            go(to: index + 1, count: slideCount)
                        } else if dx > 60 {
                            go(to: index - 1, count: slideCount)
                        } else if held < 0.25, abs(dx) < 20, abs(dy) < 20 {
                            go(to: value.location.x < width * 0.3 ? index - 1 : index + 1, count: slideCount)
                        }
                    }
            )
    }

    private func topBar(slideCount: Int) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(0..<slideCount, id: \.self) { i in
                    GeometryReader { bar in
                        Capsule().fill(.white.opacity(0.3))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white)
                                    .frame(width: bar.size.width * (i < index ? 1 : i == index ? min(progress, 1) : 0))
                            }
                    }
                    .frame(height: 3)
                }
            }
            HStack {
                Text("TRAVORY REPLAY")
                    .font(.system(size: 12, weight: .bold).width(.expanded))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(.black.opacity(0.25)))
                }
                .accessibilityLabel("閉じる")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private var outroButtons: some View {
        VStack(spacing: 10) {
            Button { sharing = true } label: {
                Label("カードにして送る", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(.white))
            }
            HStack(spacing: 10) {
                Button { go(to: 0, count: 1) } label: {
                    Label("もう一度見る", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                if showsStatsLink {
                    Button { showingStats = true } label: {
                        Label("詳しい記録を見る", systemImage: "chart.bar")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 13)
            .background(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 写真

    private func plan(_ id: String?) -> TravelPlan? {
        guard let id else { return nil }
        return plans.first { $0.id == id }
    }

    /// 表紙の写真は先に小さくして読んでおく（めくるたびにファイルから読まないように）
    private func loadCovers(_ replay: YearReplay) {
        var loaded: [String: UIImage] = [:]
        for trip in replay.trips {
            if let image = plan(trip.id).flatMap(TravelBookletRenderer.coverImage(for:))?.downscaled(maxPixel: 700) {
                loaded[trip.id] = image
            }
        }
        covers = loaded
    }
}

// MARK: - 1枚ずつ

enum ReplaySlide: Hashable {
    case intro, totals, longest, places, months, map, spend, photos, outro

    /// その年のデータで見せられるものだけ並べる
    static func slides(for replay: YearReplay, coverCount: Int) -> [ReplaySlide] {
        var result: [ReplaySlide] = [.intro, .totals]
        if replay.trips.count >= 2 { result.append(.longest) }
        if !replay.places.isEmpty { result.append(.places) }
        if replay.trips.count >= 2 { result.append(.months) }
        if !replay.summary.prefectures.isEmpty || replay.summary.countries.count > 1 { result.append(.map) }
        if replay.summary.spend > 0 { result.append(.spend) }
        if coverCount >= 2 { result.append(.photos) }
        result.append(.outro)
        return result
    }

    /// 自動で次へ進むまでの秒数。最後の1枚は止まる
    var duration: Double? {
        switch self {
        // 4.3 で、もっと早く次へ進むように縮めた（ご要望から）
        case .intro: return 2.5
        case .longest, .places, .spend: return 4.5
        case .outro: return nil
        default: return 3.5
        }
    }

    var background: some View {
        let colors: [Color]
        switch self {
        case .intro, .outro: colors = [Color(red: 0.04, green: 0.10, blue: 0.25), Color(red: 0.10, green: 0.28, blue: 0.62)]
        case .totals: colors = [Color(red: 0.10, green: 0.35, blue: 1.0), Color(red: 0.04, green: 0.16, blue: 0.55)]
        case .longest: colors = [Color(red: 1.0, green: 0.50, blue: 0.12), Color(red: 0.85, green: 0.22, blue: 0.10)]
        case .places: colors = [Color(red: 0.03, green: 0.62, blue: 0.60), Color(red: 0.02, green: 0.30, blue: 0.38)]
        case .months: colors = [Color(red: 0.38, green: 0.24, blue: 0.86), Color(red: 0.16, green: 0.08, blue: 0.42)]
        case .map: colors = [Color(red: 0.06, green: 0.50, blue: 0.36), Color(red: 0.02, green: 0.22, blue: 0.20)]
        case .spend: colors = [Color(red: 0.90, green: 0.26, blue: 0.42), Color(red: 0.45, green: 0.07, blue: 0.25)]
        case .photos: colors = [Color(red: 0.08, green: 0.08, blue: 0.10), Color(red: 0.0, green: 0.0, blue: 0.0)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct ReplaySlideContent: View {
    let slide: ReplaySlide
    let replay: YearReplay
    let covers: [String: UIImage]
    let reduceMotion: Bool

    @State private var shown = false

    var body: some View {
        content
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .onAppear {
                if reduceMotion { shown = true } else { withAnimation(.spring(duration: 0.8)) { shown = true } }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch slide {
        case .intro: intro
        case .totals: totals
        case .longest:
            ranking(title: String(localized: "長かった旅ランキング"),
                    rows: replay.longestTrips.map { trip in
                        RankRow(id: trip.id, title: trip.title, subtitle: monthText(trip.startDate),
                                value: String(localized: "\(trip.days)日間"), image: covers[trip.id], symbol: "airplane",
                                score: Double(trip.days))
                    })
        case .places:
            ranking(title: String(localized: "よく行った場所ランキング"),
                    rows: replay.places.map { place in
                        RankRow(id: place.id, title: place.name, subtitle: nil,
                                value: String(localized: "\(place.trips)回"), image: nil, symbol: "mappin.and.ellipse",
                                flag: place.flag, shape: place.prefecture?.maskImage, score: Double(place.trips))
                    })
        case .months: months
        case .map: map
        case .spend: spend
        case .photos: photos
        case .outro: outro
        }
    }

    // MARK: 始まり

    private var intro: some View {
        ZStack {
            let images = replay.trips.compactMap { covers[$0.id] }.prefix(5)
            ForEach(Array(images.enumerated()), id: \.offset) { i, image in
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 150, height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .rotationEffect(.degrees(Double(i % 2 == 0 ? -8 : 7) + Double(i) * 2))
                    .offset(x: CGFloat([-90, 95, -60, 80, 0][i]), y: CGFloat([-170, -120, 150, 190, -10][i]) * (shown ? 1 : 0.6))
                    .opacity(shown ? 0.55 : 0)
            }
            VStack(spacing: 10) {
                Text(String(replay.year))
                    .font(.system(size: 120, weight: .heavy).width(.condensed))
                    .scaleEffect(shown ? 1 : 0.6)
                Text("\(String(replay.year))年の旅を、ふり返ろう")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .opacity(shown ? 1 : 0)
            }
            .shadow(color: .black.opacity(0.35), radius: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 数字

    private var totals: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("\(String(replay.year))年、旅に出たのは")
                .font(.title3.weight(.semibold))
                .opacity(0.85)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                CountingText(value: shown ? Double(replay.summary.tripCount) : 0) { "\(Int($0.rounded()))" }
                    .animation(countAnimation, value: shown)
                    .font(.system(size: 150, weight: .heavy).width(.condensed))
                    .monospacedDigit()
                Text("回の旅").font(.title.weight(.bold))
            }
            Text("のべ\(replay.summary.dayCount)日、旅先で過ごしました")
                .font(.title2.weight(.bold))
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 20)
                .animation(animation(delay: 0.9), value: shown)
            if replay.summary.outingCount > 0 {
                Text("おでかけも\(replay.summary.outingCount)回")
                    .font(.headline)
                    .opacity(shown ? 0.85 : 0)
                    .animation(animation(delay: 1.4), value: shown)
            }
            Spacer()
        }
    }

    // MARK: ランキング

    struct RankRow: Identifiable {
        var id: String
        var title: String
        var subtitle: String?
        var value: String
        var image: UIImage?
        var symbol: String
        var flag: String? = nil
        /// 県の形
        var shape: UIImage? = nil
        /// 並べた数（日数・回数・金額）。同じ数なら同じ順位にする
        var score: Double = 0
    }

    private func ranking(title: String, rows: [RankRow]) -> some View {
        let ranks = YearReplay.ranks(of: rows.map(\.score))
        return VStack(alignment: .leading, spacing: 22) {
            Text(title)
                .font(.system(size: 34, weight: .heavy))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
            VStack(spacing: 14) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                    rankRow(row, rank: ranks[i])
                        .opacity(shown ? 1 : 0)
                        .offset(x: shown ? 0 : 60)
                        // 下の順位から1つずつ出し、1位を最後に出す
                        .animation(animation(delay: 0.3 + Double(rows.count - 1 - i) * 0.45), value: shown)
                }
            }
            Spacer()
        }
    }

    private func rankRow(_ row: RankRow, rank: Int) -> some View {
        let top = rank == 1
        return HStack(spacing: 14) {
            Text("\(rank)")
                .font(.system(size: top ? 44 : 30, weight: .heavy).width(.condensed))
                .monospacedDigit()
                .frame(width: 40)
            Group {
                if let image = row.image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let shape = row.shape {
                    Image(uiImage: shape).renderingMode(.template).resizable().aspectRatio(contentMode: .fit)
                        .padding(top ? 10 : 8)
                } else if let flag = row.flag {
                    Text(flag).font(.system(size: top ? 40 : 30))
                } else {
                    Image(systemName: row.symbol).font(.title3.weight(.semibold))
                }
            }
            .frame(width: top ? 68 : 52, height: top ? 68 : 52)
            .background(.white.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(top ? .headline.weight(.heavy) : .subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let subtitle = row.subtitle {
                    Text(subtitle).font(.caption).opacity(0.75)
                }
            }
            Spacer(minLength: 6)
            // 金額や日数は折り返さない（名前のほうを縮める）
            Text(row.value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .padding(top ? 12 : 0)
        .background {
            if top { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.16)) }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: 月

    private var months: some View {
        let most = max(replay.monthTrips.max() ?? 1, 1)
        let symbols = Self.monthSymbols
        return VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("旅に出た月").font(.system(size: 34, weight: .heavy))
            if let busiest = busiestMonthsText {
                Text("いちばん旅に出たのは\(busiest)")
                    .font(.title3.weight(.semibold))
                    .opacity(0.9)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<12, id: \.self) { i in
                    let count = replay.monthTrips[i]
                    VStack(spacing: 6) {
                        if count > 0 {
                            Text("\(count)").font(.caption.weight(.bold)).opacity(shown ? 1 : 0)
                        }
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(.white.opacity(replay.busiestMonths.contains(i + 1) ? 1 : 0.45))
                            .frame(height: shown ? max(6, 220 * CGFloat(count) / CGFloat(most)) : 6)
                        Text(symbols[i]).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .animation(animation(delay: 0.2 + Double(i) * 0.06), value: shown)
                }
            }
            .frame(height: 280, alignment: .bottom)
            .accessibilityHidden(true)
            Spacer()
        }
    }

    /// 「8月」「3月、8月」。同じ数の月は全部あげる。4つ以上並ぶときは棒だけにする
    private var busiestMonthsText: String? {
        let months = replay.busiestMonths
        guard !months.isEmpty, months.count <= 3 else { return nil }
        let formatter = ListFormatter()
        formatter.locale = AppLanguage.locale
        return formatter.string(from: months.map { Self.fullMonthSymbols[$0 - 1] })
    }

    // MARK: 地図

    private var map: some View {
        let s = replay.summary
        return VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            if !s.prefectures.isEmpty {
                Text("行った都道府県").font(.title3.weight(.semibold)).opacity(0.85)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    CountingText(value: shown ? Double(s.prefectures.count) : 0) { "\(Int($0.rounded()))" }
                        .animation(countAnimation, value: shown)
                        .font(.system(size: 110, weight: .heavy).width(.condensed))
                        .monospacedDigit()
                    Text("/ 47").font(.title.weight(.bold)).opacity(0.7)
                }
                VisitedPrefectureMap(visited: s.prefectures, visitedColor: .white, otherColor: .white.opacity(0.14))
                    .frame(maxWidth: .infinity)
                    .frame(height: 300)
                    .scaleEffect(shown ? 1 : 0.85)
                    .opacity(shown ? 1 : 0)
                    .animation(animation(delay: 0.4), value: shown)
                    .accessibilityHidden(true)
            }
            if s.countries.count > 1 {
                Text("国と地域 \(s.countries.count)")
                    .font(s.prefectures.isEmpty ? .system(size: 60, weight: .heavy) : .title2.weight(.bold))
                    .opacity(shown ? 1 : 0)
                    .animation(animation(delay: 0.8), value: shown)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 金額

    private var spend: some View {
        let s = replay.summary
        return VStack(alignment: .leading, spacing: 18) {
            Text("旅に使った金額")
                .font(.title3.weight(.semibold))
                .opacity(0.85)
                .padding(.top, 20)
            CountingText(value: shown ? s.spend : 0) { TravelPlanTextExporter.currency($0.rounded(), code: s.spendCurrency) }
                .animation(countAnimation, value: shown)
                .font(.system(size: 56, weight: .heavy).width(.condensed))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if replay.topSpendTrips.count >= 2 {
                Text("お金をかけた旅").font(.headline).opacity(0.85).padding(.top, 8)
                VStack(spacing: 12) {
                    let rows = Array(replay.topSpendTrips.prefix(3))
                    let ranks = YearReplay.ranks(of: rows.map(\.spend))
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, trip in
                        rankRow(RankRow(id: trip.id, title: trip.title, subtitle: monthText(trip.startDate),
                                        value: TravelPlanTextExporter.currency(trip.spend, code: s.spendCurrency),
                                        image: covers[trip.id], symbol: "yensign"), rank: ranks[i])
                            .opacity(shown ? 1 : 0)
                            .offset(x: shown ? 0 : 60)
                            .animation(animation(delay: 1.0 + Double(rows.count - 1 - i) * 0.4), value: shown)
                    }
                }
            }
            Spacer()
        }
    }

    // MARK: 写真

    private var photos: some View {
        let images = Array(replay.trips.compactMap { covers[$0.id] }.prefix(9))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("旅の写真").font(.system(size: 34, weight: .heavy))
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(images.enumerated()), id: \.offset) { i, image in
                    Color.clear
                        .aspectRatio(3 / 4, contentMode: .fit)
                        .overlay { Image(uiImage: image).resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .scaleEffect(shown ? 1 : 0.5)
                        .opacity(shown ? 1 : 0)
                        .animation(animation(delay: 0.15 + Double(i) * 0.12), value: shown)
                }
            }
            .accessibilityHidden(true)
            Spacer()
        }
    }

    // MARK: 終わり

    private var outro: some View {
        let s = replay.summary
        return VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Text(String(replay.year))
                .font(.system(size: 96, weight: .heavy).width(.condensed))
            Text("YOUR TRAVELS")
                .font(.system(size: 14, weight: .bold).width(.expanded))
                .opacity(0.8)
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 16) {
                GridRow {
                    figure("\(s.tripCount)", String(localized: "旅の回数"))
                    figure("\(s.dayCount)", String(localized: "のべ日数"))
                }
                GridRow {
                    figure("\(s.prefectures.count)", String(localized: "都道府県"))
                    figure("\(max(s.countries.count, s.tripCount > 0 ? 1 : 0))", String(localized: "国と地域"))
                }
            }
            .opacity(shown ? 1 : 0)
            .animation(animation(delay: 0.3), value: shown)
            Text("また来年も、いい旅を。")
                .font(.title3.weight(.bold))
                .opacity(shown ? 1 : 0)
                .animation(animation(delay: 0.8), value: shown)
            Spacer()
        }
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 46, weight: .heavy).width(.condensed)).monospacedDigit()
            Text(label).font(.caption.weight(.semibold)).opacity(0.75)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: 共通

    /// 数え上げ。ばねだと終わりがゆっくり近づき、最後の数だけ遅れて出ていたので、決まった時間で止まる動きにする（4.3）
    private var countAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 1.0)
    }

    private func animation(delay: Double) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.6).delay(delay)
    }

    private func monthText(_ date: Date) -> String {
        let month = Calendar.current.component(.month, from: date)
        return Self.fullMonthSymbols[month - 1]
    }

    /// 棒グラフの下の短い月（「1月」「Jan」「1월」）
    static var monthSymbols: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLanguage.locale
        return calendar.shortStandaloneMonthSymbols
    }

    /// 「8月」「August」「8월」
    static var fullMonthSymbols: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLanguage.locale
        return calendar.standaloneMonthSymbols
    }
}

/// 0 から数え上がる数字。値を変えるとアニメーションのあいだ途中の数も出る
private struct CountingText: View, Animatable {
    var value: Double
    let format: (Double) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(format(value))
            .contentTransition(.identity)
            .animation(nil, value: value)
    }
}
