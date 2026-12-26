import Testing
import CoreGraphics
@testable import GoTravel

struct ScaledFontTests {
    @Test("標準の文字サイズでは今までと同じ。大きくするのは1.5倍まで、小さくはしない")
    func limits() {
        #expect(ScaledFontSize.size(13, scale: 1) == 13)
        #expect(ScaledFontSize.size(10, scale: 1.2) == 12)
        #expect(ScaledFontSize.size(10, scale: 3) == 15)
        #expect(ScaledFontSize.size(13, scale: 0.8) == 13)
    }
}
