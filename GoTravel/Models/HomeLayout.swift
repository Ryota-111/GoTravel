import Foundation

/// ホームに並べる欄（4.5、ご要望から）
enum HomeSection: String, CaseIterable, Identifiable {
    case travel
    case events
    case plans

    var id: String { rawValue }

    var title: String {
        switch self {
        case .travel: return String(localized: "旅行計画")
        case .events: return String(localized: "行きたいイベント")
        case .plans: return String(localized: "予定計画")
        }
    }

    var detail: String {
        switch self {
        case .travel: return String(localized: "旅行の日程・費用・持ち物")
        case .events: return String(localized: "日にちは決めていないけれど、行けたら行きたいもの")
        case .plans: return String(localized: "普段の予定・おでかけ・記念日")
        }
    }

    var icon: String {
        switch self {
        case .travel: return "airplane"
        case .events: return "ticket"
        case .plans: return "calendar"
        }
    }
}

/// ホームの欄の順番と、出す・隠す（4.5）。
/// はじめは今までと同じ見た目（旅行計画 → 予定計画）で、「行きたいイベント」は隠しておく。
/// 使わない人の画面を変えないため。`@AppStorage` にそのまま入れられるよう、1つの文字列で持つ
struct HomeLayout: RawRepresentable, Equatable {
    static let storageKey = "homeLayout"

    private(set) var order: [HomeSection]
    private(set) var hidden: Set<HomeSection>

    init() {
        order = [.travel, .events, .plans]
        hidden = [.events]
    }

    /// 「travel,-events,plans」。頭に「-」が付いたものは隠している
    init(rawValue: String) {
        self.init()
        var read: [HomeSection] = []
        var readHidden: Set<HomeSection> = []
        for part in rawValue.split(separator: ",") {
            let isHidden = part.hasPrefix("-")
            guard let section = HomeSection(rawValue: String(isHidden ? part.dropFirst() : part)), !read.contains(section) else { continue }
            read.append(section)
            if isHidden { readHidden.insert(section) }
        }
        guard !read.isEmpty else { return }
        // あとの版で欄が増えたら、はじめの並びの設定で後ろに足す
        let added = order.filter { !read.contains($0) }
        let defaultHidden = hidden
        order = read + added
        hidden = readHidden.union(added.filter(defaultHidden.contains))
        if visible.isEmpty { hidden.remove(order[0]) }
    }

    var rawValue: String {
        order.map { (hidden.contains($0) ? "-" : "") + $0.rawValue }.joined(separator: ",")
    }

    var visible: [HomeSection] { order.filter { !hidden.contains($0) } }

    func isVisible(_ section: HomeSection) -> Bool { !hidden.contains(section) }

    /// 隠せるか。最後の1つは隠せない（ホームが空になるため）
    func canHide(_ section: HomeSection) -> Bool { visible != [section] }

    mutating func setVisible(_ isVisible: Bool, _ section: HomeSection) {
        if isVisible {
            hidden.remove(section)
        } else if canHide(section) {
            hidden.insert(section)
        }
    }

    /// 1つ上（-1）・1つ下（+1）へ動かす
    mutating func move(_ section: HomeSection, by offset: Int) {
        guard let index = order.firstIndex(of: section), order.indices.contains(index + offset) else { return }
        order.swapAt(index, index + offset)
    }
}
