import SwiftUI

// MARK: - 何日かにまたがる予定の帯（4.4）
//
// 旅行は何日も続くのに、月の表では日ごとの点（タイルでは日ごとの名前）でしか出ておらず、
// 「いつからいつまで旅行か」が月を見ても分からなかった。初日から最終日までを1本の帯でつなぐ。
// 週の時間割の「終日」の段も同じ帯で並べる

/// 帯にする予定1つ
struct CalendarSpan: Identifiable, Equatable {
    let id: String
    let title: String
    let color: Color
    /// 初日と最終日（どちらも、その日のどこかの時刻でよい）
    let start: Date
    let end: Date
    /// 押したときに開く予定（月の表では押さないので nil）
    var item: CalendarTimelineItem? = nil

    static func == (lhs: CalendarSpan, rhs: CalendarSpan) -> Bool {
        lhs.id == rhs.id && lhs.start == rhs.start && lhs.end == rhs.end && lhs.title == rhs.title
    }
}

/// 1つの週（行）に入る帯の切れ端
struct CalendarBandSegment: Identifiable {
    let span: CalendarSpan
    /// 列（0 始まり）
    let startColumn: Int
    let endColumn: Int
    /// 段。重なった帯は下の段へずらす
    var lane: Int
    /// 前の週・前の月から続いている（左の角を丸めない）
    let continuesLeft: Bool
    /// 次の週・次の月へ続く（右の角を丸めない）
    let continuesRight: Bool

    var id: String { "\(span.id)-\(startColumn)" }
}

enum CalendarBandLayout {
    /// 1行分の日付（月の外の日は nil）に入る帯を、重ならないよう段に分けて返す
    static func segments(for spans: [CalendarSpan], days: [Date?], calendar: Calendar) -> [CalendarBandSegment] {
        var result: [CalendarBandSegment] = []
        let sorted = spans.sorted {
            let a = calendar.startOfDay(for: $0.start), b = calendar.startOfDay(for: $1.start)
            if a != b { return a < b }
            // 同じ日に始まるなら長いほうを上に
            if $0.end != $1.end { return $0.end > $1.end }
            return $0.id < $1.id
        }
        for span in sorted {
            let first = calendar.startOfDay(for: span.start)
            let last = calendar.startOfDay(for: span.end)
            let columns = days.indices.filter { index in
                guard let day = days[index] else { return false }
                let start = calendar.startOfDay(for: day)
                return start >= first && start <= last
            }
            guard let startColumn = columns.first, let endColumn = columns.last,
                  let startDay = days[startColumn], let endDay = days[endColumn] else { continue }
            // 空いている一番上の段
            var lane = 0
            while result.contains(where: { $0.lane == lane && $0.startColumn <= endColumn && $0.endColumn >= startColumn }) {
                lane += 1
            }
            result.append(CalendarBandSegment(
                span: span, startColumn: startColumn, endColumn: endColumn, lane: lane,
                continuesLeft: first < calendar.startOfDay(for: startDay),
                continuesRight: last > calendar.startOfDay(for: endDay)
            ))
        }
        return result
    }
}

/// 帯の形。続いている側は角を丸めない
struct CalendarBandShape: Shape {
    let radius: CGFloat
    let roundsLeft: Bool
    let roundsRight: Bool

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: roundsLeft ? radius : 0,
            bottomLeadingRadius: roundsLeft ? radius : 0,
            bottomTrailingRadius: roundsRight ? radius : 0,
            topTrailingRadius: roundsRight ? radius : 0,
            style: .continuous
        ).path(in: rect)
    }
}

/// 月の表の1行に重ねる帯。列の幅は行の幅から決める（7列・列の間は `spacing`）
///
/// - 点の表示：日付の下に、旅行の名前を入れた淡い帯。
///   前は数字の後ろに淡い帯を敷いていたが、選んだ日・今日の丸と重なって見分けにくく、名前も出せなかった
/// - 予定の名前の表示：日付の下に、旅行の名前の入ったはっきりした帯
struct CalendarMonthBandLayer: View {
    let segments: [CalendarBandSegment]
    let spacing: CGFloat
    let style: CalendarDisplayStyle
    var pastCutoff: Date = Calendar.current.startOfDay(for: Date())

    @Environment(\.colorScheme) private var colorScheme

    // 点の表示：帯の高さと位置（マスの上から）。数字の丸 44・点 4 の下
    static let dotsBandTop: CGFloat = 54
    static let dotsBandHeight: CGFloat = 13
    static let dotsLaneStep: CGFloat = 15
    // 予定の名前の表示：帯1段の高さと、日付の下の位置
    static let tileBandTop: CGFloat = 24
    static let tileBandHeight: CGFloat = 15
    static let tileLaneStep: CGFloat = 17

    /// その列にかかる帯の段の数（帯の下に予定の名前を並べるため、かかっている列だけあける）
    static func reservedLanes(_ segments: [CalendarBandSegment], column: Int) -> Int {
        segments.filter { $0.startColumn <= column && column <= $0.endColumn }.map { $0.lane + 1 }.max() ?? 0
    }

    var body: some View {
        GeometryReader { proxy in
            let columnWidth = (proxy.size.width - spacing * 6) / 7
            ForEach(segments) { segment in
                let left = CGFloat(segment.startColumn) * (columnWidth + spacing)
                let right = CGFloat(segment.endColumn) * (columnWidth + spacing) + columnWidth
                let isPast = Calendar.current.startOfDay(for: segment.span.end) < pastCutoff
                switch style {
                case .dots:
                    dotsBand(segment, left: left, right: right)
                        .opacity(isPast ? 0.45 : 1)
                default:
                    // 続いている側は端まで伸ばし、次の行の帯とつながって見えるようにする
                    let x0 = segment.continuesLeft ? left - spacing / 2 : left + 3
                    let x1 = segment.continuesRight ? right + spacing / 2 : right - 3
                    bar(segment)
                        .opacity(isPast ? 0.45 : 1)
                        .frame(width: max(x1 - x0, 8), height: Self.tileBandHeight)
                        .offset(x: x0, y: Self.tileBandTop + CGFloat(segment.lane) * Self.tileLaneStep)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 点の表示の帯。日付の下に、旅行の名前を入れた淡い帯を引く
    private func dotsBand(_ segment: CalendarBandSegment, left: CGFloat, right: CGFloat) -> some View {
        let color = segment.span.color
        let x0 = segment.continuesLeft ? left - spacing / 2 : left + 2
        let x1 = segment.continuesRight ? right + spacing / 2 : right - 2
        let shape = CalendarBandShape(radius: Self.dotsBandHeight / 2,
                                      roundsLeft: !segment.continuesLeft, roundsRight: !segment.continuesRight)
        return shape.fill(color.opacity(colorScheme == .dark ? 0.32 : 0.18))
            .overlay(alignment: .leading) {
                HStack(spacing: 3) {
                    if !segment.continuesLeft {
                        Image(systemName: "airplane").font(.system(size: 7, weight: .bold))
                    }
                    Text(segment.span.title).font(.system(size: 9, weight: .bold)).lineLimit(1).fixedSize()
                }
                .foregroundColor(ThemePreset.readableTint(color, on: colorScheme == .dark ? .black : .white))
                .padding(.horizontal, 5)
            }
            .clipShape(shape)
            .frame(width: max(x1 - x0, 8), height: Self.dotsBandHeight)
            .offset(x: x0, y: Self.dotsBandTop + CGFloat(segment.lane) * Self.dotsLaneStep)
    }

    /// 予定の名前の表示の帯。始まりの日には飛行機の印と名前を出す（行が変われば、その行の始まりにも名前）
    private func bar(_ segment: CalendarBandSegment) -> some View {
        let color = segment.span.color
        let shape = CalendarBandShape(radius: 4, roundsLeft: !segment.continuesLeft, roundsRight: !segment.continuesRight)
        return shape
            .fill(LinearGradient(colors: [color, color.opacity(0.82)], startPoint: .leading, endPoint: .trailing))
            .overlay(alignment: .leading) {
                HStack(spacing: 3) {
                    if !segment.continuesLeft {
                        Image(systemName: "airplane")
                            .font(.system(size: 7, weight: .bold))
                    }
                    Text(segment.span.title)
                        .font(.system(size: 9, weight: .bold))
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundColor(ThemePreset.readableText(on: color))
                .padding(.horizontal, 5)
            }
            .clipShape(shape)
    }
}

// MARK: - 祝日・日曜の色

enum CalendarHolidayStyle {
    /// 祝日と日曜の数字の色。暗い画面では明るめにして読めるようにする
    static func color(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(red: 1.0, green: 0.45, blue: 0.45) : Color(red: 0.84, green: 0.18, blue: 0.2)
    }
}
