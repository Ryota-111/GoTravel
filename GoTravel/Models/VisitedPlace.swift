import Foundation
import CoreLocation

struct VisitedPlace: Identifiable, Codable, Hashable {
    var id: String?
    var title: String
    var notes: String?
    var latitude: Double
    var longitude: Double
    var createdAt: Date
    var visitedAt: Date?
    var photoURL: String?
    var localPhotoFileName: String?
    var address: String?
    var tags: [String]?
    /// 公式サイトや予約ページなど、場所に紐づくリンク
    var linkURL: String?
    var categoryId: String
    var travelPlanId: String?
    var userId: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(id: String? = nil,
         title: String,
         notes: String? = nil,
         latitude: Double = 0,
         longitude: Double = 0,
         createdAt: Date = Date(),
         visitedAt: Date? = nil,
         photoURL: String? = nil,
         localPhotoFileName: String? = nil,
         address: String? = nil,
         linkURL: String? = nil,
         tags: [String]? = nil,
         categoryId: String = "other",
         travelPlanId: String? = nil,
         userId: String? = nil) {
        self.id = id
        self.title = title
        self.notes = notes
        self.latitude = latitude
        self.longitude = longitude
        self.createdAt = createdAt
        self.visitedAt = visitedAt
        self.photoURL = photoURL
        self.localPhotoFileName = localPhotoFileName
        self.address = address
        self.linkURL = linkURL
        self.tags = tags
        self.categoryId = categoryId
        self.travelPlanId = travelPlanId
        self.userId = userId
    }

    init(from plannedPlace: PlannedPlace,
         travelPlanTitle: String,
         travelPlanId: String?,
         visitedDate: Date = Date(),
         notes: String? = nil,
         categoryId: String = "other") {
        self.id = nil
        self.title = travelPlanTitle
        self.notes = notes
        self.latitude = plannedPlace.latitude
        self.longitude = plannedPlace.longitude
        self.createdAt = Date()
        self.visitedAt = visitedDate
        self.photoURL = nil
        self.localPhotoFileName = nil
        self.address = plannedPlace.address
        self.tags = nil
        self.categoryId = categoryId
        self.travelPlanId = travelPlanId
        self.userId = nil
    }
}

// MARK: - Place Category
