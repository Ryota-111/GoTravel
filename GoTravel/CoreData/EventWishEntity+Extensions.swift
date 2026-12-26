import Foundation
import CoreData

/// EventWishEntity - Core Data Entity
///
/// 行きたいイベント（4.5）。中身は `json` に1つにまとめて持つ。
/// あとで項目を足しても CloudKit の形が変わらず、本番への反映が要らないようにするため。
/// **この種類そのものは、出す前に Production への反映が要る**（`docs/設計_行きたいイベント.md`）
@objc(EventWishEntity)
public class EventWishEntity: NSManagedObject {
    @NSManaged public var id: String?
    @NSManaged public var userId: String?
    @NSManaged public var createdAt: Date?
    /// `EventWish` を JSON にしたもの
    @NSManaged public var json: String?
}

extension EventWishEntity {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<EventWishEntity> {
        return NSFetchRequest<EventWishEntity>(entityName: "EventWishEntity")
    }

    static func request(userId: String) -> NSFetchRequest<EventWishEntity> {
        let request = fetchRequest()
        request.predicate = NSPredicate(format: "userId == %@", userId)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
        return request
    }

    static func fetchByUser(userId: String, context: NSManagedObjectContext) throws -> [EventWishEntity] {
        try context.fetch(request(userId: userId))
    }

    static func fetchById(id: String, context: NSManagedObjectContext) throws -> EventWishEntity? {
        let request = fetchRequest()
        request.predicate = NSPredicate(format: "id == %@", id)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    /// 読めなければ nil。読めない1件は画面に出さないだけで、消さずに残す
    func toEvent() -> EventWish? {
        guard let data = json?.data(using: .utf8) else { return nil }
        return try? TravoryExport.decoder().decode(EventWish.self, from: data)
    }

    func update(from event: EventWish) {
        guard let data = try? TravoryExport.encoder().encode(event) else { return }
        json = String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func create(from event: EventWish, userId: String, context: NSManagedObjectContext) -> EventWishEntity {
        let entity = EventWishEntity(context: context)
        entity.id = event.id
        entity.userId = userId
        entity.createdAt = event.createdAt
        entity.update(from: event)
        return entity
    }
}
