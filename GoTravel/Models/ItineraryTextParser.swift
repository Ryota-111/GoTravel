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
    /// 「場所：首里城公園」と書いてあれば、その場所の名前（4.0。取り込むときに地図で探して座標も入れる）
    var location: String?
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

        for raw in normalized(codeBlockBody(of: text) ?? text).components(separatedBy: .newlines) {
            let line = stripDecorations(raw)
            // 空いた行のあとは、前の予定のメモにしない（説明は予定のすぐ下に続けて書かれる。
            // 空けたあとに続くのは、まとめや、AI のアプリの地図・ボタンの文字など）
            if line.isEmpty { noteLines = maxNoteLines; continue }
            guard !isCopyLeftover(line) else { continue }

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
            // 予定の下の「場所：首里城公園」は、直前の予定の場所にする
            if var day = current, var last = day.items.last, last.location == nil, noteLines < maxNoteLines,
               let place = placeName(in: line) {
                last.location = place
                day.items[day.items.count - 1] = last
                current = day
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

    /// 「```」で囲まれた部分（AI にコードブロックでまとめてもらったとき）。日の見出しか予定が入っていれば、その中だけを読む。
    /// 囲みの外の会話の文や、アプリの画面の文字（「Canvas」「4.1」など）を読まないため。
    /// 旅程の囲みがいくつもあるとき（会話をまとめてコピーしたときなど）は、いちばん新しい最後のものを読む
    static func codeBlockBody(of text: String) -> String? {
        let parts = text.components(separatedBy: "```")
        guard parts.count >= 3 else { return nil }
        // 奇数番目が囲みの中。最初の行（```text の text）は言語の名前なので外す
        let blocks = stride(from: 1, to: parts.count - 1, by: 2).map { index -> String in
            let block = parts[index]
            guard let newline = block.firstIndex(of: "\n") else { return block }
            let first = block[..<newline].trimmingCharacters(in: .whitespaces)
            return first.contains(" ") || first.count > 12 ? block : String(block[block.index(after: newline)...])
        }
        return blocks.last { block in
            normalized(block).components(separatedBy: .newlines).map(stripDecorations)
                .contains { dayHeader($0) != nil || item($0) != nil }
        }
    }

    /// AI のアプリからコピーしたときに混ざる、画面の文字（「Canvas」「4.1」「GPT-4o」「コピーする」など）。予定のメモにしない
    static func isCopyLeftover(_ line: String) -> Bool {
        let lower = line.lowercased()
        if ["canvas", "copy", "copy code", "edit", "share", "コピーする", "コピー", "編集", "共有", "コード"].contains(lower) { return true }
        // 数字と点だけ（「4.1」「4.3」）、モデルの名前（「GPT-4o」「o3」「Claude Sonnet 4.5」など）
        if lower.hasPrefix("use "), lower.contains("map") { return true }  // 「Use two fingers to move the map」
        // 地図の場所の札「Tsukiji Outer Market4.1•Wholesale market」（評価の数字と「•」）
        if line.range(of: #"\d\.\d\s*[•·]"#, options: .regularExpression) != nil { return true }
        let patterns = [#"^[\d.\s]+$"#, #"^(chat)?gpt[\w.\-\s]*$"#, #"^o\d[\w.\-]*$"#, #"^claude[\w.\-\s]*$"#, #"^gemini[\w.\-\s]*$"#]
        return patterns.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    /// 貼った文章の、行の終わりの「\」を外す（入力欄に見せる文章もきれいにするため）
    static func cleanedPaste(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line -> String in
            var s = line
            while s.trimmingCharacters(in: .whitespaces).hasSuffix("\\") {
                s = String(s.trimmingCharacters(in: .whitespaces).dropLast())
                    .replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
            }
            return s
        }.joined(separator: "\n")
    }

    /// 行の頭と終わりの飾り（箇条書きの印・太字・見出しの #・行末の改行の印「\」）を外す
    static func stripDecorations(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        // Markdown の改行の印。ChatGPT などからコピーすると行の終わりに「\」が残る
        while s.hasSuffix("\\") { s = String(s.dropLast()).trimmingCharacters(in: .whitespaces) }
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
        if let n = firstInt(#"(?i)day\s*(\d{1,2})"#, in: line) ?? firstInt(#"(\d{1,2})\s*日目"#, in: line)
            ?? firstInt(#"(\d{1,2})\s*일\s*차"#, in: line) {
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
        // 「首里城|場所:首里城公園|説明」の「場所:」の区切りを先に抜き出す（「:」で名前とメモに分けないように）
        var location: String?
        let segments = rest.components(separatedBy: "|")
        if segments.count > 1, let index = segments.indices.dropFirst().first(where: { placeName(in: segments[$0]) != nil }) {
            location = placeName(in: segments[index])
            rest = segments.enumerated().filter { $0.offset != index }.map(\.element)
                .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "|")
        }
        guard !rest.isEmpty else { return nil }
        var notes: String?
        // 「｜」で区切ってあれば、最初を名前、残りをメモにする。メモに「8:30〜18:00」のような営業時間が入っても、
        // そこの「:」で名前を切らないように、先に分ける（4.2、営業時間・入場料も書いてもらうようにしたので）
        if let bar = rest.firstIndex(where: { "|｜".contains($0) }), rest.distance(from: rest.startIndex, to: bar) >= 2 {
            let tail = String(rest[rest.index(after: bar)...]).trimmingCharacters(in: .whitespaces)
            notes = tail.isEmpty ? nil : tail
            rest = String(rest[..<bar]).trimmingCharacters(in: .whitespaces)
        }
        // 「首里城見学：琉球王国の…」「首里城 - 琉球王国の…」は、前を名前、後ろをメモに
        for separator in [":", " - ", " – ", "｜", "|", "（", "("] {
            if let r = rest.range(of: separator), rest.distance(from: rest.startIndex, to: r.lowerBound) >= 2 {
                let head = String(rest[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                var tail = String(rest[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if separator == "（" || separator == "(" {
                    tail = tail.trimmingCharacters(in: CharacterSet(charactersIn: "）)"))
                }
                rest = head
                notes = [tail.isEmpty ? nil : tail, notes].compactMap { $0 }.joined(separator: "\n")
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
                                  title: rest, notes: notes, location: location)
    }

    /// 「場所:首里城公園」「場所 : 首里城公園」の場所の名前。違う書き方なら nil。
    /// 英語のお願いの文（4.1）で頼んだ「Place: Shuri Castle Park」「Location: …」も読む
    static func placeName(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        // 韓国語のお願いの文（4.2）で頼んだ「장소: …」も読む
        guard let word = ["場所", "Place", "Location", "장소"].first(where: {
            trimmed.range(of: $0, options: [.anchored, .caseInsensitive]) != nil
        }) else { return nil }
        let after = trimmed.dropFirst(word.count).trimmingCharacters(in: .whitespaces)
        guard after.hasPrefix(":") else { return nil }
        let name = after.dropFirst().trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : String(name.prefix(maxTitleLength))
    }
}
