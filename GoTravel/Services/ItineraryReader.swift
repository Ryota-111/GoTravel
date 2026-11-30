import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 旅程の文章を読む入口（4.0）。
///
/// 1. 決まった形の読み取り（`ItineraryTextParser`）で読む
/// 2. 1件も読めなかったときだけ、端末の中の AI（Apple の Foundation Models）が使えれば AI で読む。
///    AI の答えは本文と照らし合わせ、**本文に書かれている時刻と名前だけ**を使う（書かれていない予定を作らないため）
///
/// どちらも端末の中だけで動き、文章はどこにも送らない
enum ItineraryReader {

    static func read(_ text: String) async -> [ItineraryDraftDay] {
        let days = ItineraryTextParser.parse(text)
        if !days.isEmpty { return days }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), ItineraryAIReader.isAvailable {
            return await ItineraryAIReader.read(text)
        }
        #endif
        return []
    }
}

#if canImport(FoundationModels)

@available(iOS 26.0, *)
enum ItineraryAIReader {

    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// 一度に渡す文字の上限（モデルが一度に読める量に、指示と答えの分の余裕を残す）
    static let maxCharacters = 2_500

    @Generable
    struct Itinerary {
        @Guide(description: "旅程の日。文章に出てくる順", .maximumCount(10))
        var days: [Day]
    }

    @Generable
    struct Day {
        @Guide(description: "何日目か（1日目なら1）。文章に書かれていなければ空")
        var dayNumber: Int?
        @Guide(description: "その日の予定。時刻が書かれているものだけ。同じものを繰り返さない", .maximumCount(15))
        var items: [Item]
    }

    @Generable
    struct Item {
        @Guide(description: "始まる時刻。HH:mm（24時間）。文章に書かれている時刻だけ")
        var time: String
        @Guide(description: "予定の名前。文章に書かれている言葉のまま、短く")
        var title: String
    }

    static func read(_ text: String) async -> [ItineraryDraftDay] {
        let instructions = """
        あなたは旅行の予定表の文章から、日ごとの予定（時刻と名前）を取り出す係です。
        文章に書かれていることだけを答えてください。書かれていない予定や時刻は作らないでください。
        """
        let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: 800)
        do {
            let session = LanguageModelSession(instructions: instructions)
            let answer = try await session.respond(to: String(text.prefix(maxCharacters)),
                                                   generating: Itinerary.self, options: options).content
            return validated(answer, text: text)
        } catch {
            #if DEBUG
            print("[ItineraryAI] 読めませんでした: \(error)")
            #endif
            return []
        }
    }

    /// 本文に書かれている時刻と名前だけを残す
    static func validated(_ answer: Itinerary, text: String) -> [ItineraryDraftDay] {
        let body = compact(ItineraryTextParser.normalized(text))
        var days: [ItineraryDraftDay] = []
        for day in answer.days {
            var draft = ItineraryDraftDay(dayNumber: day.dayNumber)
            for item in day.items {
                let parts = item.time.split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { continue }
                let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, body.contains(compact(ItineraryTextParser.normalized(title))),
                      timeAppears(hour: parts[0], minute: parts[1], in: body) else { continue }
                draft.items.append(ItineraryDraftItem(hour: parts[0], minute: parts[1],
                                                      title: String(title.prefix(ItineraryTextParser.maxTitleLength))))
            }
            if !draft.items.isEmpty { days.append(draft) }
        }
        return days
    }

    private static func compact(_ s: String) -> String {
        s.filter { !$0.isWhitespace }
    }

    private static func timeAppears(hour: Int, minute: Int, in body: String) -> Bool {
        var forms = ["\(hour):\(String(format: "%02d", minute))", String(format: "%02d:%02d", hour, minute)]
        if minute == 0 { forms.append("\(hour)時") }
        if minute == 30 { forms.append("\(hour)時半") }
        forms.append("\(hour)時\(minute)分")
        if hour > 12 { forms += ["午後\(hour - 12)時", "午後\(hour - 12):\(String(format: "%02d", minute))"] }
        return forms.contains { body.contains($0) }
    }
}

#endif
