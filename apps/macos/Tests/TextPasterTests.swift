import AppKit
import XCTest

@MainActor
final class TextPasterTests: XCTestCase {
    func testMissingTargetRejectsPasteBeforeChangingClipboard() async {
        let previous = NSPasteboard.general.changeCount
        do {
            try await TextPaster.paste(
                text: "voca regression", target: nil, expectedInputRevision: GlobalHotkey.shared.foreignInputRevision)
            XCTFail("Paste must reject an unknown field")
        } catch TextPaster.PasteFailure.targetUnavailable {
            XCTAssertEqual(NSPasteboard.general.changeCount, previous)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

}
