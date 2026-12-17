import Foundation
import Testing
@testable import GoTravel

/// 「Travory でできること」（4.4）の一覧と映像の置き場所
struct FeatureTourTests {
    @Test("機能の名前は重ならず、どれにも使い方がある")
    func itemsAreUniqueAndExplained() {
        let ids = FeatureTour.allItems.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(FeatureTour.allItems.allSatisfy { !$0.steps.isEmpty && !$0.summary.isEmpty })
    }

    @Test("その言語の映像を読み、無ければ日本語の映像にする")
    func videoURLs() throws {
        let item = try #require(FeatureTour.allItems.first { $0.id == "reservation" })
        #expect(FeatureTour.videoURL(for: item, languageCode: "ko").lastPathComponent == "reservation-ko.mp4")
        #expect(FeatureTour.videoURL(for: item, languageCode: nil).lastPathComponent == "reservation.mp4")
        #expect(FeatureTour.fallbackVideoURL(for: item).lastPathComponent == "reservation.mp4")
        #expect(FeatureTour.posterURL(for: item).lastPathComponent == "reservation.jpg")
    }

    @Test("受け取ってしまった映像は、1週間はネットに行かずにそのまま使う")
    @MainActor
    func cachedVideoIsReused() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cached = directory.appendingPathComponent("trip.mp4")
        try Data([0, 1, 2]).write(to: cached)
        let store = FeatureTourVideoStore(directory: directory)
        // 届かない URL でも、しまった映像があればそれを返す
        let file = try await store.localFile(for: URL(string: "https://invalid.example/media/features/trip.mp4")!)
        #expect(file == cached)
    }
}
