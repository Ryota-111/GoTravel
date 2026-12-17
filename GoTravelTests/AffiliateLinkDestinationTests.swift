import Foundation
import Testing
@testable import GoTravel

/// 計測のところで止められたときに開き直す行き先（`SafariView`）
struct AffiliateLinkDestinationTests {
    @Test func readsDestinationOfTrackedLink() {
        let url = URL(string: "https://px.a8.net/svt/ejp?a8mat=4B9ZD9+2P1ODU+455G+BW8O2&a8ejpredirect=https%3A%2F%2Fwww.asoview.com%2Fhokkaido%2F")!
        #expect(AffiliateLink.destination(of: url)?.absoluteString == "https://www.asoview.com/hokkaido/")
    }

    @Test func ignoresOtherLinks() {
        #expect(AffiliateLink.destination(of: URL(string: "https://www.asoview.com/tokyo/")!) == nil)
        #expect(AffiliateLink.destination(of: URL(string: "https://px.a8.net/svt/ejp?a8ejpredirect=javascript%3Aalert(1)")!) == nil)
    }
}
