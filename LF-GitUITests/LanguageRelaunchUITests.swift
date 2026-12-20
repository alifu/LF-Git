import XCTest

final class LanguageRelaunchUITests: GitUITestCase {
    private enum Choice {
        case english, indonesian

        var identifier: String { self == .english ? "settings-language-en" : "settings-language-id" }
        var description: String {
            self == .english ? "The language LF-Git is shown in." : "Bahasa yang digunakan LF-Git."
        }
    }

    /// The relaunched copy gets no launch arguments, so it shows exactly what the stored choice gives.
    func testRelaunchNowReopensTheAppInTheChosenLanguage() throws {
        try commit("first", files: ["a.txt": "a\n"])
        let app = launch(appearance: "light", arguments: ["-settings.tab", "general"])
        openSettings(of: app)
        // Only a choice that differs from the stored one offers a relaunch, and the stored one is unknown here.
        let relaunch = app.buttons["settings-relaunch"]
        var chosen = Choice.indonesian
        choose(chosen.identifier, in: app)
        if !relaunch.waitForExistence(timeout: 3) {
            chosen = .english
            choose(chosen.identifier, in: app)
        }
        XCTAssertTrue(relaunch.waitForExistence(timeout: 5), "no Relaunch Now button")
        relaunch.click()

        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15), "the old copy did not quit")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "the app did not reopen")
        openSettings(of: app)
        let description = app.staticTexts[chosen.description]
        XCTAssertTrue(description.waitForExistence(timeout: 10), "the reopened app is not in \(chosen)")
        choose("settings-language-system", in: app)
        app.terminate()
    }

    private func openSettings(of app: XCUIApplication) {
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.descendants(matching: .any)["settings-language-system"].waitForExistence(timeout: 10),
                      "the language setting did not show")
    }

    private func choose(_ identifier: String, in app: XCUIApplication) {
        app.descendants(matching: .any)[identifier].firstMatch.click()
    }
}
