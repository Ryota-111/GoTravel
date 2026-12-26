import Testing
import Foundation
import CoreData
@testable import GoTravel

/// 保存できなかったときの知らせ（4.4.1）
struct SaveFailureTests {

    @Test("空き容量が無いときは、空きを作る案内にする")
    func lowStorageMessage() {
        let full = StoreLoadFailure(domain: NSCocoaErrorDomain, code: 256, underlying: ["\(NSSQLiteErrorDomain) 13"])
        let few = StoreLoadFailure(domain: NSCocoaErrorDomain, code: 256, availableCapacity: 50_000_000)
        let other = StoreLoadFailure(domain: NSCocoaErrorDomain, code: 134030, availableCapacity: 9_000_000_000)
        #expect(full.saveMessage == few.saveMessage)
        #expect(full.saveMessage != other.saveMessage)
        #expect(other.saveDiagnosticText.contains("134030"))
    }

    @Test("続けて失敗しても、1分は出し直さない")
    func quietInterval() {
        let now = Date()
        #expect(SaveFailureNotifier.shouldShow(lastShownAt: nil, now: now))
        #expect(!SaveFailureNotifier.shouldShow(lastShownAt: now.addingTimeInterval(-10), now: now))
        #expect(SaveFailureNotifier.shouldShow(lastShownAt: now.addingTimeInterval(-61), now: now))
    }
}
