import Foundation
import Combine
import CoreData
import SwiftUI

/// 「よく使う持ち物」などの候補を持つ。
///
/// 候補はコードに直書きされた9個の固定リストだった。人によって要る物は違うので、
/// 自分で足したり消したりできるようにした。旅行ごとではなくユーザーに紐づくので、
/// 一度整えれば次の旅行でもそのまま使える。
///
/// 作りは `PlaceCategoryManager` / `PlanTagManager` に合わせてある。
final class PackingPresetManager: NSObject, ObservableObject {
    static let shared = PackingPresetManager()

    @Published private(set) var presets: [PackingItem.Kind: [Preset]] = [:]

    struct Preset: Identifiable, Equatable {
        let id: String
        var name: String
        var kind: PackingItem.Kind
        var order: Int
    }

    private let context: NSManagedObjectContext
    private var fetchedResultsController: NSFetchedResultsController<PackingPresetEntity>?
    private var currentUserId: String?

    private override init() {
        self.context = CoreDataManager.shared.viewContext
        super.init()
    }

    /// 初回に入れておく候補。
    /// 空のリストに何を書けばいいか分からないと、そこで手が止まる
    static let defaults: [PackingItem.Kind: [String]] = [
        .packing: [String(localized: "充電器"), String(localized: "モバイルバッテリー"), String(localized: "常備薬"), String(localized: "歯ブラシ"),
                   String(localized: "着替え"), String(localized: "洗面用具"), String(localized: "傘"), String(localized: "身分証"), String(localized: "現金")],
        // 3.4 までは「家族へ」「職場へ」のような相手が入っていた。相手は別の欄になったので、物の名前にした（3.5）
        .souvenir: [String(localized: "お菓子"), String(localized: "ご当地限定"), String(localized: "名産品"), String(localized: "地酒"), String(localized: "雑貨"), String(localized: "キーホルダー")],
        .wish: [String(localized: "名物を食べる"), String(localized: "温泉に入る"), String(localized: "景色を見に行く"),
                String(localized: "写真を撮る"), String(localized: "地元の店をのぞく"), String(localized: "何もしない時間")]
    ]

    // MARK: - Setup

    /// ユーザーが確定したタイミングで呼ぶ。二重セットアップは行わない
    func setup(userId: String) {
        guard currentUserId != userId else { return }
        currentUserId = userId

        setupFetchedResultsController(userId: userId)
        seedDefaultsIfNeeded(userId: userId)
        renameSouvenirRecipientPresetsIfNeeded()
    }

    /// 3.4 までの、相手の名前になっていたお土産の候補（「家族へ」など）を、物の名前に置き換える（3.5）。
    ///
    /// お土産に「渡す相手」の欄ができたので、候補は渡す物の名前にする。
    /// **消して足すのではなく、名前を書き換える。** 2台で同時に動いても同じ記録を同じ名前にするだけなので、
    /// 同期したあとに候補が2つずつ並ばない。同じ名前の候補がもうあれば、古いほうは消す
    static let legacySouvenirRenames: [(from: String, to: String)] = [
        (String(localized: "家族へ"), String(localized: "名産品")), (String(localized: "職場へ"), String(localized: "地酒")), (String(localized: "友人へ"), String(localized: "雑貨")), (String(localized: "自分用"), String(localized: "キーホルダー"))
    ]

    private func renameSouvenirRecipientPresetsIfNeeded() {
        guard !CoreDataManager.isEmptyDataMode else { return }
        let doneKey = "SouvenirPresetsRenamed_v35"
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }

        var changed = false
        for (from, to) in Self.legacySouvenirRenames {
            guard let preset = presets(for: .souvenir).first(where: { $0.name == from }),
                  let entity = try? PackingPresetEntity.fetchById(id: preset.id, context: context) else { continue }
            if names(for: .souvenir).contains(to) {
                context.delete(entity)
            } else {
                entity.name = to
            }
            changed = true
            updatePresets()
        }
        if changed { CoreDataManager.shared.saveContext() }
        UserDefaults.standard.set(true, forKey: doneKey)
    }

    private func setupFetchedResultsController(userId: String) {
        let request: NSFetchRequest<PackingPresetEntity> = PackingPresetEntity.fetchRequest()
        request.predicate = NSPredicate(format: "userId == %@", userId)
        request.sortDescriptors = PackingPresetEntity.defaultSortDescriptors

        let controller = NSFetchedResultsController(
            fetchRequest: request,
            managedObjectContext: context,
            sectionNameKeyPath: nil,
            cacheName: nil
        )
        controller.delegate = self
        fetchedResultsController = controller

        do {
            try controller.performFetch()
            removeDuplicatePresets()
            updatePresets()
        } catch {
        }
    }

    /// 同じ種類・同じ名前の候補が2つ以上あれば、古いほうだけを残す（4.4.1）。
    ///
    /// 機種変更や入れ直しの直後は、前の候補が iCloud から届く前にはじめの候補を入れてしまい、
    /// 届いたあとに同じものが2つずつ並んでいた。手で足すときは同じ名前を入れられないので、消しても困らない
    private func removeDuplicatePresets() {
        let entities = fetchedResultsController?.fetchedObjects ?? []
        let ids = Set(Self.duplicateIds(entities.compactMap { entity in
            guard let id = entity.id, let name = entity.name, let kind = entity.kind else { return nil }
            return (id, kind, name, entity.createdAt ?? .distantPast)
        }))
        guard !ids.isEmpty else { return }
        entities.filter { ids.contains($0.id ?? "") }.forEach(context.delete)
        CoreDataManager.shared.saveContext()
    }

    /// 消してよい候補の id。2台で同時に動いても同じ答えになるよう、並びは作った時刻と id だけで決める
    static func duplicateIds(_ presets: [(id: String, kind: String, name: String, createdAt: Date)]) -> [String] {
        Dictionary(grouping: presets) { "\($0.kind)|\($0.name)" }.values.flatMap { group in
            let sorted = group.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
            return sorted.dropFirst().map(\.id).filter { $0 != sorted[0].id }
        }
    }

    private func updatePresets() {
        var grouped: [PackingItem.Kind: [Preset]] = [:]

        for entity in fetchedResultsController?.fetchedObjects ?? [] {
            guard
                let id = entity.id,
                let name = entity.name,
                let kind = PackingItem.Kind(rawValue: entity.kind ?? "")
            else { continue }

            grouped[kind, default: []].append(
                Preset(id: id, name: name, kind: kind, order: Int(entity.order))
            )
        }

        presets = grouped
    }

    /// 初回だけ既定の候補を入れる。
    ///
    /// **1件でも入っていれば何もしない。** 全部消したユーザーに毎回
    /// 復活させると、消した意味が無くなる
    private func seedDefaultsIfNeeded(userId: String) {
        guard !CoreDataManager.isEmptyDataMode else { return }

        let seededKey = "PackingPresetsSeeded_v1"
        guard !UserDefaults.standard.bool(forKey: seededKey) else { return }

        // 他の端末で作ったぶんが同期で降りてきている場合もあるので、実物を見る
        let existing = (try? PackingPresetEntity.fetchByUser(userId: userId, context: context)) ?? []
        guard existing.isEmpty else {
            UserDefaults.standard.set(true, forKey: seededKey)
            return
        }

        for kind in PackingItem.Kind.allCases {
            for (index, name) in (Self.defaults[kind] ?? []).enumerated() {
                let entity = PackingPresetEntity(context: context)
                entity.id = UUID().uuidString
                entity.name = name
                entity.kind = kind.rawValue
                entity.order = Int32(index)
                entity.createdAt = Date()
                entity.userId = userId
            }
        }

        CoreDataManager.shared.saveContext()
        UserDefaults.standard.set(true, forKey: seededKey)
        updatePresets()
    }

    // MARK: - 読み出し

    func presets(for kind: PackingItem.Kind) -> [Preset] {
        presets[kind] ?? []
    }

    func names(for kind: PackingItem.Kind) -> [String] {
        presets(for: kind).map(\.name)
    }

    // MARK: - 編集

    /// 同じ名前を二重に足さない。候補が重複していても選べないだけで意味がない
    func add(name: String, kind: PackingItem.Kind) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let userId = currentUserId else { return }
        guard !names(for: kind).contains(trimmed) else { return }

        let entity = PackingPresetEntity(context: context)
        entity.id = UUID().uuidString
        entity.name = trimmed
        entity.kind = kind.rawValue
        entity.order = Int32((presets(for: kind).map(\.order).max() ?? -1) + 1)
        entity.createdAt = Date()
        entity.userId = userId

        CoreDataManager.shared.saveContext()
        updatePresets()
    }

    func rename(_ preset: Preset, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let entity = try? PackingPresetEntity.fetchById(id: preset.id, context: context)
        else { return }

        entity.name = trimmed
        CoreDataManager.shared.saveContext()
        updatePresets()
    }

    func delete(_ preset: Preset) {
        guard let entity = try? PackingPresetEntity.fetchById(id: preset.id, context: context) else { return }
        context.delete(entity)
        CoreDataManager.shared.saveContext()
        updatePresets()
    }

    func move(kind: PackingItem.Kind, from source: IndexSet, to destination: Int) {
        var list = presets(for: kind)
        list.move(fromOffsets: source, toOffset: destination)

        for (index, preset) in list.enumerated() {
            if let entity = try? PackingPresetEntity.fetchById(id: preset.id, context: context) {
                entity.order = Int32(index)
            }
        }

        CoreDataManager.shared.saveContext()
        updatePresets()
    }

    /// 消しすぎて空になった人が戻せるようにする
    func restoreDefaults(for kind: PackingItem.Kind) {
        for name in Self.defaults[kind] ?? [] {
            add(name: name, kind: kind)
        }
    }
}

// MARK: - NSFetchedResultsControllerDelegate

extension PackingPresetManager: NSFetchedResultsControllerDelegate {
    /// 他の端末から降ってきた変更もここに来る
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        updatePresets()
        // 届いた候補が、こちらではじめに入れた候補と重なっていることがある。
        // 知らせを受けている最中に消すと入れ子になるので、終わってから
        DispatchQueue.main.async { self.removeDuplicatePresets() }
    }
}
