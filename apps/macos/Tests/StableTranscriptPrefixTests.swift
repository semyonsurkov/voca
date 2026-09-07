import XCTest

final class StableTranscriptPrefixTests: XCTestCase {
    func testDeliversOnlyPrefixStableAcrossConsecutivePartialUpdates() {
        var prefix = StableTranscriptPrefix()

        XCTAssertNil(prefix.update(with: "приве"))
        XCTAssertEqual(prefix.update(with: "привет"), "приве")
        XCTAssertEqual(prefix.update(with: "привет мир"), "привет")
    }

    func testRevisionNeverRewritesDeliveredText() {
        var prefix = StableTranscriptPrefix()
        _ = prefix.update(with: "приве")
        XCTAssertEqual(prefix.update(with: "привет"), "приве")
        XCTAssertNil(prefix.update(with: "здравствуйте"))
        XCTAssertEqual(prefix.delivered, "приве")
    }
}
