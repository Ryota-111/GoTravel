import SwiftUI

/// 「◯年の旅をふり返る」の入口のカード（4.3）。思い出タブの年末の入口と「記録」の画面で同じものを使う。
///
/// リプレイのはじめの1枚と同じ紺の色にし、大きな年の数字と、その年の旅の表紙の写真を傾けて重ねて出す。
/// 写真が無い旅だけなら、飛行機の印を出す
struct YearReplayCard: View {
    let year: Int
    let plans: [TravelPlan]
    var onDismiss: (() -> Void)? = nil
    let onOpen: () -> Void

    @State private var covers: [UIImage] = []

    private static let navy = Color(red: 0.04, green: 0.10, blue: 0.25)
    private static let blue = Color(red: 0.10, green: 0.28, blue: 0.62)
    private static let orange = Color(red: 1.0, green: 0.55, blue: 0.20)

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("TRAVORY REPLAY")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(2)
                        .foregroundColor(.white.opacity(0.7))
                    Text(verbatim: String(year))
                        .font(.system(size: 54, weight: .heavy).width(.condensed))
                        .monospacedDigit()
                        .foregroundStyle(LinearGradient(colors: [.white, Color(red: 1.0, green: 0.86, blue: 0.70)],
                                                        startPoint: .top, endPoint: .bottom))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("旅の回数や行った場所を、ランキングでふり返ります")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                        Text("リプレイを見る").font(.footnote.weight(.bold))
                    }
                    .foregroundColor(Self.navy)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.white))
                    .padding(.top, 6)
                }
                Spacer(minLength: 0)
                photoStack
                    .frame(width: 128, height: 150)
            }
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: Self.navy.opacity(0.25), radius: 12, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(String(year))年の旅をふり返る"))
        .accessibilityHint(Text("旅の回数や行った場所を、ランキングでふり返ります"))
        .accessibilityAddTraits(.isButton)
        .overlay(alignment: .topTrailing) {
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.black.opacity(0.25)))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("閉じる")
            }
        }
        // 旅行を読み終わる前に開いても、読み終わったら写真を出す
        .task(id: coverKey) { loadCovers() }
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Self.navy, Self.blue], startPoint: .topLeading, endPoint: .bottomTrailing)
            // 右下にオレンジの光、左上に小さな青い光
            RadialGradient(colors: [Self.orange.opacity(0.75), Self.orange.opacity(0.0)], center: .bottomTrailing,
                           startRadius: 0, endRadius: 200)
                .blendMode(.screen)
            RadialGradient(colors: [Color(red: 0.35, green: 0.60, blue: 1.0).opacity(0.45), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 170)
                .blendMode(.screen)
            // 細い円の線（旅の軌跡のような飾り）
            Circle()
                .stroke(.white.opacity(0.08), lineWidth: 1)
                .frame(width: 260, height: 260)
                .offset(x: 120, y: -60)
            Circle()
                .stroke(.white.opacity(0.06), lineWidth: 1)
                .frame(width: 180, height: 180)
                .offset(x: 150, y: 40)
        }
    }

    @ViewBuilder
    private var photoStack: some View {
        if covers.isEmpty {
            ZStack {
                Circle().fill(.white.opacity(0.10)).frame(width: 96, height: 96)
                Circle().fill(.white.opacity(0.12)).frame(width: 64, height: 64)
                Image(systemName: "airplane")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundColor(.white)
                    .rotationEffect(.degrees(-20))
            }
            .accessibilityHidden(true)
        } else {
            let layout: [(angle: Double, x: CGFloat, y: CGFloat)] = [(-10, -22, 8), (8, 22, -4), (-2, 0, -14)]
            ZStack {
                ForEach(Array(covers.prefix(3).enumerated()), id: \.offset) { i, image in
                    let spot = covers.count == 1 ? (angle: 6.0, x: CGFloat(0), y: CGFloat(0)) : layout[i]
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 78, height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white))
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                        .rotationEffect(.degrees(spot.angle))
                        .offset(x: spot.x, y: spot.y)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var yearTrips: [TravelPlan] {
        let calendar = Calendar.current
        return TripStats.finishedTrips(plans, now: Date(), calendar: calendar)
            .filter { calendar.component(.year, from: $0.startDate) == year }
    }

    private var coverKey: String {
        "\(year)|" + yearTrips.map { "\($0.id ?? "")\($0.localImageFileName ?? "")" }.joined(separator: ",")
    }

    /// その年に出発して終わった旅のうち、表紙の写真があるものを長い旅から3つまで
    private func loadCovers() {
        let trips = yearTrips
            .sorted { $0.endDate.timeIntervalSince($0.startDate) > $1.endDate.timeIntervalSince($1.startDate) }
        var images: [UIImage] = []
        for trip in trips {
            if let image = TravelBookletRenderer.coverImage(for: trip)?.downscaled(maxPixel: 300) {
                images.append(image)
                if images.count == 3 { break }
            }
        }
        covers = images
    }
}
