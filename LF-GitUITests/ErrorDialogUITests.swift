import AppKit
import XCTest

/// The dialog shown when something goes wrong, with a very long message.
final class ErrorDialogUITests: GitUITestCase {
    func testAHugeErrorOpensInAScrollableDialogAThirdOfTheScreenHigh() throws {
        // The runner is sandboxed: hooks it writes are quarantined, so the fixture lives in the source tree.
        let hooks = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/failing-hooks")
        try write("a.txt", "1\n")
        try git("add", "-A")
        try git("commit", "-q", "-m", "base")
        try write("a.txt", "2\n")
        try git("add", "-A")
        try git("config", "core.hooksPath", hooks.path)
        let app = launch(appearance: "light")

        let message = app.textViews["commit-message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        message.click()
        message.typeText("rejected")
        app.buttons["commit-button"].click()

        let text = app.textViews["error-text"]
        XCTAssertTrue(text.waitForExistence(timeout: 20), "the error dialog opens")
        attachScreenshot(app, named: "error-dialog")
        let third = try XCTUnwrap(NSScreen.main).visibleFrame.height / 3
        XCTAssertEqual(app.sheets.firstMatch.frame.height, third, accuracy: 20)
        XCTAssertTrue((text.value as? String)?.contains("commit rejected") == true, "the end of the output is kept")

        app.sheets.buttons["error-ok"].click()
        XCTAssertTrue(waitUntil { !text.exists }, "OK closes it")
    }
}
