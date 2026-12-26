import Foundation

/// 共有された旅行計画を、手元のものとどう突き合わせるかを決める。
///
/// **ここは外の世界に触らない。**
/// ネットワークも Core Data も時計も画面も使わず、入れた値だけで答えを返す。
/// そうしておくと、実機2台と iCloud アカウントを用意しなくても
/// 「同時に編集したら消えないか」「削除が復活しないか」をテストで確かめられる。
///
/// 通信と保存は呼び出し側（`TravelPlanViewModel.refreshSharedPlans`）の仕事。
/// この関数は**何をすべきかを返すだけ**で、自分では何もしない。
///
/// ## なぜ3つ見るのか
///
/// 以前は「更新時刻が新しいほうの計画まるごと」で置き換えていた。
/// そのため自分が費用を、相手が持ち物を同時に触ると、**後に保存したほうの
/// 全体像で上書きされ、片方の編集が黙って消えた。**
///
/// かといって id をそろえて足し合わせるだけにすると、逆に
/// **相手が消した予定が手元から復活する**（手元にはまだ在るため）。
///
/// 手元・相手・**前回そろえたときの内容**の3つを見ると、どちらも解ける。
///
/// | 手元 | 相手 | 前回 | 判断 |
/// |---|---|---|---|
/// | ある | 無い | ある | 相手が消した → 消す |
/// | ある | 無い | 無い | 自分が足した → 残す |
/// | 無い | ある | ある | 自分が消した → 消す |
/// | 無い | ある | 無い | 相手が足した → 入れる |
/// | ある | ある | — | 前回から変わったほうを採る |
enum SharedPlanMerge {

    /// 突き合わせた結果、何をすべきか
    enum Decision {
        /// 相手の変更を取り込む（中身はマージ済み）。相手へは送らない
        case takeRemote(TravelPlan)
        /// 手元にしかない変更がある。相手へ送る（手元はこのままでよい）
        case pushLocal(TravelPlan)
        /// 手元にも相手にも、もう一方にしかない変更がある。
        /// マージした結果を手元に保存し、相手へも送る
        case takeAndPush(TravelPlan)
        /// どちらも同じ。触らない
        case doNothing
    }

    /// - Parameters:
    ///   - local: 手元の計画。まだ持っていなければ nil
    ///   - remote: パブリックDBから降りてきた計画
    ///   - base: 前回そろえたときの内容。初回は nil
    ///   - myUserId: この端末のユーザーID
    ///
    /// ## 送る側も必ずマージを通す
    ///
    /// 以前は手元のほうが新しいと、手元の計画まるごとを送っていた。
    /// 参加者が**自分の持ち物にチェックを入れただけ**でも手元が「新しい」ことになり、
    /// まだ取り込んでいない古い日程でオーナーの編集を上書きしていた
    /// （2.6 で「共有した計画を後から変えても、相手には最初の内容のまま」と報告された件）。
    ///
    /// いまは新旧どちらでもマージした結果を作り、
    /// - 相手と共有しているぶんが相手と違えば **送る**
    /// - 手元と違えば **保存する**
    /// をそれぞれ判断する。自分だけの持ち物を触っただけなら、送るものは何もない。
    ///
    /// - Parameter hasUnsentCover: ヘッダー写真を変えて、まだ載せていないか（`SharedCoverPhoto`）。
    ///   写真は中身の比べに入っていないので、これを見ないと写真だけを変えたときに何も送らず、
    ///   変えた本人にしか新しい写真が出なかった（4.4.1、ご要望から）
    static func decide(local: TravelPlan?,
                       remote: TravelPlan,
                       base: TravelPlan? = nil,
                       myUserId: String,
                       hasUnsentCover: Bool = false) -> Decision {
        // まだ手元に無い共有計画は、そのまま取り込む
        guard let local else {
            return .takeRemote(adopt(remote, local: nil, base: nil, myUserId: myUserId))
        }

        // 更新時刻が同じ＝どちらも変わっていない。
        // ここで無理に送り合うと、往復し続けて落ち着かなくなる
        if local.updatedAt == remote.updatedAt, !hasUnsentCover {
            return .doNothing
        }

        var merged = combine(local: local, remote: remote, base: base, myUserId: myUserId)

        let needsPush = hasUnsentCover || !merged.isSharedContentEqual(to: remote)
        let needsSave = !merged.isContentEqual(to: local)

        if needsPush {
            // 相手に「新しい」と判断してもらえないと取り込まれない。
            // 相手のほうが新しいまま送り返すときは、相手より後ろにずらす
            merged.updatedAt = local.updatedAt > remote.updatedAt
                ? local.updatedAt
                : remote.updatedAt.addingTimeInterval(1)
            return needsSave ? .takeAndPush(merged) : .pushLocal(merged)
        }

        if needsSave {
            // 共有ぶんは相手と同じになったので、更新時刻も相手にそろえる。
            // 次の突き合わせで「同じ」と判断され、そこで落ち着く
            merged.updatedAt = remote.updatedAt
            return .takeRemote(merged)
        }

        return .doNothing
    }

    /// 降りてきた計画を、この端末に置ける形へ整える（手元にまだ無いとき）
    private static func adopt(_ remote: TravelPlan,
                              local: TravelPlan?,
                              base: TravelPlan?,
                              myUserId: String) -> TravelPlan {
        var adopted = remote

        // 手元の行は必ず端末ユーザーの userId で持つ。
        // `NSFetchedResultsController` の条件に合わなくなると、
        // 取り込んだのに一覧へ出てこない。本来の持ち主は ownerId が覚えている
        adopted.userId = myUserId

        adopted.packingItems = mergePackingItems(local: local, remote: remote, base: base)

        // 自分だけのメモは共有レコードに載っていないので、手元の分を残す
        adopted.memos = remote.sharedMemos + (local?.privateMemos ?? [])

        return adopted
    }

    /// 手元と相手を1つにまとめる。どちらが新しくても同じ手順を通す
    private static func combine(local: TravelPlan,
                                remote: TravelPlan,
                                base: TravelPlan?,
                                myUserId: String) -> TravelPlan {
        // 土台は新しいほう。1つしかない値は、下でそれぞれ変えた側にそろえる
        let newer = local.updatedAt > remote.updatedAt ? local : remote
        var merged = newer

        merged.userId = myUserId
        // 写真のファイル名は端末の中の話なので、相手の値を持ち込まない
        merged.localImageFileName = local.localImageFileName

        // 前回そろえたときの内容が無ければ、比べようがないので新しいほうを正とする。
        // この仕組みを入れる前からある計画や、覚え書きが消えたときがこれにあたる
        guard let base else {
            merged.packingItems = orderedLikeLocal(
                newer.packingItems.filter { $0.ownerId == nil }
                    + local.packingItems.filter { $0.ownerId != nil },
                local: local.packingItems
            )
            merged.memos = orderedLikeLocal(newer.sharedMemos + local.privateMemos, local: local.memos)
            return merged
        }

        // 1つしかない値（題名・日付・行き先など）も、前回から変えた側を採る（4.4.1）。
        // 以前は新しいほうの計画の値をそのまま使っていたため、相手が題名や日付を変えたのがまだ届いていない間に
        // こちらが持ち物を1つ足しただけで、古い題名と日付を送り返して相手の変更を消していた
        mergeSingleValues(into: &merged, local: local, remote: remote, base: base, newer: newer)

        // 割り勘（3.1）：同行者と支出（済ませた精算を含む）は、1つずつ書き換えたほうを採る
        merged.split.companions = merge(local: local.split.companions, remote: remote.split.companions,
                                        base: base.split.companions, id: \.id, hasBase: true)
        merged.split.expenses = merge(local: local.split.expenses, remote: remote.split.expenses,
                                      base: base.split.expenses, id: \.id, hasBase: true)
        // 行きたい場所（3.1）：1つずつ、足した・外したほうを採る
        merged.wishPlaces = merge(local: local.wishPlaces, remote: remote.wishPlaces,
                                  base: base.wishPlaces, id: \.id, hasBase: true)

        merged.reservations = merge(
            local: local.reservations,
            remote: remote.reservations,
            base: base.reservations,
            id: \.id,
            hasBase: true
        )

        merged.daySchedules = mergeDaySchedules(local: local, remote: remote, base: base, frame: frame(for: merged, local: local, remote: remote, newer: newer))

        // 後から参加した人を、古い手元の内容で外さない
        merged.sharedWith = merge(
            local: local.sharedWith,
            remote: remote.sharedWith,
            base: base.sharedWith,
            id: \.self,
            hasBase: true
        )

        merged.packingItems = mergePackingItems(local: local, remote: remote, base: base)

        // メモ（3.0 から何枚も）：共有メモは1枚ずつ、書き換えたほうを採る。
        // 自分だけのメモは共有レコードに載っていないので、手元の分をそのまま残す。
        // 並びは手元のまま（3.7 から並べ替えられる。自分だけのメモが共有メモの間にあっても崩さない）
        merged.memos = orderedLikeLocal(merge(
            local: local.sharedMemos,
            remote: remote.sharedMemos,
            base: base.sharedMemos,
            id: \.id,
            hasBase: true
        ) + local.privateMemos, local: local.memos)

        return merged
    }

    /// 題名・日付・行き先・色・人数・通貨・予算・共有コードを、それぞれ変えた側にそろえる
    private static func mergeSingleValues(into merged: inout TravelPlan, local: TravelPlan, remote: TravelPlan,
                                          base: TravelPlan, newer: TravelPlan) {
        /// 前回の控えは JSON なので、日付の1秒より細かい部分が落ちている。そのまま比べると
        /// 「どちらも変えた」ことになるため、秒までで比べる
        func isSameDate(_ lhs: Date, _ rhs: Date) -> Bool { abs(lhs.timeIntervalSince(rhs)) < 1 }
        /// 変えたのがどちらかを決める。両方が変えた・どちらも変えていないときは新しいほう
        func side(_ isSame: (TravelPlan, TravelPlan) -> Bool) -> TravelPlan {
            let localChanged = !isSame(local, base)
            let remoteChanged = !isSame(remote, base)
            if localChanged == remoteChanged { return newer }
            return localChanged ? local : remote
        }

        merged.title = side { $0.title == $1.title }.title

        // 出発日と最終日は組で動かす。別々に採ると、最終日が出発日より前になることがある
        let dates = side { isSameDate($0.startDate, $1.startDate) && isSameDate($0.endDate, $1.endDate) }
        merged.startDate = dates.startDate
        merged.endDate = dates.endDate

        // 行き先の名前と位置も組で動かす。行き先を変えていなくても、位置だけ引き直していることがある
        let place = side { $0.destination == $1.destination && $0.latitude == $1.latitude && $0.longitude == $1.longitude }
        merged.destination = place.destination
        merged.latitude = place.latitude
        merged.longitude = place.longitude

        merged.cardColor = side { $0.cardColorHex == $1.cardColorHex }.cardColor
        merged.customSplitCount = side { $0.customSplitCount == $1.customSplitCount }.customSplitCount
        merged.split.currencyCode = side { $0.split.currencyCode == $1.split.currencyCode }.split.currencyCode
        merged.split.budget = side { $0.split.budget == $1.split.budget }.split.budget
        // 払ったものだけで精算するか（4.5）。精算の額が変わるので、変えた側にそろえる
        merged.split.settlesPaidOnly = side { $0.split.settlesPaidOnly == $1.split.settlesPaidOnly }.split.settlesPaidOnly
        merged.shareCode = side { $0.shareCode == $1.shareCode }.shareCode
    }

    /// 日数と日付の土台にする計画。採った日付を持っているほうにする
    private static func frame(for merged: TravelPlan, local: TravelPlan, remote: TravelPlan, newer: TravelPlan) -> TravelPlan {
        func hasMergedDates(_ plan: TravelPlan) -> Bool {
            plan.startDate == merged.startDate && plan.endDate == merged.endDate
        }
        if hasMergedDates(newer) { return newer }
        return hasMergedDates(local) ? local : remote
    }

    /// 1つしかない値の突き合わせ。前回そろえたときから変えた側を採る
    private static func mergeValue<Value: Equatable>(local: Value, remote: Value, base: Value, newer: Value) -> Value {
        if local == base { return remote }
        if remote == base { return local }
        return newer
    }

    // MARK: - 予定（日ごとに入れ子になっている）

    /// - Parameter frame: 日数と日付の土台にする計画（`frame(for:local:remote:newer:)`）
    private static func mergeDaySchedules(local: TravelPlan,
                                          remote: TravelPlan,
                                          base: TravelPlan?,
                                          frame: TravelPlan) -> [DaySchedule] {
        /// 予定は日ごとに分かれているが、突き合わせは id だけで行う。
        /// 相手が別の日へ動かした予定を、二重に持たないため
        func flatten(_ days: [DaySchedule]) -> [(day: Int, item: ScheduleItem)] {
            days.flatMap { day in day.scheduleItems.map { (day.dayNumber, $0) } }
        }

        let mergedItems = merge(
            local: flatten(local.daySchedules),
            remote: flatten(remote.daySchedules),
            base: flatten(base?.daySchedules ?? []),
            id: \.item.id,
            hasBase: base != nil
        )

        // 新しいほうの日付を土台にする。日数が変わっていればそちらに合わせる。
        // 日の id は相手のものを引き継ぐ。端末ごとに振られることがあり、
        // 手元の id のままだと中身が同じでも「違う」ことになって毎回送ってしまう
        let remoteDayIDs = Dictionary(remote.daySchedules.map { ($0.dayNumber, $0.id) },
                                      uniquingKeysWith: { first, _ in first })
        // 日の時間帯（3.0）は、日ごとに書き換えた側を採る。新しいほうの日をそのまま使うと、
        // 相手が予定を足しただけで、こちらが決めた時間帯が消えてしまう
        func dayZone(_ plan: TravelPlan?, _ dayNumber: Int) -> String? {
            plan?.daySchedules.first { $0.dayNumber == dayNumber }?.timeZoneIdentifier
        }
        var days = frame.daySchedules.map { day -> DaySchedule in
            var copy = day
            copy.id = remoteDayIDs[day.dayNumber] ?? day.id
            copy.scheduleItems = []
            if let base {
                copy.timeZoneIdentifier = mergeValue(local: dayZone(local, day.dayNumber),
                                                     remote: dayZone(remote, day.dayNumber),
                                                     base: dayZone(base, day.dayNumber),
                                                     newer: day.timeZoneIdentifier)
            }
            return copy
        }

        for entry in mergedItems {
            if let index = days.firstIndex(where: { $0.dayNumber == entry.day }) {
                days[index].scheduleItems.append(entry.item)
            } else {
                days.append(DaySchedule(dayNumber: entry.day,
                                        date: frame.date(forDay: entry.day),
                                        scheduleItems: [entry.item]))
            }
        }

        // 予定の無い日も残す。日タブは日数から作るので消しても表示は崩れないが、
        // 保存されている形が変わると差分の比較が毎回ずれる
        for index in days.indices {
            days[index].scheduleItems.sort(by: ScheduleItem.chronologically)
        }
        return days.sorted { $0.dayNumber < $1.dayNumber }
    }

    // MARK: - 持ち物・お土産・やりたいこと

    private static func mergePackingItems(local: TravelPlan?,
                                          remote: TravelPlan,
                                          base: TravelPlan?) -> [PackingItem] {
        // **自分だけの持ち物・お土産は、共有側の内容で消さない。**
        //
        // パブリックDBには持ち主のいない項目（やりたいこと）しか載っていない。
        // 降りてきたものでそのまま置き換えると、自分の持ち物が毎回消える
        let myItems = local?.packingItems.filter { $0.ownerId != nil } ?? []

        guard let local else {
            return remote.packingItems.filter { $0.ownerId == nil } + myItems
        }

        let shared = merge(
            local: local.packingItems.filter { $0.ownerId == nil },
            remote: remote.packingItems.filter { $0.ownerId == nil },
            base: base?.packingItems.filter { $0.ownerId == nil } ?? [],
            id: \.id,
            hasBase: base != nil,
            isEqual: isSamePackingItem
        )

        return orderedLikeLocal(shared + myItems, local: local.packingItems)
    }

    /// 手元の並び順を保つ。相手の項目や新しい項目は後ろに付ける。
    ///
    /// 共有ぶんと自分のぶんを継ぎ足すと、自分が並べた順番が崩れるうえ、
    /// 中身が同じでも「手元と違う」ことになって毎回保存が走る
    private static func orderedLikeLocal<Item: Identifiable>(_ items: [Item], local: [Item]) -> [Item] where Item.ID == String {
        let position = Dictionary(local.enumerated().map { ($0.element.id, $0.offset) },
                                  uniquingKeysWith: { first, _ in first })
        return items.enumerated().sorted { lhs, rhs in
            let left = position[lhs.element.id] ?? local.count + lhs.offset
            let right = position[rhs.element.id] ?? local.count + rhs.offset
            return left < right
        }.map(\.element)
    }

    /// `PackingItem` は `Equatable` ではないので、比べる項目を並べる。
    /// **項目を足したらここにも足すこと。** 漏れると相手の変更が伝わらない
    private static func isSamePackingItem(_ lhs: PackingItem, _ rhs: PackingItem) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.isChecked == rhs.isChecked
            && lhs.kind == rhs.kind
            && lhs.note == rhs.note
            && lhs.recipient == rhs.recipient
            && lhs.ownerId == rhs.ownerId
            && lhs.assigneeId == rhs.assigneeId
    }

    // MARK: - 突き合わせの本体

    /// 手元・相手・前回の3つを id で突き合わせる。
    ///
    /// `hasBase` が false のときは前回の内容が無いということなので、
    /// 相手を正として素直に置き換える（初回の取り込みなど）
    static func merge<Element>(local: [Element],
                                       remote: [Element],
                                       base: [Element],
                                       id: KeyPath<Element, String>,
                                       hasBase: Bool,
                                       isEqual: (Element, Element) -> Bool) -> [Element] {
        guard hasBase else { return remote }

        let localByID = Dictionary(local.map { ($0[keyPath: id], $0) }, uniquingKeysWith: { first, _ in first })
        let remoteByID = Dictionary(remote.map { ($0[keyPath: id], $0) }, uniquingKeysWith: { first, _ in first })
        let baseByID = Dictionary(base.map { ($0[keyPath: id], $0) }, uniquingKeysWith: { first, _ in first })

        var result: [Element] = []

        // 相手にあるものを土台にする。並び順も相手に合わせる
        for element in remote {
            let key = element[keyPath: id]
            if localByID[key] == nil, baseByID[key] != nil {
                // 前回はあって、手元にはもう無い → 自分が消した
                continue
            }
            if let localElement = localByID[key], let baseElement = baseByID[key] {
                // 両方にある。前回から動かしたほうを採る。
                // どちらも動かしていれば相手のまま
                if isEqual(element, baseElement), !isEqual(localElement, baseElement) {
                    result.append(localElement)
                    continue
                }
            }
            result.append(element)
        }

        // 手元にしか無いものは、自分が足したぶんだけ残す
        for element in local {
            let key = element[keyPath: id]
            guard remoteByID[key] == nil else { continue }
            if baseByID[key] != nil {
                // 前回はあって、相手にはもう無い → 相手が消した
                continue
            }
            result.append(element)
        }

        return result
    }

    static func merge<Element: Equatable>(local: [Element],
                                                  remote: [Element],
                                                  base: [Element],
                                                  id: KeyPath<Element, String>,
                                                  hasBase: Bool) -> [Element] {
        merge(local: local, remote: remote, base: base, id: id, hasBase: hasBase, isEqual: ==)
    }
}

// MARK: - 日付つきの予定を突き合わせるための入れ物

/// 予定は日ごとに入れ子になっているので、突き合わせのあいだだけ平らにする
private struct DatedScheduleItem: Equatable {
    let day: Int
    let item: ScheduleItem
}

private extension SharedPlanMerge {
    static func merge(local: [(day: Int, item: ScheduleItem)],
                      remote: [(day: Int, item: ScheduleItem)],
                      base: [(day: Int, item: ScheduleItem)],
                      id: KeyPath<(day: Int, item: ScheduleItem), String>,
                      hasBase: Bool) -> [(day: Int, item: ScheduleItem)] {
        let wrapped = merge(
            local: local.map { DatedScheduleItem(day: $0.day, item: $0.item) },
            remote: remote.map { DatedScheduleItem(day: $0.day, item: $0.item) },
            base: base.map { DatedScheduleItem(day: $0.day, item: $0.item) },
            id: \DatedScheduleItem.item.id,
            hasBase: hasBase
        )
        return wrapped.map { (day: $0.day, item: $0.item) }
    }
}

// MARK: - テストから中身を取り出すための入口

extension SharedPlanMerge.Decision {
    /// 手元に保存する計画
    var takenPlan: TravelPlan? {
        switch self {
        case .takeRemote(let plan), .takeAndPush(let plan): return plan
        default: return nil
        }
    }

    /// 相手へ送る計画
    var pushedPlan: TravelPlan? {
        switch self {
        case .pushLocal(let plan), .takeAndPush(let plan): return plan
        default: return nil
        }
    }

    var isDoNothing: Bool {
        if case .doNothing = self { return true }
        return false
    }
}
