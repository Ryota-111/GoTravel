import Foundation

/// JSON で持っている一覧（日程・予約・持ち物など）を、読めない項目があっても失わないように読み書きする（4.4.1）。
///
/// 4.4 までは一覧をまとめて読んでいたので、1件でも読めないものがあると**全件が空**になり、
/// そのまま何か保存すると、空の一覧で上書きされていた。新しいバージョンで足した種類の項目が
/// 別の端末から届いたときなどに起こり得る。
///
/// - 読むとき：1件ずつ読み、読めないものだけを飛ばす
/// - 書くとき：前に入っていた読めない項目を、そのままの形で書き戻す（読めるバージョンに上げれば出てくる）
///
/// 全部読めるふだんの道では、今までと同じ書き方・読み方になる
enum PreservingJSON {

    // MARK: 読む

    static func decode<Element: Decodable>(_ type: Element.Type, from data: Data?) -> [Element] {
        guard let data else { return [] }
        if let all = try? decoder.decode([Element].self, from: data) { return all }
        return split(type, data)?.readable ?? []
    }

    static func decode<Element: Decodable>(_ type: Element.Type, from json: String?) -> [Element] {
        decode(type, from: json?.data(using: .utf8))
    }

    /// 全部読めるか。無い・空は読めたことにする
    static func isFullyReadable<Element: Decodable>(_ type: Element.Type, _ json: String?) -> Bool {
        guard let data = json?.data(using: .utf8) else { return true }
        return (try? decoder.decode([Element].self, from: data)) != nil
    }

    // MARK: 書く

    /// 一覧を書く形にする。`existing` に読めない項目が入っていたら、それも残す。
    /// 残すものも書くものも無ければ nil（欄を空にする）
    static func encode<Element: Codable>(_ elements: [Element], keeping existing: Data?) -> Data? {
        let encoded = elements.isEmpty ? nil : try? encoder.encode(elements)
        guard let existing, (try? decoder.decode([Element].self, from: existing)) == nil else { return encoded }
        // 一覧の形ですらない（壊れている）ときは、空で上書きしない
        guard let unreadable = split(Element.self, existing)?.unreadable else { return encoded ?? existing }
        guard !unreadable.isEmpty else { return encoded }

        var objects = encoded.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
        for left in unreadable {
            // 日程の中の読めない予定は、同じ日の予定に戻す
            if let nesting = Element.self as? NestedPreserving.Type,
               let key = left[nesting.groupKey] as? Int,
               let index = objects.firstIndex(where: { $0[nesting.groupKey] as? Int == key }) {
                let items = objects[index][nesting.itemsKey] as? [Any] ?? []
                objects[index][nesting.itemsKey] = items + (left[nesting.itemsKey] as? [Any] ?? [])
            } else {
                objects.append(left)
            }
        }
        return (try? JSONSerialization.data(withJSONObject: objects)) ?? existing
    }

    static func encode<Element: Codable>(_ elements: [Element], keeping existing: String?) -> String? {
        encode(elements, keeping: existing?.data(using: .utf8)).flatMap { String(data: $0, encoding: .utf8) }
    }

    // MARK: 中身

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// 読めるものと、読めないもの（元の形のまま）に分ける。一覧の形でなければ nil
    private static func split<Element: Decodable>(_ type: Element.Type,
                                                  _ data: Data) -> (readable: [Element], unreadable: [[String: Any]])? {
        guard let objects = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var readable: [Element] = []
        var unreadable: [[String: Any]] = []
        for object in objects {
            if let element = read(type, object) {
                readable.append(element)
                continue
            }
            // 日のうち読めない予定だけを外せば読めるなら、読めない予定だけを残す
            guard let nesting = type as? NestedPreserving.Type,
                  let items = object[nesting.itemsKey] as? [[String: Any]] else {
                unreadable.append(object)
                continue
            }
            var kept = object, left = object
            kept[nesting.itemsKey] = items.filter { nesting.canReadItem($0) }
            left[nesting.itemsKey] = items.filter { !nesting.canReadItem($0) }
            if let element = read(type, kept) {
                readable.append(element)
                unreadable.append(left)
            } else {
                unreadable.append(object)
            }
        }
        return (readable, unreadable)
    }

    fileprivate static func read<Element: Decodable>(_ type: Element.Type, _ object: [String: Any]) -> Element? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? decoder.decode(type, from: data)
    }
}

/// 中にさらに一覧を持つ項目（日程の1日）。読めないのが中の1件だけなら、その1件だけを飛ばす
protocol NestedPreserving {
    /// 同じまとまりを見つける鍵（何日目か）
    static var groupKey: String { get }
    static var itemsKey: String { get }
    static func canReadItem(_ object: [String: Any]) -> Bool
}

extension DaySchedule: NestedPreserving {
    static var groupKey: String { "dayNumber" }
    static var itemsKey: String { "scheduleItems" }
    static func canReadItem(_ object: [String: Any]) -> Bool {
        PreservingJSON.read(ScheduleItem.self, object) != nil
    }
}
