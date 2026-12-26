import Foundation
import Combine
import CoreData

/// 行きたいイベントの保存（4.5）。予定などと同じ Core Data に置き、iCloud でほかの端末とそろえる。
///
/// 作りは `PackingPresetManager` に合わせてある
final class EventWishStore: NSObject, ObservableObject {
    static let shared = EventWishStore(context: CoreDataManager.shared.viewContext)

    @Published private(set) var events: [EventWish] = []

    private let context: NSManagedObjectContext
    private var fetchedResultsController: NSFetchedResultsController<EventWishEntity>?
    private var userId: String?

    /// テストでは、メモリの中だけの入れ物を渡す
    init(context: NSManagedObjectContext) {
        self.context = context
        super.init()
    }

    /// サインインしている人の分を読む
    func setup(userId: String) {
        guard self.userId != userId else { return }
        self.userId = userId
        let controller = NSFetchedResultsController(fetchRequest: EventWishEntity.request(userId: userId),
                                                    managedObjectContext: context, sectionNameKeyPath: nil, cacheName: nil)
        controller.delegate = self
        fetchedResultsController = controller
        try? controller.performFetch()
        reload()
    }

    func save(_ event: EventWish) {
        guard let userId else { return }
        if let entity = try? EventWishEntity.fetchById(id: event.id, context: context) {
            entity.update(from: event)
        } else {
            EventWishEntity.create(from: event, userId: userId, context: context)
        }
        commit()
    }

    func delete(_ event: EventWish) {
        guard let entity = try? EventWishEntity.fetchById(id: event.id, context: context) else { return }
        context.delete(entity)
        commit()
    }

    /// 予定にした。一覧の下の「終わった・予定にしたもの」へ移り、お知らせも止まる（予定のほうで知らせる）
    func markPlanned(_ eventId: String, planId: String) {
        guard var event = events.first(where: { $0.id == eventId }) else { return }
        event.planId = planId
        save(event)
    }

    /// 退会・サインアウトのとき。中身は `CoreDataManager.deleteAllUserData` が消す
    func reset() {
        fetchedResultsController = nil
        userId = nil
        events = []
        rescheduleNotifications()
    }

    /// お知らせを、いまの中身に合わせて入れ直す
    func rescheduleNotifications() {
        guard isShared else { return }
        NotificationService.shared.syncEventNotifications(events)
    }

    private var isShared: Bool { context === CoreDataManager.shared.viewContext }

    private func commit() {
        if isShared {
            CoreDataManager.shared.saveContext()
        } else {
            try? context.save()
        }
        reload()
    }

    private func reload() {
        let latest = (fetchedResultsController?.fetchedObjects ?? []).filter { !$0.isDeleted }.compactMap { $0.toEvent() }
        events = latest
        rescheduleNotifications()
    }
}

extension EventWishStore: NSFetchedResultsControllerDelegate {
    /// ほかの端末で足した・直した分もここに来る
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        reload()
    }
}
