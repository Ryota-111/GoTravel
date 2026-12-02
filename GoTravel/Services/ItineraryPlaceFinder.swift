import MapKit

/// 旅程の文章の「場所：首里城公園」を、地図（Apple マップの検索）で探して座標にする（4.0）。
///
/// 旅行の行き先の近く（100km 以内）を優先して探す。見つからない場所は座標なし（名前だけ）で入れる。
/// 送るのは場所の名前だけ（予定の検索と同じ Apple マップの検索）。予定の中身や日にちは送らない
enum ItineraryPlaceFinder {

    /// 行き先からこれより遠い候補は、同じ名前の別の場所とみなす
    static let maxDistance: CLLocationDistance = 100_000

    /// 予定の id ごとの座標。同じ場所の名前は1回だけ探す
    static func coordinates(for items: [ItineraryDraftItem], near plan: TravelPlan) async -> [String: PlaceCoordinate] {
        let center = plan.latitude.flatMap { lat in plan.longitude.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } }
        var found: [String: PlaceCoordinate?] = [:]
        var result: [String: PlaceCoordinate] = [:]
        for item in items {
            guard let name = item.location?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            if found[name] == nil {
                found[name] = .some(await search(name, near: center))
            }
            if let point = found[name] ?? nil { result[item.id] = point }
        }
        return result
    }

    private static func search(_ name: String, near center: CLLocationCoordinate2D?) async -> PlaceCoordinate? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        if let center {
            request.region = MKCoordinateRegion(center: center, latitudinalMeters: maxDistance * 2, longitudinalMeters: maxDistance * 2)
        }
        guard let items = try? await MKLocalSearch(request: request).start().mapItems, !items.isEmpty else { return nil }
        let candidates = items.map(\.placemark.coordinate)
        let chosen: CLLocationCoordinate2D?
        if let center {
            let origin = CLLocation(latitude: center.latitude, longitude: center.longitude)
            chosen = candidates.first { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: origin) <= maxDistance }
        } else {
            chosen = candidates.first
        }
        return chosen.map { PlaceCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
    }
}
