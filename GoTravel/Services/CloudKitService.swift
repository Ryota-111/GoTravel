import Foundation
import CloudKit
import SwiftUI
import os

// MARK: - CloudKit Service
final class CloudKitService {

    // MARK: - Properties
    static let shared = CloudKitService()

    private let container: CKContainer
    private let publicDatabase: CKDatabase
    private let privateDatabase: CKDatabase

    // MARK: - Initialization
    private init() {
        // iCloud.com.gmail.taismryotasis.Travory コンテナを使用
        container = CKContainer(identifier: "iCloud.com.gmail.taismryotasis.Travory")
        publicDatabase = container.publicCloudDatabase
        privateDatabase = container.privateCloudDatabase
    }

    // MARK: - Account Status
    /// iCloudアカウントの状態を確認
    func checkAccountStatus() async throws -> CKAccountStatus {
        return try await container.accountStatus()
    }

    /// iCloudにサインインしているか確認
    func isICloudAvailable() async -> Bool {
        do {
            let status = try await checkAccountStatus()
            return status == .available
        } catch {
            return false
        }
    }

    // MARK: - Basic CRUD Operations

    /// レコードを保存
    func save(_ record: CKRecord) async throws -> CKRecord {

        do {
            let savedRecord = try await privateDatabase.save(record)
            return savedRecord
        } catch {
            throw error
        }
    }

    /// 複数のレコードを保存
    func saveRecords(_ records: [CKRecord]) async throws -> [CKRecord] {
        let (savedRecords, _) = try await privateDatabase.modifyRecords(saving: records, deleting: [])
        return savedRecords.compactMap { try? $0.value.get() }
    }

    /// レコードを取得
    func fetch(recordID: CKRecord.ID) async throws -> CKRecord {
        return try await privateDatabase.record(for: recordID)
    }

    /// クエリでレコードを検索
    func query(recordType: String, predicate: NSPredicate = NSPredicate(value: true), sortDescriptors: [NSSortDescriptor] = []) async throws -> [CKRecord] {
        let query = CKQuery(recordType: recordType, predicate: predicate)
        query.sortDescriptors = sortDescriptors

        let (results, _) = try await privateDatabase.records(matching: query)
        return results.compactMap { try? $0.1.get() }
    }

    /// 全レコードを取得（index不要）
    func fetchAllRecords(recordType: String) async throws -> [CKRecord] {
        var allRecords: [CKRecord] = []
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        let operation = CKQueryOperation(query: query)
        operation.resultsLimit = CKQueryOperation.maximumResults

        return try await withCheckedThrowingContinuation { continuation in
            operation.recordMatchedBlock = { recordID, result in
                if case .success(let record) = result {
                    allRecords.append(record)
                }
            }

            operation.queryResultBlock = { result in
                switch result {
                case .success(_):
                    continuation.resume(returning: allRecords)
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            privateDatabase.add(operation)
        }
    }

    /// レコードを削除
    func delete(recordID: CKRecord.ID) async throws {
        _ = try await privateDatabase.deleteRecord(withID: recordID)
    }

    /// 複数のレコードを削除
    func deleteRecords(recordIDs: [CKRecord.ID]) async throws {
        let (_, deletedIDs) = try await privateDatabase.modifyRecords(saving: [], deleting: recordIDs)
        _ = deletedIDs.compactMap { try? $0.value.get() }
    }

    // MARK: - Asset Operations

    /// 画像をCKAssetとして保存
    func saveImage(_ image: UIImage, recordType: String, recordName: String) async throws -> CKRecord {
        guard let imageData = image.jpegData(compressionQuality: 0.8) else {
            throw CloudKitError.invalidImageData
        }

        // 一時ファイルに保存
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try imageData.write(to: tempURL)

        let asset = CKAsset(fileURL: tempURL)
        let recordID = CKRecord.ID(recordName: recordName)
        let record = CKRecord(recordType: recordType, recordID: recordID)
        record["image"] = asset

        let savedRecord = try await save(record)

        // 一時ファイルを削除
        try? FileManager.default.removeItem(at: tempURL)

        return savedRecord
    }

    /// CKAssetから画像を取得
    func fetchImage(from record: CKRecord, key: String = "image") async throws -> UIImage? {
        guard let asset = record[key] as? CKAsset,
              let fileURL = asset.fileURL,
              let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return UIImage(data: data)
    }

    // MARK: - Subscription (リアルタイム更新)

    /// サブスクリプションを作成してリアルタイム更新を受け取る
    func createSubscription(recordType: String, predicate: NSPredicate = NSPredicate(value: true)) async throws {
        let subscription = CKQuerySubscription(
            recordType: recordType,
            predicate: predicate,
            subscriptionID: "\(recordType)Subscription",
            options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion]
        )

        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        subscription.notificationInfo = notificationInfo

        _ = try await privateDatabase.save(subscription)
    }

    /// サブスクリプションを削除
    func deleteSubscription(subscriptionID: String) async throws {
        _ = try await privateDatabase.deleteSubscription(withID: subscriptionID)
    }

    // MARK: - VisitedPlace Operations

    /// VisitedPlaceをCloudKitに保存（画像付き）
    func saveVisitedPlace(_ place: VisitedPlace, userId: String, image: UIImage? = nil) async throws -> VisitedPlace {

        let recordName = place.id ?? UUID().uuidString

        let recordID = CKRecord.ID(recordName: recordName)

        // 既存のレコードを取得してから更新、存在しない場合は新規作成
        let record: CKRecord
        if place.id != nil {
            // 既存レコードの取得を試みる
            do {
                record = try await privateDatabase.record(for: recordID)
            } catch {
                // レコードが存在しない場合は新規作成
                record = CKRecord(recordType: "VisitedPlace", recordID: recordID)
            }
        } else {
            // idがnilの場合は新規作成
            record = CKRecord(recordType: "VisitedPlace", recordID: recordID)
        }

        // Required fields
        record["userId"] = userId
        record["title"] = place.title
        record["latitude"] = place.latitude
        record["longitude"] = place.longitude
        record["createdAt"] = place.createdAt

        // Optional fields
        if let notes = place.notes {
            record["notes"] = notes
        }
        if let visitedAt = place.visitedAt {
            record["visitedDate"] = visitedAt
        }
        if let tags = place.tags, !tags.isEmpty {
            record["tags"] = tags
        }
        if let address = place.address {
            record["address"] = address
        }
        if let travelPlanId = place.travelPlanId {
            record["travelPlanId"] = travelPlanId
        }

        record["category"] = place.categoryId

        // 画像ファイル名（ローカルファイル名を保持）
        if let fileName = place.localPhotoFileName {
            record["imageFileNames"] = [fileName]
        }

        // 画像をCKAssetとして保存
        var tempURL: URL?
        if let image = image {
            guard let imageData = image.jpegData(compressionQuality: 0.8) else {
                throw CloudKitError.invalidImageData
            }

            _ = Double(imageData.count) / 1024.0 / 1024.0

            // 一時ファイルに保存
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
            try imageData.write(to: url)
            tempURL = url

            let asset = CKAsset(fileURL: url)
            record["image"] = asset
        }

        // レコードを保存（CloudKitが一時ファイルをアップロード）
        let savedRecord = try await save(record)

        // アップロード完了後に一時ファイルを削除
        if let tempURL = tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }

        // 保存されたレコードからVisitedPlaceを再構築
        var updatedPlace = place
        updatedPlace.id = savedRecord.recordID.recordName
        updatedPlace.userId = userId

        return updatedPlace
    }

    /// ユーザーのVisitedPlaceを全て取得（画像付き）
    func fetchVisitedPlaces(userId: String) async throws -> [(place: VisitedPlace, image: UIImage?)] {
        let predicate = NSPredicate(format: "userId == %@", userId)
        let records = try await query(recordType: "VisitedPlace", predicate: predicate)

        var results: [(place: VisitedPlace, image: UIImage?)] = []

        for record in records {
            if let place = parseVisitedPlace(from: record) {
                let image = try? await fetchImage(from: record, key: "image")
                results.append((place: place, image: image))
            }
        }

        return results
    }

    /// VisitedPlaceの画像のみを取得
    func fetchVisitedPlaceImage(placeId: String) async throws -> UIImage? {
        let recordID = CKRecord.ID(recordName: placeId)
        let record = try await fetch(recordID: recordID)
        return try await fetchImage(from: record, key: "image")
    }

    /// VisitedPlaceを削除
    func deleteVisitedPlace(placeId: String) async throws {
        let recordID = CKRecord.ID(recordName: placeId)
        try await delete(recordID: recordID)
    }

    /// CKRecordからVisitedPlaceをパース
    private func parseVisitedPlace(from record: CKRecord) -> VisitedPlace? {
        guard let userId = record["userId"] as? String,
              let title = record["title"] as? String,
              let latitude = record["latitude"] as? Double,
              let longitude = record["longitude"] as? Double,
              let createdAt = record["createdAt"] as? Date else {
            return nil
        }

        let notes = record["notes"] as? String
        let visitedAt = record["visitedDate"] as? Date
        let tags = record["tags"] as? [String]
        let address = record["address"] as? String
        let travelPlanId = record["travelPlanId"] as? String
        let categoryId = record["category"] as? String ?? "other"

        // 画像ファイル名（配列の最初の要素を取得）
        let imageFileNames = record["imageFileNames"] as? [String]
        let localPhotoFileName = imageFileNames?.first

        return VisitedPlace(
            id: record.recordID.recordName,
            title: title,
            notes: notes,
            latitude: latitude,
            longitude: longitude,
            createdAt: createdAt,
            visitedAt: visitedAt,
            photoURL: nil,
            localPhotoFileName: localPhotoFileName,
            address: address,
            tags: tags,
            categoryId: categoryId,
            travelPlanId: travelPlanId,
            userId: userId
        )
    }

    // MARK: - Plan Operations

    /// PlanをCloudKitに保存
    func savePlan(_ plan: Plan, userId: String) async throws -> Plan {

        let recordID = CKRecord.ID(recordName: plan.id)

        // 既存のレコードを取得してから更新、存在しない場合は新規作成
        let record: CKRecord
        do {
            record = try await privateDatabase.record(for: recordID)
        } catch {
            record = CKRecord(recordType: "Plan", recordID: recordID)
        }

        // Required fields
        record["userId"] = userId
        record["title"] = plan.title
        record["startDate"] = plan.startDate
        record["endDate"] = plan.endDate
        record["createdAt"] = plan.createdAt
        record["planType"] = plan.planType.rawValue

        // Optional fields
        if let cardColorHex = plan.cardColorHex {
            record["cardColorHex"] = cardColorHex
        }
        if let localImageFileName = plan.localImageFileName {
            record["localImageFileName"] = localImageFileName
        }
        if let time = plan.time {
            record["time"] = time
        }
        if let description = plan.description {
            record["description"] = description
        }
        if let linkURL = plan.linkURL {
            record["linkURL"] = linkURL
        }

        // JSON fields
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        // places を JSON文字列に変換
        if let placesData = try? encoder.encode(plan.places),
           let placesJSON = String(data: placesData, encoding: .utf8) {
            record["placesJSON"] = placesJSON
        }

        // scheduleItems を JSON文字列に変換
        if let scheduleItemsData = try? encoder.encode(plan.scheduleItems),
           let scheduleItemsJSON = String(data: scheduleItemsData, encoding: .utf8) {
            record["scheduleItemsJSON"] = scheduleItemsJSON
        }

        _ = try await save(record)

        // 保存されたレコードからPlanを再構築
        var updatedPlan = plan
        updatedPlan.userId = userId

        return updatedPlan
    }

    /// ユーザーのPlanを全て取得
    func fetchPlans(userId: String) async throws -> [Plan] {
        let predicate = NSPredicate(format: "userId == %@", userId)
        let records = try await query(recordType: "Plan", predicate: predicate)

        return records.compactMap { record -> Plan? in
            parsePlan(from: record)
        }
    }

    /// Planを削除
    func deletePlan(planId: String) async throws {
        let recordID = CKRecord.ID(recordName: planId)
        try await delete(recordID: recordID)
    }

    /// CKRecordからPlanをパース
    private func parsePlan(from record: CKRecord) -> Plan? {
        guard let userId = record["userId"] as? String,
              let title = record["title"] as? String,
              let startDate = record["startDate"] as? Date,
              let endDate = record["endDate"] as? Date,
              let createdAt = record["createdAt"] as? Date,
              let planTypeRaw = record["planType"] as? String,
              let planType = PlanType(rawValue: planTypeRaw) else {
            return nil
        }

        let cardColorHex = record["cardColorHex"] as? String
        let localImageFileName = record["localImageFileName"] as? String
        let time = record["time"] as? Date
        let description = record["description"] as? String
        let linkURL = record["linkURL"] as? String

        // JSON fields をパース
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var places: [PlannedPlace] = []
        if let placesJSON = record["placesJSON"] as? String,
           let placesData = placesJSON.data(using: .utf8),
           let decodedPlaces = try? decoder.decode([PlannedPlace].self, from: placesData) {
            places = decodedPlaces
        }

        var scheduleItems: [PlanScheduleItem] = []
        if let scheduleItemsJSON = record["scheduleItemsJSON"] as? String,
           let scheduleItemsData = scheduleItemsJSON.data(using: .utf8),
           let decodedItems = try? decoder.decode([PlanScheduleItem].self, from: scheduleItemsData) {
            scheduleItems = decodedItems
        }

        return Plan(
            id: record.recordID.recordName,
            title: title,
            startDate: startDate,
            endDate: endDate,
            places: places,
            cardColor: cardColorHex.flatMap { Color(hex: $0) },
            localImageFileName: localImageFileName,
            userId: userId,
            createdAt: createdAt,
            planType: planType,
            time: time,
            description: description,
            linkURL: linkURL,
            scheduleItems: scheduleItems
        )
    }

    // MARK: - TravelPlan Operations

    /// TravelPlanをCloudKitに保存（画像付き）
    func saveTravelPlan(_ plan: TravelPlan, userId: String, image: UIImage? = nil) async throws -> TravelPlan {

        let recordName = plan.id ?? UUID().uuidString

        let recordID = CKRecord.ID(recordName: recordName)

        // 既存のレコードを取得してから更新、存在しない場合は新規作成
        let record: CKRecord
        if plan.id != nil {
            // 既存レコードの取得を試みる
            do {
                record = try await privateDatabase.record(for: recordID)
            } catch {
                // レコードが存在しない場合は新規作成
                record = CKRecord(recordType: "TravelPlan", recordID: recordID)
            }
        } else {
            // idがnilの場合は新規作成
            record = CKRecord(recordType: "TravelPlan", recordID: recordID)
        }

        // Required fields
        record["userId"] = userId
        record["title"] = plan.title
        record["startDate"] = plan.startDate
        record["endDate"] = plan.endDate
        record["destination"] = plan.destination
        record["createdAt"] = plan.createdAt
        record["updatedAt"] = plan.updatedAt

        // Optional location fields
        if let latitude = plan.latitude {
            record["latitude"] = latitude
        }
        if let longitude = plan.longitude {
            record["longitude"] = longitude
        }

        // Optional fields
        if let cardColorHex = plan.cardColorHex {
            record["cardColorHex"] = cardColorHex
        }
        if let localImageFileName = plan.localImageFileName {
            record["localImageFileName"] = localImageFileName
        }

        // Sharing fields
        record["isShared"] = plan.isShared
        if let shareCode = plan.shareCode {
            record["shareCode"] = shareCode
        }
        if !plan.sharedWith.isEmpty {
            record["sharedWith"] = plan.sharedWith
        }
        if let ownerId = plan.ownerId {
            record["ownerId"] = ownerId
        }
        if let lastEditedBy = plan.lastEditedBy {
            record["lastEditedBy"] = lastEditedBy
        }

        // JSON fields
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        // daySchedules を JSON文字列に変換
        if !plan.daySchedules.isEmpty {
            if let daySchedulesData = try? encoder.encode(plan.daySchedules),
               let daySchedulesJSON = String(data: daySchedulesData, encoding: .utf8) {
                record["daySchedulesJSON"] = daySchedulesJSON
            }
        }

        // packingItems を JSON文字列に変換
        if !plan.packingItems.isEmpty {
            if let packingItemsData = try? encoder.encode(plan.packingItems),
               let packingItemsJSON = String(data: packingItemsData, encoding: .utf8) {
                record["packingItemsJSON"] = packingItemsJSON
            }
        }

        // 画像をCKAssetとして保存
        var tempURL: URL?
        if let image = image {
            guard let imageData = image.jpegData(compressionQuality: 0.8) else {
                throw CloudKitError.invalidImageData
            }

            _ = Double(imageData.count) / 1024.0 / 1024.0

            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
            try imageData.write(to: url)
            tempURL = url

            let asset = CKAsset(fileURL: url)
            record["image"] = asset
        }

        // レコードを保存
        let savedRecord = try await save(record)

        // アップロード完了後に一時ファイルを削除
        if let tempURL = tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }

        // 保存されたレコードからTravelPlanを再構築
        var updatedPlan = plan
        updatedPlan.id = savedRecord.recordID.recordName
        updatedPlan.userId = userId

        return updatedPlan
    }

    /// ユーザーのTravelPlanを全て取得（画像付き）
    func fetchTravelPlans(userId: String) async throws -> [(plan: TravelPlan, image: UIImage?)] {

        // CloudKitはOR条件をサポートしていないため、2つのクエリを実行してマージ

        // 1. 自分が所有しているプランを取得
        let ownedPredicate = NSPredicate(format: "userId == %@", userId)
        let ownedRecords = try await query(recordType: "TravelPlan", predicate: ownedPredicate)

        // 2. 共有されているプランを取得（sharedWithフィールドが存在しない場合はスキップ）
        var sharedRecords: [CKRecord] = []
        do {
            let sharedPredicate = NSPredicate(format: "sharedWith CONTAINS %@", userId)
            sharedRecords = try await query(recordType: "TravelPlan", predicate: sharedPredicate)
        } catch {
            // sharedWithフィールドがまだCloudKitスキーマに存在しない場合
            if let ckError = error as? CKError, ckError.code == .invalidArguments {
            } else {
                // その他のエラーは再スロー
                throw error
            }
        }

        // 3. 重複を避けてマージ（recordIDで重複チェック）
        var recordsMap: [String: CKRecord] = [:]
        for record in ownedRecords {
            recordsMap[record.recordID.recordName] = record
        }
        for record in sharedRecords {
            recordsMap[record.recordID.recordName] = record
        }

        let allRecords = Array(recordsMap.values)

        var results: [(plan: TravelPlan, image: UIImage?)] = []

        for record in allRecords {
            if let plan = parseTravelPlan(from: record) {
                let image = try? await fetchImage(from: record, key: "image")
                results.append((plan: plan, image: image))
            }
        }


        return results
    }

    /// 共有コードでTravelPlanを検索
    func findTravelPlanByShareCode(_ shareCode: String) async throws -> TravelPlan? {
        let predicate = NSPredicate(format: "shareCode == %@", shareCode)
        let records = try await query(recordType: "TravelPlan", predicate: predicate)

        guard let record = records.first else {
            return nil
        }

        return parseTravelPlan(from: record)
    }

    // MARK: - Shared TravelPlan Operations (Public Database)
    //
    // 共同編集はパブリックDBを介して行う。
    // プライベートDB（NSPersistentCloudKitContainerの同期先）は他のApple IDから
    // 参照できないため、共有コードでの参加・メンバー間の同期はここを使う。

    /// パブリックDBの共有プランのレコードタイプ
    private static let sharedPlanRecordType = "SharedTravelPlan"

    /// パブリックDBでクエリ
    private func queryPublic(recordType: String, predicate: NSPredicate) async throws -> [CKRecord] {
        let query = CKQuery(recordType: recordType, predicate: predicate)

        let results: [(CKRecord.ID, Result<CKRecord, Error>)]
        do {
            (results, _) = try await publicDatabase.records(matching: query)
        } catch {
            Self.shareLogger.error("""
                検索に失敗 type=\(recordType, privacy: .public) \
                predicate=\(predicate.predicateFormat, privacy: .public) \
                error=\(String(describing: error), privacy: .public)
                """)
            throw error
        }

        // レコード単位の失敗を try? で捨てると、権限エラーでも0件と区別がつかない
        var records: [CKRecord] = []
        var failures = 0
        for (id, result) in results {
            switch result {
            case .success(let record):
                records.append(record)
            case .failure(let error):
                failures += 1
                Self.shareLogger.error("""
                    レコード取得に失敗 id=\(id.recordName, privacy: .public) \
                    error=\(String(describing: error), privacy: .public)
                    """)
            }
        }

        Self.shareLogger.notice("""
            検索完了 env=\(Self.environmentHint, privacy: .public) \
            type=\(recordType, privacy: .public) \
            predicate=\(predicate.predicateFormat, privacy: .public) \
            hit=\(records.count, privacy: .public) failed=\(failures, privacy: .public)
            """)

        return records
    }

    /// TravelPlanのフィールドをCKRecordに反映（共有用・画像は含めない）
    private func applySharedPlanFields(to record: CKRecord, from plan: TravelPlan) {
        // 公開レコードのuserIdは常にオーナーのIDを保持する
        // （参加者が更新してもオーナー情報を上書きしない）
        record["userId"] = plan.ownerId ?? plan.userId
        record["title"] = plan.title
        record["startDate"] = plan.startDate
        record["endDate"] = plan.endDate
        record["destination"] = plan.destination
        record["createdAt"] = plan.createdAt
        record["updatedAt"] = plan.updatedAt

        record["latitude"] = plan.latitude
        record["longitude"] = plan.longitude
        record["cardColorHex"] = plan.cardColorHex
        record["localImageFileName"] = plan.localImageFileName

        record["isShared"] = plan.isShared
        record["shareCode"] = plan.shareCode
        record["sharedWith"] = plan.sharedWith.isEmpty ? nil : plan.sharedWith
        record["ownerId"] = plan.ownerId
        record["lastEditedBy"] = plan.lastEditedBy
        // 割り勘の人数は同行者に合わせて手動設定されるためメンバー間で共有する
        record["customSplitCount"] = plan.customSplitCount
        // 旅行のメモ帳（2.9）。**Production にこの項目を反映してからリリースすること。**
        // 反映していないと共有レコードの保存そのものが失敗する。被害を小さくするため、
        // メモを書いた計画（か、前に書いてあった計画）でだけ値を入れる
        if plan.memo != nil || record["memoText"] != nil {
            record["memoText"] = plan.memo
        }
        // 旅行のメモの一覧（3.0）。**Production に memosJSON を反映してからリリースすること。**
        // 載せるのはみんなで見るメモだけ（自分だけのメモは載せない）。
        // memoText と同じく、メモのある計画（か、前に載せていた計画）でだけ値を入れる
        let sharedMemosJSON = TripMemoLegacy.encode(plan.sharedMemos)
        if sharedMemosJSON != nil || record["memosJSON"] != nil {
            record["memosJSON"] = sharedMemosJSON
        }
        // 割り勘（3.1）。**Production に splitJSON を反映してからリリースすること。**
        // メモと同じく、割り勘を使った計画（か、前に載せていた計画）でだけ値を入れる
        let splitJSON = TripSplit.encode(plan.split)
        if splitJSON != nil || record["splitJSON"] != nil {
            record["splitJSON"] = splitJSON
        }
        // 行きたい場所（3.1）。**Production に wishPlacesJSON を反映してからリリースすること。**
        // 割り勘と同じく、行きたい場所のある計画（か、前に載せていた計画）でだけ値を入れる
        let wishPlacesJSON = WishPlace.encode(plan.wishPlaces)
        if wishPlacesJSON != nil || record["wishPlacesJSON"] != nil {
            record["wishPlacesJSON"] = wishPlacesJSON
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        if let daySchedulesData = try? encoder.encode(plan.daySchedules),
           let daySchedulesJSON = String(data: daySchedulesData, encoding: .utf8) {
            record["daySchedulesJSON"] = daySchedulesJSON
        }
        if let reservationsData = try? encoder.encode(plan.reservations),
           let reservationsJSON = String(data: reservationsData, encoding: .utf8) {
            record["reservationsJSON"] = reservationsJSON
        }
        // **持ち主のいる項目はパブリックDBに載せない。**
        //
        // 持ち主のいる項目は「自分の」欄のもので、同行者に見せない約束になっている（3.7 から、どのリストも）。
        // 画面で隠すだけだと実体はレコードに残るため、書く手前で落とす。
        // お土産の「誰に」は同行者へのサプライズを書く場所でもあり、
        // ここが漏れると台無しになる。
        //
        // 残るのは持ち主のいない項目、つまり「みんなの」欄の項目と、
        // 持ち主を持たせる前からある古い項目だけ。
        let shareableItems = plan.packingItems.filter { $0.ownerId == nil }
        if let packingItemsData = try? encoder.encode(shareableItems),
           let packingItemsJSON = String(data: packingItemsData, encoding: .utf8) {
            record["packingItemsJSON"] = packingItemsJSON
        }
    }

    /// 共有プランをパブリックDBに公開・更新する。
    ///
    /// **`basis` に、突き合わせに使った相手の内容の更新時刻を渡すこと（4.4.1）。**
    /// 突き合わせてから書くまでの間に、ほかの人が保存していることがある。以前はそのまま上書きしていたため、
    /// 2人がほぼ同時に保存すると、先に保存した人の編集が消えていた。変わっていたら書かずに
    /// `CloudKitError.changedOnServer` を投げるので、取り直して突き合わせからやり直す
    func publishSharedTravelPlan(_ plan: TravelPlan, basis: SharedPublishBasis) async throws {
        guard let planId = plan.id else {
            Self.shareLogger.error("公開中止: plan.id が nil")
            throw CloudKitError.recordNotFound
        }

        Self.shareLogger.notice("""
            公開開始 env=\(Self.environmentHint, privacy: .public) \
            planId=\(planId, privacy: .public) \
            shareCode=\(plan.shareCode ?? "nil", privacy: .public) \
            isShared=\(plan.isShared, privacy: .public)
            """)

        var cover: (version: String, file: URL)?
        defer {
            // 載せるために縮めた写真の一時ファイルは、送り終えたら消す
            if let file = cover?.file { try? FileManager.default.removeItem(at: file) }
        }
        do {
            try await saveSharedRecord(CKRecord.ID(recordName: "shared_\(planId)"), type: Self.sharedPlanRecordType,
                                       basis: basis, in: publicDatabase) { record in
                applySharedPlanFields(to: record, from: plan)
                if let file = cover?.file { try? FileManager.default.removeItem(at: file) }
                cover = applySharedCover(to: record, from: plan, planId: planId)
            }
        } catch {
            // 呼び出し側が try? で握り潰しており、失敗しても誰にも見えなかった。
            // 不具合は Production でしか起きないことがあるため、
            // DEBUG 限定ではなくリリースビルドにも残る Logger で記録する
            Self.logShareFailure(error, planId: planId, phase: "save")
            throw error
        }

        // 載せた写真の版は、この端末が使っている版になる（取り込みで同じ写真を取り直さない）
        if let cover {
            SharedCoverPhoto.setAdopted(cover.version, planId: planId)
            SharedCoverPhoto.clearChanged(planId: planId)
        }

        Self.shareLogger.notice("公開成功 env=\(Self.environmentHint, privacy: .public) planId=\(planId, privacy: .public)")
    }

    /// 共有レコードを、ほかの人の保存を消さずに書く（4.4.1）。旅行計画・カテゴリ・カテゴリの予定で使う。
    ///
    /// 取り直して `apply` で中身を入れ、保存する。保存の瞬間に競合したら、最新のレコードで確かめ直す。
    /// 呼び方や「ウェブで見る」だけが変わったとき（更新時刻は同じ）は、そのまま載せ直してよい
    func saveSharedRecord(_ id: CKRecord.ID, type: String, basis: SharedPublishBasis, in database: CKDatabase,
                          apply: (CKRecord) -> Void) async throws {
        var record: CKRecord
        do {
            record = try await database.record(for: id)
        } catch let ckError as CKError where ckError.code == .unknownItem {
            // 前はあったのに無くなっていたら、共有が終わっている。作り直すと、やめた共有が復活する
            guard case .overwrite = basis else { throw CloudKitError.recordNotFound }
            record = CKRecord(recordType: type, recordID: id)
        }

        var attempt = 0
        while true {
            guard basis.allowsWriting(over: record["updatedAt"] as? Date) else { throw CloudKitError.changedOnServer }
            apply(record)
            do {
                _ = try await database.save(record)
                return
            } catch let ckError as CKError where ckError.code == .serverRecordChanged && attempt < 2 {
                guard let serverRecord = ckError.serverRecord else { throw ckError }
                record = serverRecord
                attempt += 1
            }
        }
    }

    /// ヘッダー写真を載せるなら、縮めた写真と新しい版を記録に入れる（`SharedCoverPhoto` のルール）。
    /// 載せたら版と一時ファイルを返す
    private func applySharedCover(to record: CKRecord, from plan: TravelPlan,
                                  planId: String) -> (version: String, file: URL)? {
        let hasLocalPhoto = SharedCoverPhoto.hasLocalPhoto(plan)
        let changed = SharedCoverPhoto.isChanged(planId: planId)
        // 写真を消した場合は、ほかの人の写真まで消さない（載せ直さないだけ）
        if changed && !hasLocalPhoto { SharedCoverPhoto.clearChanged(planId: planId) }

        guard let version = SharedCoverPhoto.uploadVersion(
                changedLocally: changed,
                remoteVersion: record[SharedCoverPhoto.versionKey] as? String,
                hasLocalPhoto: hasLocalPhoto),
              let file = SharedCoverPhoto.uploadFile(for: plan) else { return nil }

        record[SharedCoverPhoto.imageKey] = CKAsset(fileURL: file)
        record[SharedCoverPhoto.versionKey] = version
        return (version, file)
    }

    /// 共有まわりのログ。Console.app で
    /// subsystem: com.gmail.taismryotasis.Travory / category: sharing を見る
    static let shareLogger = Logger(
        subsystem: "com.gmail.taismryotasis.Travory",
        category: "sharing"
    )

    /// 読み書きしている CloudKit の環境。
    /// 実行時に環境を取得する API が無いためビルド種別から判断する。
    /// エンタイトルメントで環境を固定した場合はこの表示と食い違うので注意。
    ///
    /// 環境が違うと、公開は成功しているのに相手から見つからないという
    /// 紛らわしい症状になるため、ログに必ず添える
    static var environmentHint: String {
        #if DEBUG
        return "Development(デバッグビルド)"
        #else
        return "Production(リリースビルド)"
        #endif
    }

    /// 共有プランの公開が失敗した理由を記録する
    private static func logShareFailure(_ error: Error, planId: String, phase: String) {
        let logger = shareLogger

        if let ckError = error as? CKError {
            logger.error("""
                共有プランの公開に失敗 phase=\(phase, privacy: .public) \
                planId=\(planId, privacy: .public) \
                code=\(ckError.code.rawValue, privacy: .public) \
                desc=\(ckError.localizedDescription, privacy: .public)
                """)

            // どのフィールドが原因かはここに入る（Production で未反映のフィールドなど）
            if let partial = ckError.partialErrorsByItemID, !partial.isEmpty {
                logger.error("部分エラー: \(String(describing: partial), privacy: .public)")
            }
            if let reason = ckError.userInfo[NSLocalizedFailureReasonErrorKey] as? String {
                logger.error("理由: \(reason, privacy: .public)")
            }
        } else {
            logger.error("""
                共有プランの公開に失敗 phase=\(phase, privacy: .public) \
                planId=\(planId, privacy: .public) \
                error=\(String(describing: error), privacy: .public)
                """)
        }
    }

    /// ウェブで見る用の合言葉（3.5、`SharedWebPage`）。オフ・共有レコードが無ければ nil
    func sharedWebPageToken(planId: String) async throws -> String? {
        let recordID = CKRecord.ID(recordName: "shared_\(planId)")
        do {
            let record = try await publicDatabase.record(for: recordID)
            return SharedWebPage.token(enabled: record[SharedWebPage.fieldKey], token: record[SharedWebPage.tokenKey])
        } catch let ckError as CKError where ckError.code == .unknownItem {
            return nil
        }
    }

    /// ウェブで見られるようにする・やめる（3.5）。この2項目だけを書く（ほかの項目は触らない）。
    /// オンにするたびに見る用の合言葉を作り直し、それを返す。オフにすると合言葉を消し、nil を返す
    @discardableResult
    func setSharedWebPageEnabled(_ enabled: Bool, planId: String) async throws -> String? {
        let recordID = CKRecord.ID(recordName: "shared_\(planId)")
        let token = enabled ? SharedWebPage.newToken() : nil
        func apply(_ record: CKRecord) {
            record[SharedWebPage.fieldKey] = enabled ? 1 : 0
            record[SharedWebPage.tokenKey] = token
        }
        do {
            let record = try await publicDatabase.record(for: recordID)
            apply(record)
            _ = try await publicDatabase.save(record)
        } catch let ckError as CKError where ckError.code == .serverRecordChanged {
            // ほかの人が同時に直していたら、新しいほうに書き直す
            guard let serverRecord = ckError.serverRecord else { throw ckError }
            apply(serverRecord)
            _ = try await publicDatabase.save(serverRecord)
        } catch let ckError as CKError where !enabled && ckError.code == .unknownItem {
            // 共有レコードがもう無ければ、ウェブでも見られない
            return nil
        } catch {
            Self.logShareFailure(error, planId: planId, phase: "webPage")
            throw error
        }
        Self.shareLogger.notice("ウェブで見る=\(enabled, privacy: .public) env=\(Self.environmentHint, privacy: .public) planId=\(planId, privacy: .public)")
        return token
    }

    /// 共有コードでパブリックDBから共有プランを検索
    /// 1件だけ取りに行く。旅行計画の画面から更新を押したときに使う。
    ///
    /// 見つからなければ nil。共有が解除された場合と、相手が計画ごと
    /// 消した場合のどちらでもこうなる
    func fetchSharedTravelPlan(planId: String) async throws -> TravelPlan? {
        let recordID = CKRecord.ID(recordName: "shared_\(planId)")
        do {
            let record = try await publicDatabase.record(for: recordID)
            try Self.checkReadable(record)
            return parseSharedTravelPlan(from: record)
        } catch let ckError as CKError where ckError.code == .unknownItem {
            return nil
        }
    }

    func fetchSharedTravelPlan(byShareCode shareCode: String) async throws -> TravelPlan? {
        let predicate = NSPredicate(format: "shareCode == %@", shareCode)
        let records = try await queryPublic(recordType: Self.sharedPlanRecordType, predicate: predicate)

        guard let record = records.first else {
            return nil
        }
        try Self.checkReadable(record)
        return parseSharedTravelPlan(from: record)
    }

    /// 自分がオーナーまたはメンバーの共有プランをパブリックDBから全取得
    func fetchSharedTravelPlans(memberId: String) async throws -> [TravelPlan] {
        // CloudKitはOR条件をサポートしないため2クエリしてマージ
        let ownedPredicate = NSPredicate(format: "ownerId == %@", memberId)
        let ownedRecords = try await queryPublic(recordType: Self.sharedPlanRecordType, predicate: ownedPredicate)

        var sharedRecords: [CKRecord] = []
        do {
            let sharedPredicate = NSPredicate(format: "sharedWith CONTAINS %@", memberId)
            sharedRecords = try await queryPublic(recordType: Self.sharedPlanRecordType, predicate: sharedPredicate)
        } catch let ckError as CKError where ckError.code == .invalidArguments {
            // sharedWithフィールドがまだスキーマに存在しない場合はスキップ
        }

        var recordsMap: [String: CKRecord] = [:]
        for record in ownedRecords {
            recordsMap[record.recordID.recordName] = record
        }
        for record in sharedRecords {
            recordsMap[record.recordID.recordName] = record
        }

        let plans = recordsMap.values.filter { (try? Self.checkReadable($0)) != nil }
            .compactMap { parseSharedTravelPlan(from: $0) }

        // 「引っぱっても更新されない」の切り分け用。
        // 0件なのか、取れているのに解釈で落ちているのかで原因が全く違う
        Self.shareLogger.notice("""
            共有プランを取得 \(Self.environmentHint, privacy: .public) \
            自分がオーナー=\(ownedRecords.count) 参加中=\(sharedRecords.count) \
            解釈できた=\(plans.count)
            """)

        return plans
    }

    /// 共有プランをパブリックDBから削除（オーナーが共有解除・削除した時）
    func deleteSharedTravelPlan(planId: String) async throws {
        let recordID = CKRecord.ID(recordName: "shared_\(planId)")
        do {
            _ = try await publicDatabase.deleteRecord(withID: recordID)
        } catch let ckError as CKError where ckError.code == .unknownItem {
            // 既に存在しない場合は成功扱い
        }
    }

    /// 共有レコードの中身を全部読めるか確かめる（4.4.1）。
    ///
    /// 新しいバージョンの人が足した、この版では読めない項目があると、突き合わせで「相手が消した」とみなして
    /// 手元からも相手からも消してしまう。**読めないものが1つでもあれば、この版では取り込みも送信もしない**
    private static func checkReadable(_ record: CKRecord) throws {
        let isReadable = PreservingJSON.isFullyReadable(DaySchedule.self, record["daySchedulesJSON"] as? String)
            && PreservingJSON.isFullyReadable(Reservation.self, record["reservationsJSON"] as? String)
            && PreservingJSON.isFullyReadable(PackingItem.self, record["packingItemsJSON"] as? String)
            && PreservingJSON.isFullyReadable(TripMemo.self, record["memosJSON"] as? String)
            && PreservingJSON.isFullyReadable(WishPlace.self, record["wishPlacesJSON"] as? String)
            && TripSplit.isReadable(record["splitJSON"] as? String)
        guard !isReadable else { return }
        shareLogger.error("この版では読めない項目があるため、同期しない id=\(record.recordID.recordName, privacy: .public)")
        throw CloudKitError.unreadableRecord
    }

    /// パブリックDBのCKRecordからTravelPlanをパース
    /// （recordNameは "shared_<planId>" 形式なのでprefixを除去してidに戻す）
    private func parseSharedTravelPlan(from record: CKRecord) -> TravelPlan? {
        guard var plan = parseTravelPlan(from: record) else { return nil }
        let recordName = record.recordID.recordName
        if recordName.hasPrefix("shared_") {
            plan.id = String(recordName.dropFirst("shared_".count))
        }
        plan.memberNames = Self.memberNames(in: record)
        plan.sharedCoverVersion = record[SharedCoverPhoto.versionKey] as? String
        plan.sharedCoverFileURL = (record[SharedCoverPhoto.imageKey] as? CKAsset)?.fileURL
        return plan
    }

    // MARK: - 共有メンバーの表示名
    //
    // 共有レコードの `memberNamesJSON`（ユーザーID → 名前）に置く。
    // 各自が自分の分だけを書く。書くときは最新のレコードを取り直して足すので、
    // 他の人の名前を上書きしない（`docs/設計_メンバーごとの時間軸.md`）

    private static func memberNames(in record: CKRecord) -> [String: String] {
        guard let json = record["memberNamesJSON"] as? String,
              let data = json.data(using: .utf8),
              let names = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return names
    }

    /// 共有レコードに自分を足す（参加するとき。4.4.1）。
    ///
    /// **計画の中身には触らない。** 以前は取ってきた計画まるごとを送り返していたため、
    /// 参加した瞬間にほかの人が保存した編集を消すことがあった。もう無ければ `recordNotFound`
    func addSharedMember(planId: String, userId: String) async throws {
        let recordID = CKRecord.ID(recordName: "shared_\(planId)")
        var attempt = 0
        while true {
            let record: CKRecord
            do {
                record = try await publicDatabase.record(for: recordID)
            } catch let ckError as CKError where ckError.code == .unknownItem {
                throw CloudKitError.recordNotFound
            }
            let members = record["sharedWith"] as? [String] ?? []
            guard !members.contains(userId) else { return }
            record["sharedWith"] = members + [userId]
            record["lastEditedBy"] = userId
            record["updatedAt"] = Date()
            do {
                _ = try await publicDatabase.save(record)
                return
            } catch let ckError as CKError where ckError.code == .serverRecordChanged && attempt < 2 {
                attempt += 1
            }
        }
    }

    /// 共有レコードから自分だけを外す（旅行から抜けるとき・退会のとき）。メンバーの一覧と表示名から消す。
    ///
    /// **計画の中身には触らない。** 手元の計画を送り直す形にすると、まだ取り込んでいない
    /// 他の人の編集を古い内容で上書きしてしまう。
    /// 自分が持ち主のレコードだったときは、レコードごと消す。もう無ければ何もしない
    func removeSharedMember(planId: String, userId: String) async throws {
        let recordID = CKRecord.ID(recordName: "shared_\(planId)")

        var attempt = 0
        while true {
            let record: CKRecord
            do {
                record = try await publicDatabase.record(for: recordID)
            } catch let ckError as CKError where ckError.code == .unknownItem {
                return
            }

            // 持ち主のIDは ownerId、無い古いレコードでは userId（公開レコードの userId は常に持ち主）
            let ownerId = (record["ownerId"] as? String) ?? (record["userId"] as? String)
            if ownerId == userId {
                try await deleteSharedTravelPlan(planId: planId)
                return
            }

            let members = (record["sharedWith"] as? [String] ?? []).filter { $0 != userId }
            record["sharedWith"] = members.isEmpty ? nil : members
            // 時刻を進めないと、ほかのメンバーの端末が「変わっていない」とみなして、一覧に残り続ける（4.4.1）
            record["updatedAt"] = Date()
            record["lastEditedBy"] = userId
            var names = Self.memberNames(in: record)
            if names.removeValue(forKey: userId) != nil, let data = try? JSONEncoder().encode(names) {
                record["memberNamesJSON"] = String(data: data, encoding: .utf8)
            }

            do {
                _ = try await publicDatabase.save(record)
                return
            } catch let ckError as CKError where ckError.code == .serverRecordChanged && attempt < 2 {
                attempt += 1
            }
        }
    }

    /// 自分の表示名を書く。戻り値は書いたあとの名前の一覧。
    /// 同時に他の人が書いて競合したら、取り直して書き直す
    @discardableResult
    func updateMemberName(planId: String, userId: String, name: String) async throws -> [String: String] {
        let recordID = CKRecord.ID(recordName: "shared_\(planId)")
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)

        var attempt = 0
        while true {
            let record = try await publicDatabase.record(for: recordID)
            var names = Self.memberNames(in: record)
            if trimmed.isEmpty {
                names.removeValue(forKey: userId)
            } else {
                names[userId] = trimmed
            }
            if let data = try? JSONEncoder().encode(names) {
                record["memberNamesJSON"] = String(data: data, encoding: .utf8)
            }

            do {
                _ = try await publicDatabase.save(record)
                return names
            } catch let ckError as CKError where ckError.code == .serverRecordChanged && attempt < 2 {
                attempt += 1
            }
        }
    }

    /// TravelPlanの画像のみを取得
    func fetchTravelPlanImage(planId: String) async throws -> UIImage? {
        let recordID = CKRecord.ID(recordName: planId)
        let record = try await fetch(recordID: recordID)
        return try await fetchImage(from: record, key: "image")
    }

    /// TravelPlanを削除
    func deleteTravelPlan(planId: String) async throws {
        let recordID = CKRecord.ID(recordName: planId)
        try await delete(recordID: recordID)
    }

    /// CKRecordからTravelPlanをパース
    private func parseTravelPlan(from record: CKRecord) -> TravelPlan? {
        guard let userId = record["userId"] as? String,
              let title = record["title"] as? String,
              let startDate = record["startDate"] as? Date,
              let endDate = record["endDate"] as? Date,
              let destination = record["destination"] as? String,
              let createdAt = record["createdAt"] as? Date else {
            return nil
        }

        let latitude = record["latitude"] as? Double
        let longitude = record["longitude"] as? Double
        let cardColorHex = record["cardColorHex"] as? String
        let localImageFileName = record["localImageFileName"] as? String
        let updatedAt = record["updatedAt"] as? Date ?? Date()

        // Sharing fields
        let isShared = record["isShared"] as? Bool ?? false
        let shareCode = record["shareCode"] as? String
        let sharedWith = record["sharedWith"] as? [String] ?? []
        let ownerId = record["ownerId"] as? String
        let lastEditedBy = record["lastEditedBy"] as? String

        // JSON fields をパース
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var daySchedules: [DaySchedule] = []
        if let daySchedulesJSON = record["daySchedulesJSON"] as? String,
           let daySchedulesData = daySchedulesJSON.data(using: .utf8),
           let decodedSchedules = try? decoder.decode([DaySchedule].self, from: daySchedulesData) {
            daySchedules = decodedSchedules
        }

        var reservations: [Reservation] = []
        if let reservationsJSON = record["reservationsJSON"] as? String,
           let reservationsData = reservationsJSON.data(using: .utf8),
           let decoded = try? decoder.decode([Reservation].self, from: reservationsData) {
            reservations = decoded
        }

        var packingItems: [PackingItem] = []
        if let packingItemsJSON = record["packingItemsJSON"] as? String,
           let packingItemsData = packingItemsJSON.data(using: .utf8),
           let decodedItems = try? decoder.decode([PackingItem].self, from: packingItemsData) {
            packingItems = decodedItems
        }

        return TravelPlan(
            id: record.recordID.recordName,
            title: title,
            startDate: startDate,
            endDate: endDate,
            destination: destination,
            latitude: latitude,
            longitude: longitude,
            localImageFileName: localImageFileName,
            cardColor: cardColorHex.flatMap { Color(hex: $0) },
            createdAt: createdAt,
            userId: userId,
            daySchedules: daySchedules,
            packingItems: packingItems,
            reservations: reservations,
            isShared: isShared,
            shareCode: shareCode,
            sharedWith: sharedWith,
            ownerId: ownerId,
            lastEditedBy: lastEditedBy,
            updatedAt: updatedAt,
            customSplitCount: (record["customSplitCount"] as? Int64).map { Int($0) }
                ?? record["customSplitCount"] as? Int,
            // 2.9 以前の人が memoText だけを書き換えていたら、1枚目の共有メモに反映する
            memo: record["memoText"] as? String,
            memos: TripMemoLegacy.decode(record["memosJSON"] as? String),
            split: TripSplit.decode(record["splitJSON"] as? String),
            wishPlaces: WishPlace.decode(record["wishPlacesJSON"] as? String)
        )
    }
}

// MARK: - 共有レコードに書いてよいか（4.4.1）

/// 共有レコードを書くときの前提
enum SharedPublishBasis: Equatable {
    /// はじめて公開する・作り直す。今の中身は見ずに書く
    case overwrite
    /// この更新時刻の内容と突き合わせて作った。サーバーがそこから進んでいたら書かない
    case updatedAt(Date?)

    func allowsWriting(over serverDate: Date?) -> Bool {
        guard case .updatedAt(let expected) = self, let expected, let serverDate else { return true }
        // CloudKit は1ミリ秒より細かい部分を落とす
        return abs(expected.timeIntervalSince(serverDate)) < 0.001
    }
}

// MARK: - CloudKit Errors
enum CloudKitError: LocalizedError {
    case accountNotAvailable
    case invalidImageData
    case recordNotFound
    case permissionDenied
    /// 突き合わせてから書くまでの間に、ほかの人が保存していた（4.4.1）。取り直してやり直す
    case changedOnServer
    /// この版では読めない項目が入っている（新しい版の人が足した）
    case unreadableRecord

    var errorDescription: String? {
        switch self {
        case .accountNotAvailable:
            return String(localized: "iCloudアカウントが利用できません。設定からiCloudにサインインしてください。")
        case .invalidImageData:
            return String(localized: "画像データが無効です。")
        case .recordNotFound:
            return String(localized: "レコードが見つかりませんでした。")
        case .permissionDenied:
            return String(localized: "iCloudへのアクセスが拒否されました。")
        case .unreadableRecord:
            return String(localized: "この版では読めない内容があります。Travory を最新のバージョンにしてから、もう一度お試しください。")
        case .changedOnServer:
            return String(localized: "ほかの人の変更と重なりました。もう一度お試しください。")
        }
    }
}
