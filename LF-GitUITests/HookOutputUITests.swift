import XCTest

/// The hook panel with a lot of output.
final class HookOutputUITests: GitUITestCase {
    func testALongHookOutputIsStillShownAfterSwitchingApps() throws {
        // The runner is sandboxed: hooks it writes are quarantined, so the fixture lives in the source tree.
        let hooks = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/chatty-hooks")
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
        message.typeText("chatty")
        app.buttons["commit-button"].click()
        let panel = app.descendants(matching: .any)["hook-output"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(timeout: 30) { (try? self.git("log", "-1", "--format=%s")) == "chatty" })
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(app, named: "hooks-before-switching")

        XCUIApplication(bundleIdentifier: "com.apple.finder").activate()
        Thread.sleep(forTimeInterval: 3)
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(app, named: "hooks-after-switching")

        let output = app.textViews["hook-output-text"]
        XCTAssertTrue((output.value as? String)?.contains("all checks passed") == true, "the end of the output is there")
    }
}
