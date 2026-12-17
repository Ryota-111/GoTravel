import Foundation
import SwiftUI
import MapKit
import UIKit

/// 経路案内に使う地図アプリ
enum MapApp: String, CaseIterable, Identifiable {
    /// 案内のたびに選ぶ
    case ask
    case apple
    case google
    /// NAVER Map（4.4。ご要望から）。韓国では Google マップの案内が使えず、NAVER Map が多く使われている
    case naver

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ask: return String(localized: "毎回選ぶ")
        case .apple: return String(localized: "Apple マップ")
        case .google: return String(localized: "Google マップ")
        case .naver: return String(localized: "NAVER Map")
        }
    }
}

/// 経路案内の行き先
struct MapDestination: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D

    init(name: String, coordinate: CLLocationCoordinate2D) {
        self.name = name
        self.coordinate = coordinate
    }

    /// 場所の検索結果から
    init(_ mapItem: MKMapItem) {
        self.init(name: mapItem.name ?? "", coordinate: mapItem.placemark.coordinate)
    }

    static func == (lhs: MapDestination, rhs: MapDestination) -> Bool {
        lhs.id == rhs.id
    }
}

/// 地図アプリで経路案内を開く。
///
/// 以前は画面ごとに作りがばらばらで、Apple マップしか開けない画面と、
/// Google マップのアプリが入っていないと押しても何も起きない画面があった。
/// 「Google マップだとホテルやお店のページがそのまま見られる」との要望を受けて、
/// どの画面からでも同じアプリで開けるようにここへ寄せた
enum MapNavigator {
    static let preferenceKey = "preferredMapApp"

    /// プロフィールで選んだアプリ。選んでいなければ毎回選ぶ
    static var preference: MapApp {
        UserDefaults.standard.string(forKey: preferenceKey).flatMap(MapApp.init(rawValue:)) ?? .ask
    }

    /// Info.plist の `LSApplicationQueriesSchemes` に `comgooglemaps` が要る
    static var isGoogleMapsInstalled: Bool {
        guard let url = URL(string: "comgooglemaps://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    /// Info.plist の `LSApplicationQueriesSchemes` に `nmap` が要る
    static var isNaverMapInstalled: Bool {
        guard let url = URL(string: "nmap://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    /// 行き先が韓国の中か（おおよその範囲。済州島・鬱陵島を含み、対馬は外す）
    static func isInKorea(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let lat = coordinate.latitude, lng = coordinate.longitude
        let tsushima = (33.9...34.75).contains(lat) && (129.15...129.55).contains(lng)
        let mainland = (33.9...38.7).contains(lat) && (124.5...129.6).contains(lng) && !tsushima
        let jeju = (33.1...33.6).contains(lat) && (126.1...127.0).contains(lng)
        let ulleung = (37.2...37.6).contains(lat) && (130.7...131.95).contains(lng)
        return mainland || jeju || ulleung
    }

    /// 「毎回選ぶ」のときに NAVER Map を並べるか。アプリが入っているか、行き先が韓国のとき
    static func offersNaver(for destination: MapDestination, installed: Bool) -> Bool {
        installed || isInKorea(destination.coordinate)
    }

    /// NAVER Map の App Store のページ（アプリが無いとき。NAVER の案内と同じく、ブラウザ版ではなくこちらを開く）
    static let naverMapAppStoreURL = URL(string: "https://apps.apple.com/app/id311867728")!

    /// NAVER Map で経路案内を開く URL（4.4）。アプリが無ければ App Store。
    ///
    /// 韓国を旅行するときは地下鉄やバスで回ることが多いので、公共交通の経路にする（Google マップは車のまま）。
    /// 行き先は座標と名前で渡す。`appname` は NAVER の決まりで、呼び出したアプリの Bundle ID を入れる
    static func naverRouteURL(for destination: MapDestination, appInstalled: Bool,
                              appName: String = Bundle.main.bundleIdentifier ?? "Travory") -> URL? {
        guard appInstalled else { return naverMapAppStoreURL }
        var components = URLComponents(string: "nmap://route/public")!
        let name = destination.name.trimmingCharacters(in: .whitespacesAndNewlines)
        components.queryItems = [
            URLQueryItem(name: "dlat", value: "\(destination.coordinate.latitude)"),
            URLQueryItem(name: "dlng", value: "\(destination.coordinate.longitude)"),
            URLQueryItem(name: "dname", value: name.isEmpty ? nil : name),
            URLQueryItem(name: "appname", value: appName),
        ].filter { $0.value != nil }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// NAVER Map で、その場所を開く URL（4.4）。アプリが無ければ App Store
    static func naverPlaceURL(for destination: MapDestination, appInstalled: Bool,
                              appName: String = Bundle.main.bundleIdentifier ?? "Travory") -> URL? {
        guard appInstalled else { return naverMapAppStoreURL }
        var components = URLComponents(string: "nmap://place")!
        let name = destination.name.trimmingCharacters(in: .whitespacesAndNewlines)
        components.queryItems = [
            URLQueryItem(name: "lat", value: "\(destination.coordinate.latitude)"),
            URLQueryItem(name: "lng", value: "\(destination.coordinate.longitude)"),
            URLQueryItem(name: "name", value: name.isEmpty ? String(localized: "目的地") : name),
            URLQueryItem(name: "appname", value: appName),
        ]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// 経路案内のアプリで、その場所のページを開く URL。Google マップと NAVER Map のときだけ（ほかは nil で、iOS の場所カード）
    static func placeURL(for destination: MapDestination, in app: MapApp) -> URL? {
        switch app {
        case .google: return googlePlaceURL(for: destination, appInstalled: isGoogleMapsInstalled)
        case .naver: return naverPlaceURL(for: destination, appInstalled: isNaverMapInstalled)
        case .ask, .apple: return nil
        }
    }

    static func open(_ destination: MapDestination, in app: MapApp) {
        switch app {
        case .ask, .apple:
            let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: destination.coordinate))
            mapItem.name = destination.name
            mapItem.openInMaps(launchOptions: [
                MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
            ])

        case .google:
            if let url = googleMapsURL(for: destination, appInstalled: isGoogleMapsInstalled) {
                UIApplication.shared.open(url)
            }

        case .naver:
            if let url = naverRouteURL(for: destination, appInstalled: isNaverMapInstalled) {
                UIApplication.shared.open(url)
            }
        }
    }

    /// Google マップで開く URL。アプリが無ければブラウザ版。
    ///
    /// 行き先は場所の名前で渡し、Google マップ側で施設を引かせる（3.3）。
    /// 座標だけを渡すと、Apple マップの座標の点（施設の真ん中など）への経路になり、
    /// 「よみうりランドから少しずれたところに飛ぶ」とご報告をいただいた。
    /// アプリには `center` も渡し、同じ名前の別の店ではなく、その場所の近くで探させる。
    /// 名前が無いときは、これまでどおり座標で開く
    static func googleMapsURL(for destination: MapDestination, appInstalled: Bool) -> URL? {
        let latitude = destination.coordinate.latitude
        let longitude = destination.coordinate.longitude
        let coordinate = "\(latitude),\(longitude)"
        let name = destination.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = name.isEmpty ? coordinate : name

        var components: URLComponents
        if appInstalled {
            components = URLComponents(string: "comgooglemaps://")!
            components.queryItems = [
                URLQueryItem(name: "daddr", value: target),
                URLQueryItem(name: "center", value: coordinate),
                URLQueryItem(name: "directionsmode", value: "driving")
            ]
        } else {
            // 以前はアプリ用の URL だけを開いていたため、入っていないと何も起きなかった
            components = URLComponents(string: "https://www.google.com/maps/dir/")!
            components.queryItems = [
                URLQueryItem(name: "api", value: "1"),
                URLQueryItem(name: "destination", value: target),
                URLQueryItem(name: "travelmode", value: "driving")
            ]
        }
        // URLComponents は「+」をそのまま残し、空白と読まれてしまう（「A+B ホテル」など）
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// Google マップで、その場所のページ（口コミや営業時間）を開く URL（3.8）。アプリが無ければブラウザ版。
    ///
    /// 経路案内を Google マップにしている人が、予定の場所を押すと Apple の場所のカードが開いていた。
    /// 「地図を Google マップと紐づけてほしい」というご要望から。案内と同じく名前で探し、近くの座標を添える
    static func googlePlaceURL(for destination: MapDestination, appInstalled: Bool) -> URL? {
        let coordinate = "\(destination.coordinate.latitude),\(destination.coordinate.longitude)"
        let name = destination.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = name.isEmpty ? coordinate : name

        var components: URLComponents
        if appInstalled {
            components = URLComponents(string: "comgooglemaps://")!
            components.queryItems = [
                URLQueryItem(name: "q", value: target),
                URLQueryItem(name: "center", value: coordinate)
            ]
        } else {
            components = URLComponents(string: "https://www.google.com/maps/search/")!
            components.queryItems = [
                URLQueryItem(name: "api", value: "1"),
                URLQueryItem(name: "query", value: target)
            ]
        }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}

// MARK: - 画面に付ける

extension View {
    /// 経路案内を受け持つ。`destination` に行き先を入れると案内が始まる。
    ///
    /// 設定が「毎回選ぶ」のときだけ、どのアプリで開くかを聞く。
    /// 決めてあればそのアプリをすぐ開く
    func mapNavigation(_ destination: Binding<MapDestination?>) -> some View {
        modifier(MapNavigationModifier(destination: destination))
    }
}

private struct MapNavigationModifier: ViewModifier {
    @Binding var destination: MapDestination?
    @AppStorage(MapNavigator.preferenceKey) private var preference: String = MapApp.ask.rawValue

    private var asksEveryTime: Bool {
        (MapApp(rawValue: preference) ?? .ask) == .ask
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: destination) { _, newValue in
                guard let newValue, !asksEveryTime else { return }
                MapNavigator.open(newValue, in: MapNavigator.preference)
                destination = nil
            }
            .confirmationDialog(
                destination?.name ?? "",
                isPresented: Binding(
                    get: { destination != nil && asksEveryTime },
                    set: { if !$0 { destination = nil } }
                ),
                titleVisibility: .visible,
                presenting: destination
            ) { target in
                Button("Apple マップで案内") { MapNavigator.open(target, in: .apple) }
                Button("Google マップで案内") { MapNavigator.open(target, in: .google) }
                // NAVER Map は、入れている人と、行き先が韓国のときに出す（多くの人には使わない選択肢なので）
                if MapNavigator.offersNaver(for: target, installed: MapNavigator.isNaverMapInstalled) {
                    Button("NAVER Map で案内") { MapNavigator.open(target, in: .naver) }
                }
                Button("キャンセル", role: .cancel) {}
            } message: { _ in
                Text("案内するアプリを選択してください。いつも使うアプリは、プロフィールの「経路案内のアプリ」で決めておけます。")
            }
    }
}
