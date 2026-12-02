import Foundation

/// 旅程の文章から読み取った1日分（4.0）
struct ItineraryDraftDay: Equatable, Identifiable {
    var id = UUID().uuidString
    /// 「1日目」「Day 1」と書いてあれば、その番号
    var dayNumber: Int?
    /// 「12/1」「12月1日」と書いてあれば、その月と日
    var month: Int?
    var day: Int?
    var items: [ItineraryDraftItem] = []
}

/// 旅程の文章から読み取った予定1つ（4.0）
struct ItineraryDraftItem: Equatable, Identifiable {
    var id = UUID().uuidString
    var hour: Int
    var minute: Int
    var endHour: Int?
    var endMinute: Int?
    var title: String
    var notes: String?
}

/// ChatGPT などで作った旅程の文章を、決まった形で読む（4.0、ご要望から）。
///
/// 「ChatGPT で組んだ予定を反映できるようにしてほしい」とご要望をいただいた。
/// AI のサービスとつなぐと旅行の予定を外に送ることになるので、文章を貼ってもらい、端末の中で読む。
///
/// 読める書き方：
/// - 日の見出し：「1日目」「Day 1」「【2日目】」「12/1（月）」「12月1日」（時刻の無い行）
/// - 予定：行の頭に時刻がある行。「9:00 首里城」「10:30〜12:00 美ら海水族館」「9時半 朝ごはん」「14時 チェックイン」
/// - 予定の下の時刻の無い行は、その予定のメモにする（説明や移動のしかた）
/// - 「- 」「・」「**」「###」などの飾りは外して読む
///
/// 文中に時刻がある行（「首里城（10:00〜）」など）や、時刻の無い予定は読まない（説明文を予定にしないため）
enum ItineraryTextParser {

    static let maxTitleLength = 40
    static let maxNoteLines = 3

    static func parse(_ text: String) -> [ItineraryDraftDay] {
        var days: [ItineraryDraftDay] = []
        var current: ItineraryDraftDay?
        var noteLines = 0

        func flush() {
            if let current, !current.items.isEmpty { days.append(current) }
        }

        for raw in normalized(text).components(separatedBy: .newlines) {
            let line = stripDecorations(raw)
            guard !line.isEmpty else { continue }

            if let header = dayHeader(line) {
                flush()
                current = header
                noteLines = 0
                continue
            }
            if let item = item(line) {
                if current == nil { current = ItineraryDraftDay() }
                current?.items.append(item)
                noteLines = 0
                continue
            }
            // 予定の下の説明。直前の予定のメモにする（長くなりすぎないよう3行まで）
            if var day = current, var last = day.items.last, noteLines < maxNoteLines, !looksLikeHeading(line) {
                last.notes = [last.notes, line].compactMap { $0 }.joined(separator: "\n")
                day.items[day.items.count - 1] = last
                current = day
                noteLines += 1
            }
        }
        flush()
        return days
    }

    /// 全角の数字・記号を半角に、いろいろな波ダッシュをそろえる
    static func normalized(_ text: String) -> String {
        // 全角の英数字・記号（！〜～の範囲）だけを半角にする。カタカナは変えない
        var scalars = String.UnicodeScalarView()
        for u in text.unicodeScalars {
            if (0xFF01...0xFF5E).contains(u.value), let half = Unicode.Scalar(u.value - 0xFEE0) {
                scalars.append(half)
            } else if u.value == 0x3000 {
                scalars.append(" ")
            } else {
                scalars.append(u)
            }
        }
        var s = String(scalars)
        for dash in ["〜", "～", "~", "–", "—", "―", "−"] { s = s.replacingOccurrences(of: dash, with: "〜") }
        s = s.replacingOccurrences(of: "：", with: ":")
        return s
    }

    /// 行の頭と終わりの飾り（箇条書きの印・太字・見出しの #）を外す
    static func stripDecorations(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        s = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        let leading = try! NSRegularExpression(pattern: #"^(?:#{1,6}\s*|[-*+・•●○◆◇■□▶▷►→]\s*|\d{1,2}[.)]\s+|[①-⑳]\s*)+"#)
        s = leading.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        return s.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - 日の見出し

    private static let timeAnywhere = try! NSRegularExpression(pattern: #"\d{1,2}\s*(?::\d{2}|時)"#)

    static func dayHeader(_ line: String) -> ItineraryDraftDay? {
        let range = NSRange(line.startIndex..., in: line)
        // 時刻の入った行は見出しにしない（「1日目 9:00 出発」は予定として読む）
        if timeAnywhere.firstMatch(in: line, range: range) != nil { return nil }
        guard line.count <= 40 else { return nil }

        var header = ItineraryDraftDay()
        var found = false
        if let n = firstInt(#"(?i)day\s*(\d{1,2})"#, in: line) ?? firstInt(#"(\d{1,2})\s*日目"#, in: line) {
            header.dayNumber = n
            found = true
        }
        if let (m, d) = monthDay(in: line) {
            header.month = m
            header.day = d
            found = true
        }
        return found ? header : nil
    }

    private static func monthDay(in line: String) -> (Int, Int)? {
        for pattern in [#"(\d{1,2})\s*月\s*(\d{1,2})\s*日"#, #"(?<![\d/])(\d{1,2})/(\d{1,2})(?![\d/])"#] {
            let regex = try! NSRegularExpression(pattern: pattern)
            if let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let month = Int(line[Range(m.range(at: 1), in: line)!]),
               let day = Int(line[Range(m.range(at: 2), in: line)!]),
               (1...12).contains(month), (1...31).contains(day) {
                return (month, day)
            }
        }
        return nil
    }

    private static func firstInt(_ pattern: String, in line: String) -> Int? {
        let regex = try! NSRegularExpression(pattern: pattern)
        guard let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let r = Range(m.range(at: 1), in: line) else { return nil }
        return Int(line[r])
    }

    /// 「午前」「Morning」のような、時刻の無い小見出し（メモに入れない）
    private static func looksLikeHeading(_ line: String) -> Bool {
        let words = ["午前", "午後", "朝", "昼", "夜", "夕方", "Morning", "Afternoon", "Evening", "Night"]
        let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "【】[]()（）:"))
        return words.contains(trimmed)
    }

    // MARK: - 予定の行

    /// 行の頭の時刻（と、あれば終わりの時刻）と、そのあとの名前
    private static let itemRegex = try! NSRegularExpression(pattern:
        #"^(午前|午後|AM|PM|am|pm)?\s*(\d{1,2})\s*(?::(\d{2})|時\s*(半|(\d{1,2})\s*分)?)"# +
        #"(?:\s*(?:〜|-)\s*(午前|午後)?\s*(\d{1,2})\s*(?::(\d{2})|時\s*(半|(\d{1,2})\s*分)?))?"# +
        #"\s*(?:頃|ごろ)?\s*(?:〜)?[\s:|｜/、。\-]*(.*)$"#)

    static func item(_ line: String) -> ItineraryDraftItem? {
        let ns = line as NSString
        guard let m = itemRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func group(_ i: Int) -> String? {
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
        guard var hour = group(2).flatMap(Int.init) else { return nil }
        var minute = group(3).flatMap(Int.init) ?? (group(4) == "半" ? 30 : group(5).flatMap(Int.init) ?? 0)
        if let meridiem = group(1)?.lowercased(), (meridiem == "午後" || meridiem == "pm"), hour < 12 { hour += 12 }
        guard (0...29).contains(hour), (0...59).contains(minute) else { return nil }
        if hour >= 24 { hour -= 24 }  // 「25:00」は翌日の1時。日はまたがず、その日の1:00として入れる
        minute = min(minute, 59)

        var endHour = group(7).flatMap(Int.init)
        var endMinute: Int?
        if endHour != nil {
            endMinute = group(8).flatMap(Int.init) ?? (group(9) == "半" ? 30 : group(10).flatMap(Int.init) ?? 0)
            if group(6) == "午後", let h = endHour, h < 12 { endHour = h + 12 }
            if let h = endHour, !(0...29).contains(h) { endHour = nil; endMinute = nil }
            if let h = endHour, h >= 24 { endHour = h - 24 }
        }

        var rest = (group(11) ?? "").trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        var notes: String?
        // 「首里城見学：琉球王国の…」「首里城 - 琉球王国の…」は、前を名前、後ろをメモに
        for separator in [":", " - ", " – ", "｜", "|", "（", "("] {
            if let r = rest.range(of: separator), rest.distance(from: rest.startIndex, to: r.lowerBound) >= 2 {
                let head = String(rest[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                var tail = String(rest[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if separator == "（" || separator == "(" {
                    tail = tail.trimmingCharacters(in: CharacterSet(charactersIn: "）)"))
                }
                rest = head
                notes = tail.isEmpty ? nil : tail
                break
            }
        }
        if rest.count > maxTitleLength {
            // 長い名前は、最初の「、」「。」までを名前にして、残りをメモに
            if let cut = rest.firstIndex(where: { "、。,".contains($0) }), rest.distance(from: rest.startIndex, to: cut) >= 2 {
                let tail = String(rest[rest.index(after: cut)...]).trimmingCharacters(in: .whitespaces)
                notes = [tail, notes].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
                rest = String(rest[..<cut])
            }
            rest = String(rest.prefix(maxTitleLength))
        }
        return ItineraryDraftItem(hour: hour, minute: minute, endHour: endHour, endMinute: endMinute,
                                  title: rest, notes: notes)
    }
}
