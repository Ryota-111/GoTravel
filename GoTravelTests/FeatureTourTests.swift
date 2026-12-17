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
}
