import SwiftUI
import UIKit

// MARK: - 表紙の写真を敷いたウィジェット（4.2）
//
// 中・大サイズのウィジェットで、旅行の表紙の写真を全面に敷き、上に白い文字を重ねる。
// アプリとウィジェットの両方に入れている（アプリ側のテストで描いて見た目を確かめるため）

/// ウィジェットの色。アプリの標準テーマと同じ青とオレンジ
enum WidgetPhotoPalette {
    static let blue = Color(red: 0.13, green: 0.40, blue: 0.88)
    static let teal = Color(red: 0.10, green: 0.62, blue: 0.80)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.22)
}

enum WidgetCover {
    /// アプリが縮めて共有領域に置いた表紙。旅行が無い・表紙が無いときは nil
    static func image(for snapshot: WidgetSnapshot) -> UIImage? {
        guard snapshot.travelTitle != nil, snapshot.travelCoverVersion != nil,
              let url = WidgetDataStore.coverURL, let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}

/// 全面に敷く背景。写真は枠いっぱいに切り抜き（はみ出した分で中身が押し出されないよう、
/// 大きさを決めた透明の面に重ねてから切る）、下に向けて暗くして文字を読みやすくする
struct WidgetCoverBackground: View {
    let image: UIImage?
    /// 横に並べる中サイズは左を、縦に積む大サイズは下を暗くする
    var darkensLeading = false

    var body: some View {
        ZStack {
            if let image {
                Color.clear
                    .overlay(
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    )
                    .clipped()
            } else {
                LinearGradient(colors: [WidgetPhotoPalette.blue, WidgetPhotoPalette.teal],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }

            if darkensLeading {
                LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.38)],
                               startPoint: .leading, endPoint: .trailing)
            } else {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.28), location: 0),
                    .init(color: .black.opacity(0.05), location: 0.3),
                    .init(color: .black.opacity(0.55), location: 0.6),
                    .init(color: .black.opacity(0.8), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

// MARK: - 部品

/// 「12 日後」「旅行中」
private struct CountdownBadge: View {
    let snapshot: WidgetSnapshot
    let referenceDate: Date
    var large = true

    var body: some View {
        if snapshot.isTravelOngoing(asOf: referenceDate) {
            Label("旅行中", systemImage: "airplane")
                .font(.caption.weight(.heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(WidgetPhotoPalette.orange, in: Capsule())
        } else if let days = snapshot.daysUntilTravel(asOf: referenceDate) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(days)")
                    .font(.system(size: large ? 46 : 38, weight: .heavy, design: .rounded))
                    .foregroundStyle(WidgetPhotoPalette.orange)
                    .minimumScaleFactor(0.6)
                Text("日後")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
        }
    }
}

/// 旅行名と行き先
private struct TripTitle: View {
    let snapshot: WidgetSnapshot
    var large = true

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(snapshot.travelTitle ?? "")
                .font(.system(large ? .title2 : .headline, design: .rounded).weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(large ? 2 : 2)
                .minimumScaleFactor(0.7)
            if let destination = snapshot.travelDestination, !destination.isEmpty {
                Label(destination, systemImage: "mappin.and.ellipse")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
        }
    }
}

/// 予定の1行。左に日付と時刻、右に名前と場所
struct WidgetPhotoRow: View {
    let item: WidgetSnapshot.Item
    var showsDate: Bool
    var referenceDate: Date
    var showsSubtitle = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                if showsDate, let day = Self.dayLabel(item.date, asOf: referenceDate) {
                    Text(day)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(WidgetPhotoPalette.orange)
                }
                Text(item.timeText ?? (showsDate ? "" : String(localized: "終日")))
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(width: 40, alignment: .leading)
            .lineLimit(1)
            .minimumScaleFactor(0.7)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if showsSubtitle, let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 「今日」「明日」「12/24」
    static func dayLabel(_ date: Date?, asOf now: Date) -> String? {
        guard let date else { return nil }
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "今日") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "明日")
        }
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M/d", template: "Md")
        return formatter.string(from: date)
    }
}

/// 中サイズ用の1行。日付・時刻・名前を1行に詰めて、件数を多く見せる
struct WidgetPhotoCompactRow: View {
    let item: WidgetSnapshot.Item
    var showsDate: Bool
    var referenceDate: Date

    /// 日付の欄でいちばん幅をとる日付（12月28日）を、その言語の書き方にしたもの
    private static var widestDate: String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = AppLanguage.dateFormat("M/d", template: "Md")
        return formatter.string(from: DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 28).date ?? Date())
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if showsDate, let day = WidgetPhotoRow.dayLabel(item.date, asOf: referenceDate) {
                // 日付の幅をそろえて、時刻と名前の頭を縦に並べる。幅は、いちばん長くなる「明日」か「12/28」に合わせる
                // （決まった幅 32 では、英語の「Tomorrow」が「Tom…」と切れていた。4.2）
                ZStack(alignment: .leading) {
                    Text(String(localized: "明日")).hidden()
                    Text(Self.widestDate).hidden()
                    Text(day).foregroundStyle(WidgetPhotoPalette.orange)
                }
                .font(.caption2.weight(.heavy))
                .lineLimit(1)
                .fixedSize()
            }
            // 時刻の無い予定も、名前の頭がそろうように同じ幅をあける
            Text(item.timeText ?? "")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 34, alignment: .leading)
            Text(item.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - 大サイズ

/// 上に「あと何日」、まん中に旅行名、下に予定を3件
struct WidgetPhotoLarge: View {
    let snapshot: WidgetSnapshot
    let referenceDate: Date

    private var isOngoing: Bool { snapshot.isTravelOngoing(asOf: referenceDate) }
    private var items: [WidgetSnapshot.Item] {
        isOngoing ? snapshot.travelScheduleItems : snapshot.upcomingPlans
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                CountdownBadge(snapshot: snapshot, referenceDate: referenceDate)
                Spacer()
                Text("Travory")
                    .font(.system(.caption2, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white.opacity(0.85))
            }

            Spacer(minLength: 6)

            TripTitle(snapshot: snapshot)

            Rectangle()
                .fill(.white.opacity(0.3))
                .frame(height: 1)
                .padding(.vertical, 10)

            Text(isOngoing ? String(localized: "ここからの予定") : String(localized: "これからの予定"))
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.bottom, 6)

            if items.isEmpty {
                Text("予定はありません")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items.prefix(3)) { item in
                        WidgetPhotoRow(item: item, showsDate: !isOngoing, referenceDate: referenceDate)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 中サイズ

/// 左に「あと何日」と旅行名、右に予定を4件（1件1行）
struct WidgetPhotoMedium: View {
    let snapshot: WidgetSnapshot
    let referenceDate: Date

    private var isOngoing: Bool { snapshot.isTravelOngoing(asOf: referenceDate) }
    private var items: [WidgetSnapshot.Item] {
        isOngoing ? snapshot.travelScheduleItems : snapshot.upcomingPlans
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                CountdownBadge(snapshot: snapshot, referenceDate: referenceDate, large: false)
                Spacer(minLength: 4)
                TripTitle(snapshot: snapshot, large: false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 6) {
                Text(isOngoing ? String(localized: "ここからの予定") : String(localized: "これからの予定"))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.75))
                if items.isEmpty {
                    Text("予定はありません")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    ForEach(items.prefix(4)) { item in
                        WidgetPhotoCompactRow(item: item, showsDate: !isOngoing, referenceDate: referenceDate)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// MARK: - 小サイズ

/// 上に「あと何日」、下に旅行名。旅行中は、次の予定を大きく
struct WidgetPhotoSmall: View {
    let snapshot: WidgetSnapshot
    let referenceDate: Date

    private var isOngoing: Bool { snapshot.isTravelOngoing(asOf: referenceDate) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CountdownBadge(snapshot: snapshot, referenceDate: referenceDate, large: false)
            Spacer(minLength: 4)

            if isOngoing, let next = snapshot.travelScheduleItems.first {
                // 旅行中は、旅行名より次の予定を大きく
                if let time = next.timeText {
                    Text(time)
                        .font(.caption.weight(.heavy).monospacedDigit())
                        .foregroundStyle(WidgetPhotoPalette.orange)
                }
                Text(next.title)
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(snapshot.travelTitle ?? "")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .padding(.top, 2)
            } else {
                Text(snapshot.travelTitle ?? "")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let destination = snapshot.travelDestination, !destination.isEmpty {
                    Label(destination, systemImage: "mappin.and.ellipse")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
