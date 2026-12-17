import Testing
import CoreLocation
@testable import GoTravel

/// Google マップへは場所の名前で渡す（座標だけだと、施設から少しずれた点に案内される）
struct MapNavigatorTests {

    private let yomiuriland = CLLocationCoordinate2D(latitude: 35.6249, longitude: 139.5175)

    @Test("アプリには名前と、その近くで探すための中心を渡す")
    func appUsesNameAndCenter() throws {
        let url = try #require(MapNavigator.googleMapsURL(
            for: MapDestination(name: "よみうりランド", coordinate: yomiuriland), appInstalled: true))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.scheme == "comgooglemaps")
        #expect(items.first { $0.name == "daddr" }?.value == "よみうりランド")
        #expect(items.first { $0.name == "center" }?.value == "35.6249,139.5175")
    }

    @Test("ブラウザ版も名前で開く")
    func webUsesName() throws {
        let url = try #require(MapNavigator.googleMapsURL(
            for: MapDestination(name: "よみうりランド", coordinate: yomiuriland), appInstalled: false))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.host == "www.google.com")
        #expect(items.first { $0.name == "destination" }?.value == "よみうりランド")
    }

    @Test("名前が無ければ座標で開く")
    func fallsBackToCoordinate() throws {
        let url = try #require(MapNavigator.googleMapsURL(
            for: MapDestination(name: "  ", coordinate: yomiuriland), appInstalled: true))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "daddr" }?.value == "35.6249,139.5175")
    }

    @Test("名前の「+」は空白にならない")
    func keepsPlus() throws {
        let url = try #require(MapNavigator.googleMapsURL(
            for: MapDestination(name: "A+B ホテル", coordinate: yomiuriland), appInstalled: false))
        #expect(url.absoluteString.contains("A%2BB"))
    }

    @Test("場所のページ（3.8）：アプリでは名前で探し、近くの座標を添える。ブラウザ版も名前で探す")
    func placePage() throws {
        let destination = MapDestination(name: "よみうりランド", coordinate: yomiuriland)
        let app = try #require(MapNavigator.googlePlaceURL(for: destination, appInstalled: true))
        let appItems = try #require(URLComponents(url: app, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(app.scheme == "comgooglemaps")
        #expect(appItems.first { $0.name == "q" }?.value == "よみうりランド")
        #expect(appItems.first { $0.name == "center" }?.value == "35.6249,139.5175")

        let web = try #require(MapNavigator.googlePlaceURL(for: destination, appInstalled: false))
        let webItems = try #require(URLComponents(url: web, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(web.absoluteString.hasPrefix("https://www.google.com/maps/search/?api=1"))
        #expect(webItems.first { $0.name == "query" }?.value == "よみうりランド")

        let unnamed = try #require(MapNavigator.googlePlaceURL(
            for: MapDestination(name: " ", coordinate: yomiuriland), appInstalled: false))
        #expect(URLComponents(url: unnamed, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "query" }?.value == "35.6249,139.5175")
    }

    // MARK: - NAVER Map（4.4）

    private let gyeongbokgung = CLLocationCoordinate2D(latitude: 37.5796, longitude: 126.977)

    @Test("NAVER Map には公共交通の経路で、座標と名前と呼び出し元を渡す")
    func naverRoute() throws {
        let url = try #require(MapNavigator.naverRouteURL(
            for: MapDestination(name: "경복궁 A+B", coordinate: gyeongbokgung), appInstalled: true, appName: "com.example.app"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = try #require(components.queryItems)
        #expect(url.scheme == "nmap")
        #expect(url.host == "route")
        #expect(url.path == "/public")
        #expect(items.first { $0.name == "dlat" }?.value == "37.5796")
        #expect(items.first { $0.name == "dlng" }?.value == "126.977")
        #expect(items.first { $0.name == "dname" }?.value == "경복궁 A+B")
        #expect(items.first { $0.name == "appname" }?.value == "com.example.app")
    }

    @Test("NAVER Map が入っていなければ App Store を開く")
    func naverFallsBackToAppStore() {
        let destination = MapDestination(name: "경복궁", coordinate: gyeongbokgung)
        #expect(MapNavigator.naverRouteURL(for: destination, appInstalled: false) == MapNavigator.naverMapAppStoreURL)
        #expect(MapNavigator.naverPlaceURL(for: destination, appInstalled: false) == MapNavigator.naverMapAppStoreURL)
    }

    @Test("NAVER Map の場所のページは座標と名前で開き、Apple マップのときは iOS の場所カードのまま")
    func naverPlace() throws {
        let destination = MapDestination(name: "경복궁", coordinate: gyeongbokgung)
        let url = try #require(MapNavigator.naverPlaceURL(for: destination, appInstalled: true, appName: "com.example.app"))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.host == "place")
        #expect(items.first { $0.name == "name" }?.value == "경복궁")
        #expect(items.first { $0.name == "lat" }?.value == "37.5796")
        #expect(MapNavigator.placeURL(for: destination, in: .apple) == nil)
        #expect(MapApp.allCases.contains(.naver))
    }

    @Test("「毎回選ぶ」で NAVER Map を出すのは、入っているときか行き先が韓国のとき")
    func offersNaver() {
        let seoul = MapDestination(name: "경복궁", coordinate: gyeongbokgung)
        let busan = MapDestination(name: "海雲台", coordinate: CLLocationCoordinate2D(latitude: 35.1587, longitude: 129.1604))
        let jeju = MapDestination(name: "済州", coordinate: CLLocationCoordinate2D(latitude: 33.4996, longitude: 126.5312))
        let tokyo = MapDestination(name: "よみうりランド", coordinate: yomiuriland)
        let fukuoka = MapDestination(name: "博多", coordinate: CLLocationCoordinate2D(latitude: 33.5902, longitude: 130.4207))
        let tsushima = MapDestination(name: "厳原", coordinate: CLLocationCoordinate2D(latitude: 34.2, longitude: 129.29))
        #expect(MapNavigator.offersNaver(for: seoul, installed: false))
        #expect(MapNavigator.offersNaver(for: busan, installed: false))
        #expect(MapNavigator.offersNaver(for: jeju, installed: false))
        #expect(!MapNavigator.offersNaver(for: tokyo, installed: false))
        #expect(!MapNavigator.offersNaver(for: fukuoka, installed: false))
        #expect(!MapNavigator.offersNaver(for: tsushima, installed: false))
        #expect(MapNavigator.offersNaver(for: tokyo, installed: true))
    }
}
