import Foundation
import SwiftUI
import Combine
import CoreData
import ImageIO
import UniformTypeIdentifiers

// MARK: - Album Manager
/// アルバムのメタ情報は Core Data（CloudKit 自動同期）で管理し、
/// 写真の実体は Documents に置いてファイル名だけを記録する。
/// これは VisitedPlace の画像と同じ方式。
final class AlbumManager: NSObject, ObservableObject {
    static let shared = AlbumManager()

    @Published var albums: [Album] = []

    private let fileManager = FileManager.default
    private let context: NSManagedObjectContext
    private var fetchedResultsController: NSFetchedResultsController<AlbumEntity>?
    private var currentUserId: String?

    /// 旧バージョンの UserDefaults 保存分を一度だけ Core Data へ移す
    private let legacyAlbumsKey = "SavedAlbums"
    private let migrationDoneKey = "AlbumsMigratedToCoreData_v1"

    /// サムネイルの一辺の最大ピクセル数（グリッド表示用）
    private let thumbnailMaxPixel: CGFloat = 400

    private let thumbnailCache = NSCache<NSString, UIImage>()

    private var albumsDirectory: URL {
        let paths = fileManager.urls(for: .documentDirectory, in: .userDomainMask)
        let documentsDirectory = paths[0]
        let albumsDir = documentsDirectory.appendingPathComponent("Albums")

        if !fileManager.fileExists(atPath: albumsDir.path) {
            try? fileManager.createDirectory(at: albumsDir, withIntermediateDirectories: true)
        }

        return albumsDir
    }

    private override init() {
        self.context = CoreDataManager.shared.viewContext
        super.init()
        thumbnailCache.countLimit = 300
    }

    // MARK: - Setup

    /// ユーザーが確定したタイミングで呼ぶ。二重セットアップは行わない
    func setup(userId: String) {
        guard currentUserId != userId else { return }
        currentUserId = userId

        migrateLegacyAlbumsIfNeeded(userId: userId)
        setupFetchedResultsController(userId: userId)
        initializeDefaultAlbums(userId: userId)
        migrateJapanPhotosIfNeeded(userId: userId)
    }

    private func setupFetchedResultsController(userId: String) {
        let request: NSFetchRequest<AlbumEntity> = AlbumEntity.fetchRequest()
        request.predicate = NSPredicate(format: "userId == %@", userId)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]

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
            updateAlbums()
        } catch {
        }
    }

    private func updateAlbums() {
        mergeDuplicateDefaultAlbums()
        albums = fetchedResultsController?.fetchedObjects?.map { $0.toAlbum() } ?? []
    }

    // MARK: - Migration

    private func migrateLegacyAlbumsIfNeeded(userId: String) {
        // 空データモードでは走らせない。中身は空なのに「移行済み」の印だけが
        // 端末に残り、実データでの移行が二度と走らなくなる
        guard !CoreDataManager.isEmptyDataMode else { return }
        guard !UserDefaults.standard.bool(forKey: migrationDoneKey) else { return }

        // 移行対象がない場合だけ、ここで「済み」にして終える
        guard let data = UserDefaults.standard.data(forKey: legacyAlbumsKey) else {
            UserDefaults.standard.set(true, forKey: migrationDoneKey)
            return
        }

        // デコードに失敗した場合はフラグを立てず、次回の起動でやり直せるようにする
        guard let legacyAlbums = try? JSONDecoder().decode([Album].self, from: data) else {
            return
        }

        guard !legacyAlbums.isEmpty else {
            UserDefaults.standard.set(true, forKey: migrationDoneKey)
            return
        }

        for var album in legacyAlbums {
            album.userId = userId
            // 同じIDが既にある場合は移行済みとみなす
            if (try? AlbumEntity.fetchById(id: album.id, context: context)) != nil {
                continue
            }
            _ = AlbumEntity.create(from: album, context: context)
        }
        // 保存できなければ元データを残し、次の起動でやり直す（4.4.1）
        guard CoreDataManager.shared.saveContext() else { return }

        UserDefaults.standard.set(true, forKey: migrationDoneKey)

        // 移行が済んでから元データを消す（写真ファイルはそのまま使う）
        UserDefaults.standard.removeObject(forKey: legacyAlbumsKey)
    }

    // MARK: - Album Management

    func createAlbum(title: String, type: AlbumType = .custom, travelPlanId: String? = nil, isDefaultAlbum: Bool = false) {
        guard let userId = currentUserId else { return }

        let album = Album(
            title: title,
            coverColor: type.coverColor,
            icon: type.icon,
            travelPlanId: travelPlanId,
            isDefaultAlbum: isDefaultAlbum,
            type: type,
            userId: userId
        )
        _ = AlbumEntity.create(from: album, context: context)
        CoreDataManager.shared.saveContext()
    }

    /// 旅行のアルバムを作る。もうあれば作らない。作った（またはあった）アルバムの id を返す
    @discardableResult
    func createTravelPlanAlbum(from travelPlan: TravelPlan) -> String? {
        guard let userId = currentUserId else { return nil }

        if let planId = travelPlan.id, let existing = albums.first(where: { $0.travelPlanId == planId }) {
            return existing.id
        }

        let album = Album(
            title: travelPlan.title,
            coverColor: Album.resolvedPlanColor(for: travelPlan),
            icon: "airplane.departure",
            travelPlanId: travelPlan.id,
            isDefaultAlbum: false,
            type: .travel,
            userId: userId
        )
        _ = AlbumEntity.create(from: album, context: context)
        CoreDataManager.shared.saveContext()
        return album.id
    }

    /// 保存済みの内容を基に更新するので、古いスナップショットで他の変更を巻き戻さない
    private func mutateAlbum(id: String, _ mutate: (inout Album) -> Void) {
        guard let entity = try? AlbumEntity.fetchById(id: id, context: context) else { return }

        var album = entity.toAlbum()
        mutate(&album)
        album.updatedAt = Date()
        entity.update(from: album)
        CoreDataManager.shared.saveContext()
    }

    /// タイトル・色・アイコンの変更
    func updateAlbumDetails(id: String, title: String? = nil, coverColor: Color? = nil, icon: String? = nil) {
        mutateAlbum(id: id) { album in
            if let title, !title.trimmingCharacters(in: .whitespaces).isEmpty {
                album.title = title
            }
            if let coverColor {
                album.coverColor = coverColor
            }
            if let icon {
                album.icon = icon
            }
        }
    }

    func deleteAlbum(_ album: Album) {
        // 既定アルバムは削除させない
        guard !album.isDefaultAlbum else { return }

        // 共有した旅行のアルバムなら、自分が載せた写真をみんなのアルバムから消し、もう作り直さない（3.8）
        if let planId = album.travelPlanId {
            Task { @MainActor in SharedAlbumSync.shared.didDeleteAlbum(planId: planId) }
        }

        deleteFiles(of: album)

        if let entity = try? AlbumEntity.fetchById(id: album.id, context: context) {
            context.delete(entity)
            CoreDataManager.shared.saveContext()
        }
    }

    /// 旅行計画の削除に追従してアルバムも片付ける
    func deleteAlbums(forTravelPlanId travelPlanId: String) {
        let request: NSFetchRequest<AlbumEntity> = AlbumEntity.fetchRequest()
        request.predicate = NSPredicate(format: "travelPlanId == %@", travelPlanId)

        guard let entities = try? context.fetch(request) else { return }

        for entity in entities {
            deleteFiles(of: entity.toAlbum())
            context.delete(entity)
        }
        CoreDataManager.shared.saveContext()
    }

    /// アカウント削除時に全アルバムと写真を消す
    func deleteAllData(userId: String) {
        let request: NSFetchRequest<AlbumEntity> = AlbumEntity.fetchRequest()
        request.predicate = NSPredicate(format: "userId == %@", userId)

        guard let entities = try? context.fetch(request) else { return }

        for entity in entities {
            deleteFiles(of: entity.toAlbum())
            context.delete(entity)
        }
        CoreDataManager.shared.saveContext()

        thumbnailCache.removeAllObjects()
        currentUserId = nil
        fetchedResultsController = nil
        albums = []
    }

    // MARK: - Photo Management

    func addPhotos(_ images: [UIImage], to albumId: String) {
        guard !images.isEmpty else { return }

        var newFileNames: [String] = []
        for image in images {
            let fileName = "\(albumId)_\(UUID().uuidString).jpg"
            if savePhoto(image, fileName: fileName) {
                newFileNames.append(fileName)
            }
        }

        guard !newFileNames.isEmpty else { return }

        mutateAlbum(id: albumId) { album in
            album.photoFileNames.append(contentsOf: newFileNames)
        }
    }

    func addPhoto(_ image: UIImage, to album: Album) {
        addPhotos([image], to: album.id)
    }

    func removePhoto(fileName: String, from album: Album) {
        removePhotos(fileNames: [fileName], from: album.id)
    }

    /// 複数枚をまとめて削除する（保存は1回で済ませる）
    /// - Parameter propagatesToSharing: 共有した旅行のアルバムなら、共有のほうにも伝える（3.8）。
    ///   共有から外れた写真を手元から外すときは false
    func removePhotos(fileNames: [String], from albumId: String, propagatesToSharing: Bool = true) {
        guard !fileNames.isEmpty else { return }

        if propagatesToSharing, let planId = albums.first(where: { $0.id == albumId })?.travelPlanId {
            Task { @MainActor in SharedAlbumSync.shared.didRemovePhotos(fileNames: fileNames, planId: planId) }
        }

        for fileName in fileNames {
            deletePhotoFile(fileName: fileName)
        }

        let targets = Set(fileNames)
        mutateAlbum(id: albumId) { album in
            album.photoFileNames.removeAll { targets.contains($0) }
        }
    }

    /// 写真の並び替え
    func reorderPhotos(in albumId: String, from source: IndexSet, to destination: Int) {
        mutateAlbum(id: albumId) { album in
            album.photoFileNames.move(fromOffsets: source, toOffset: destination)
        }
    }

    /// 写真を別のアルバムへ移す
    func movePhoto(fileName: String, from sourceAlbumId: String, to destinationAlbumId: String) {
        guard sourceAlbumId != destinationAlbumId else { return }

        mutateAlbum(id: sourceAlbumId) { album in
            album.photoFileNames.removeAll { $0 == fileName }
        }
        mutateAlbum(id: destinationAlbumId) { album in
            album.photoFileNames.append(fileName)
        }
    }

    /// アルバムの写真の枚数。保存したばかりの分も数えるよう、Core Data から読む（評価を頼む判断に使う。3.8）
    func photoCount(albumId: String) -> Int {
        fetchAlbum(id: albumId)?.photoFileNames.count ?? 0
    }

    // MARK: - 共有した旅行のアルバム（3.8、`SharedAlbumSync`）

    /// この端末に写真のファイルがあるか
    func hasPhotoFile(fileName: String) -> Bool {
        fileManager.fileExists(atPath: albumsDirectory.appendingPathComponent(fileName).path)
    }

    /// 同行者が載せた写真を、アルバムの後ろに足す。足せたファイル名を返す
    @discardableResult
    func addReceivedPhotos(_ photos: [(fileName: String, data: Data)], to albumId: String) -> [String] {
        var added: [String] = []
        for photo in photos where writeReceivedPhoto(photo.data, fileName: photo.fileName) {
            added.append(photo.fileName)
        }
        guard !added.isEmpty else { return [] }
        mutateAlbum(id: albumId) { album in
            let existing = Set(album.photoFileNames)
            album.photoFileNames.append(contentsOf: added.filter { !existing.contains($0) })
        }
        return added
    }

    /// 降ろした写真をファイルに書く（アルバムに並んでいるのにファイルが無いときも使う）
    @discardableResult
    func writeReceivedPhoto(_ data: Data, fileName: String) -> Bool {
        let fileURL = albumsDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: fileURL, options: .atomic)
            thumbnailCache.removeObject(forKey: fileName as NSString)
            PhotoSyncService.shared.store(data: data, fileName: fileName, folder: .albums)
            objectWillChange.send()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Photo Loading

    /// 原寸の画像。全画面表示など本当に必要な場面だけで使う
    func loadPhoto(fileName: String) -> UIImage? {
        let fileURL = albumsDirectory.appendingPathComponent(fileName)
        // ファイルが無いときだけ、預けてあるものから書き戻す
        PhotoSyncService.shared.restoreIfMissing(fileName: fileName, folder: .albums)

        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return UIImage(data: data)
    }

    /// グリッド表示用の縮小画像。ImageIO で必要なサイズだけデコードし、結果をキャッシュする
    func thumbnail(fileName: String) -> UIImage? {
        if let cached = thumbnailCache.object(forKey: fileName as NSString) {
            return cached
        }

        let fileURL = albumsDirectory.appendingPathComponent(fileName)
        PhotoSyncService.shared.restoreIfMissing(fileName: fileName, folder: .albums)

        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixel
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let image = UIImage(cgImage: cgImage)
        thumbnailCache.setObject(image, forKey: fileName as NSString)
        return image
    }

    /// 先頭から指定枚数のサムネイルを返す（アルバムカードの表紙用）
    func recentThumbnails(from album: Album, limit: Int = 4) -> [UIImage] {
        Array(album.photoFileNames.suffix(limit)).compactMap { thumbnail(fileName: $0) }
    }

    // MARK: - Photo Files

    private func savePhoto(_ image: UIImage, fileName: String) -> Bool {
        let fileURL = albumsDirectory.appendingPathComponent(fileName)

        guard let data = image.storedPhotoData(compressionQuality: 0.8) else { return false }

        do {
            try data.write(to: fileURL)
            // 書き込めてから預ける。Pro を持っていなければ何もしない
            PhotoSyncService.shared.store(data: data, fileName: fileName, folder: .albums)
            return true
        } catch {
            return false
        }
    }

    private func deletePhotoFile(fileName: String) {
        let fileURL = albumsDirectory.appendingPathComponent(fileName)
        try? fileManager.removeItem(at: fileURL)
        thumbnailCache.removeObject(forKey: fileName as NSString)

        // ローカルに無くても預け先には在りうるので、必ず消しに行く
        PhotoSyncService.shared.remove(fileName: fileName, folder: .albums)
    }

    // 縮小は `UIImage.storedPhotoData()` に移した。
    // アルバム以外の写真（旅行のカバー・場所の写真）も同じ大きさで揃える

    // MARK: - 日本全国フォトマップ
    //
    // フォトマップは種類 `.japan` のアルバム。写真の並びは `photoFileNames` にあり、
    // ファイル名に県を含める（`PhotoMapFiles`）。ファイルは `JapanPhotoManager` が扱う。
    // 詳しくは `docs/設計_フォトマップ.md`

    /// フォトマップの写真を消すときは、`JapanPhotos` のほうのファイルを消す。
    /// 普通のアルバムと同じ消し方をすると、別の場所を探して何も消えない
    private func deleteFiles(of album: Album) {
        for fileName in album.photoFileNames {
            if album.isPhotoMap {
                JapanPhotoManager.shared.removeFile(fileName)
            } else {
                deletePhotoFile(fileName: fileName)
            }
        }
    }

    /// その県に写真を足す。県ごとの上限を超える分は足さない。
    /// 戻り値は足せた枚数
    @discardableResult
    func addJapanPhotos(_ images: [UIImage], prefecture: Prefecture, to albumId: String) -> Int {
        guard let album = albums.first(where: { $0.id == albumId }) ?? fetchAlbum(id: albumId) else { return 0 }

        let room = PhotoMapFiles.remainingSlots(for: prefecture, in: album.photoFileNames)
        let fileNames = images.prefix(room).compactMap {
            JapanPhotoManager.shared.store($0, for: prefecture)
        }
        guard !fileNames.isEmpty else { return 0 }

        mutateAlbum(id: albumId) { album in
            album.photoFileNames.append(contentsOf: fileNames)
        }
        return fileNames.count
    }

    /// 都道府県でも国でも（4.2）。戻り値は足せた枚数
    @discardableResult
    func addPhotoMapPhotos(_ images: [UIImage], area: PhotoMapArea, to albumId: String) -> Int {
        if case .prefecture(let prefecture) = area { return addJapanPhotos(images, prefecture: prefecture, to: albumId) }
        guard let album = albums.first(where: { $0.id == albumId }) ?? fetchAlbum(id: albumId) else { return 0 }
        let room = PhotoMapFiles.remainingSlots(for: area, in: album.photoFileNames)
        let fileNames = images.prefix(room).compactMap { JapanPhotoManager.shared.store($0, area: area) }
        guard !fileNames.isEmpty else { return 0 }
        mutateAlbum(id: albumId) { album in
            album.photoFileNames.append(contentsOf: fileNames)
        }
        return fileNames.count
    }

    func removeJapanPhoto(_ fileName: String, from albumId: String) {
        removeJapanPhotos([fileName], from: albumId)
    }

    /// まとめて消す。アルバムの保存は1回にする（1枚ずつ保存すると同期が枚数ぶん走る）
    func removeJapanPhotos(_ fileNames: [String], from albumId: String) {
        guard !fileNames.isEmpty else { return }
        fileNames.forEach(JapanPhotoManager.shared.removeFile)
        let targets = Set(fileNames)
        mutateAlbum(id: albumId) { album in
            album.photoFileNames.removeAll { targets.contains($0) }
        }
    }

    /// 並びからだけ外す（ファイルは残す）。「元に戻す」のため、外した写真と元の位置を返す（4.2）
    func detachPhotoMapPhotos(_ fileNames: [String], from albumId: String) -> [(fileName: String, index: Int)] {
        guard let album = albums.first(where: { $0.id == albumId }) ?? fetchAlbum(id: albumId) else { return [] }
        let removed = album.photoFileNames.enumerated()
            .filter { fileNames.contains($0.element) }
            .map { (fileName: $0.element, index: $0.offset) }
        guard !removed.isEmpty else { return [] }
        let targets = Set(fileNames)
        mutateAlbum(id: albumId) { album in
            album.photoFileNames.removeAll { targets.contains($0) }
        }
        return removed
    }

    /// 外した写真を、元の位置に戻す
    func reattachPhotoMapPhotos(_ removed: [(fileName: String, index: Int)], to albumId: String) {
        mutateAlbum(id: albumId) { album in
            for entry in removed.sorted(by: { $0.index < $1.index }) where !album.photoFileNames.contains(entry.fileName) {
                album.photoFileNames.insert(entry.fileName, at: min(entry.index, album.photoFileNames.count))
            }
        }
    }

    /// 地図に出す代表写真にする
    func makeJapanCover(_ fileName: String, in albumId: String) {
        mutateAlbum(id: albumId) { album in
            album.photoFileNames = PhotoMapFiles.makingCover(fileName, inArea: album.photoFileNames)
        }
    }

    /// 既定のフォトマップの、写真のある県の数（ウィジェット用）。
    /// アルバムの画面を開いていなくても数えられるよう、Core Data から直接読む
    func defaultPhotoMapPrefectureCount() -> Int {
        var fileNames = fetchDefaultPhotoMap(userId: currentUserId)?.toAlbum().photoFileNames ?? []
        // まだ移し替えていない（アルバムの画面を開いていない）あいだは、2.7 までの一覧も足して数える
        if !UserDefaults.standard.bool(forKey: Self.japanPhotoMigrationKey) {
            fileNames = PhotoMapFiles.mergingLegacy(prefectures: JapanPhotoManager.shared.legacyPrefectures,
                                                    into: fileNames)
        }
        return PhotoMapFiles.prefectureCount(in: fileNames)
    }

    /// 移し替え済みの印。2.7 までの一覧は端末ごとの `UserDefaults` なので、印も端末に1つ
    private static let japanPhotoMigrationKey = "JapanPhotoMapMigrated_v1"

    private func fetchAlbum(id: String) -> Album? {
        (try? AlbumEntity.fetchById(id: id, context: context))?.toAlbum()
    }

    private func fetchDefaultPhotoMap(userId: String?) -> AlbumEntity? {
        let request: NSFetchRequest<AlbumEntity> = AlbumEntity.fetchRequest()
        var format = "albumType == %@ AND isDefaultAlbum == YES"
        var arguments: [Any] = [AlbumType.japan.rawValue]
        if let userId {
            format += " AND userId == %@"
            arguments.append(userId)
        }
        request.predicate = NSPredicate(format: format, argumentArray: arguments)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// 2.7 までの県の一覧（`UserDefaults`）を、既定のフォトマップの並びに移す。1回だけ。
    ///
    /// ファイルは動かさない（`tokyo.jpg` のまま並びに入れる）。
    /// 既定のフォトマップに写真が既にあれば足し合わせる（`PhotoMapFiles.mergingLegacy`）
    private func migrateJapanPhotosIfNeeded(userId: String) {
        let doneKey = Self.japanPhotoMigrationKey
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }

        let legacy = JapanPhotoManager.shared.legacyPrefectures
        guard !legacy.isEmpty else {
            UserDefaults.standard.set(true, forKey: doneKey)
            return
        }
        guard let entity = fetchDefaultPhotoMap(userId: userId), let albumId = entity.id else { return }

        mutateAlbum(id: albumId) { album in
            album.photoFileNames = PhotoMapFiles.mergingLegacy(prefectures: legacy, into: album.photoFileNames)
        }
        UserDefaults.standard.set(true, forKey: doneKey)
    }

    // MARK: - Default Albums

    /// 同じ種類の既定のアルバムが2つ以上あれば、1つにまとめる（4.4.1）。
    ///
    /// 機種変更や入れ直しの直後は、前のアルバムが iCloud から届く前に既定のフォトマップを作ってしまい、
    /// 届いたあとに2つ並んでいた（既定のアルバムは消せないので、直しようもなかった）。
    /// いちばん古いものを残し、ほかの写真は足し合わせる。写真のファイルは消さない
    private func mergeDuplicateDefaultAlbums() {
        let entities = fetchedResultsController?.fetchedObjects ?? []
        guard let merge = Self.duplicateDefaultMerge(entities.map { $0.toAlbum() }) else { return }
        for album in merge.kept {
            entities.first { $0.id == album.id }?.update(from: album)
        }
        for id in merge.removedIds {
            entities.filter { $0.id == id }.forEach(context.delete)
        }
        CoreDataManager.shared.saveContext()
    }

    /// 残すアルバム（写真を足し合わせた姿。変わったものだけ）と、消すアルバム。二重が無ければ nil。
    /// 2台で同時に動いても同じ答えになるよう、並びは作った時刻と id だけで決める
    static func duplicateDefaultMerge(_ albums: [Album]) -> (kept: [Album], removedIds: [String])? {
        var kept: [Album] = []
        var removedIds: [String] = []
        for (_, group) in Dictionary(grouping: albums.filter(\.isDefaultAlbum), by: \.type) where group.count > 1 {
            let sorted = group.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
            var keeper = sorted[0]
            for other in sorted.dropFirst() where other.id != keeper.id {
                let existing = Set(keeper.photoFileNames)
                keeper.photoFileNames += other.photoFileNames.filter { !existing.contains($0) }
                removedIds.append(other.id)
            }
            if keeper.photoFileNames != sorted[0].photoFileNames {
                keeper.updatedAt = Date()
                kept.append(keeper)
            }
        }
        return removedIds.isEmpty ? nil : (kept, removedIds)
    }

    private func initializeDefaultAlbums(userId: String) {
        // 種別で判定するのでタイトルを変更されても重複作成されない。
        // 国の地図はその人の国のもの（日本語の人はこれまでどおり日本地図。韓国語の人は韓国地図、アメリカの人はアメリカ地図。4.2）
        let home = AlbumType.homeMap
        guard !albums.contains(where: { $0.type == home }) else { return }
        createAlbum(title: home.title, type: home, isDefaultAlbum: true)
    }
}

// MARK: - NSFetchedResultsControllerDelegate

extension AlbumManager: NSFetchedResultsControllerDelegate {
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        DispatchQueue.main.async {
            self.updateAlbums()
        }
    }
}
