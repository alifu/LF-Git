import XCTest

/// Not a check of behaviour: walks through the features and keeps a screenshot of each (attachments named `shot-…`),
/// which `Scripts/docs/export-screenshots.sh` copies into `docs/images/` for the gallery.
final class ScreenshotTourUITests: GitUITestCase {
    private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// An empty home folder for the app, so no picture shows the real user's name, keys, accounts or settings.
    private var home: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = FileManager.default.temporaryDirectory.appendingPathComponent("lfgit-ui-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".ssh"), withIntermediateDirectories: true)
        try "[user]\n\tname = UI Test\n\temail = ui@example.com\n"
            .write(to: home.appendingPathComponent(".gitconfig"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
        try super.tearDownWithError()
    }

    /// A new home folder means the small default window, where the toolbar does not fit: zoom it to the screen.
    private func launchDemo(arguments: [String] = []) -> XCUIApplication {
        let app = launch(appearance: "light", arguments: arguments,
                         environment: ["HOME": home.path, "CFFIXED_USER_HOME": home.path])
        let zoom = app.windows.firstMatch.buttons[XCUIIdentifierFullScreenWindow]
        XCTAssertTrue(zoom.waitForExistence(timeout: 15))
        XCUIElement.perform(withKeyModifiers: .option) { zoom.click() }
        // Off the button, or its menu stays open over the pictures.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7)).hover()
        Thread.sleep(forTimeInterval: 0.8)
        return app
    }

    func testTourOfTheFeatures() throws {
        try buildDemoProject()
        let app = launchDemo()

        // Changes: staged and unstaged folders, a diff with selected lines.
        let row = item(app, "change-unstaged-Sources/Greeter.swift")
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.click()
        let diff = item(app, "diff-view")
        XCTAssertTrue(diff.waitForExistence(timeout: 10))
        let rows = diff.tableRows
        if rows.count > 9 {
            rows.element(boundBy: 9).click() // the added "var punctuation" line
            XCUIElement.perform(withKeyModifiers: .shift) { rows.element(boundBy: 12).click() }
        }
        Thread.sleep(forTimeInterval: 0.5)
        shot(app, "changes")

        // Branches: local / remote groups, search.
        showSection("Branches", in: app)
        XCTAssertTrue(item(app, "branches-list").waitForExistence(timeout: 10))
        shot(app, "branches")

        // The dry run shown before a merge.
        item(app, "branch-feature/shout").rightClick()
        app.menuItems["Merge into Current Branch…"].click()
        app.menuItems["Merge"].firstMatch.click()
        let dryRun = app.staticTexts.containing(NSPredicate(format: "value CONTAINS 'Dry run'")).firstMatch
        XCTAssertTrue(dryRun.waitForExistence(timeout: 10))
        shot(app, "merge-preview")
        app.typeKey(.escape, modifierFlags: [])

        // Pull requests and Git LFS, from the Remotes section (the demo project has no server).
        showSection("Remotes", in: app)
        item(app, "pull-requests").click()
        XCTAssertTrue(item(app, "pull-requests-list").waitForExistence(timeout: 10))
        shot(app, "pull-requests")
        app.typeKey(.escape, modifierFlags: [])
        item(app, "lfs").click()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        shot(app, "lfs")
        app.typeKey(.escape, modifierFlags: [])

        // History with blame beside the diff.
        showSection("History", in: app)
        XCTAssertTrue(item(app, "commit-Add the greeter").waitForExistence(timeout: 10))
        item(app, "commit-Add the greeter").click()
        let file = item(app, "commit-file-Sources/Greeter.swift").firstMatch
        if file.waitForExistence(timeout: 10) { file.click() }
        Thread.sleep(forTimeInterval: 1.5)
        shot(app, "history")

        // Search what the commits changed, not only their messages.
        app.popUpButtons.containing(NSPredicate(format: "value == 'Message'")).firstMatch.click()
        app.menuItems["Changed text"].click()
        let filter = item(app, "history-filter")
        filter.click()
        filter.typeText("greet\r")
        Thread.sleep(forTimeInterval: 1.5)
        shot(app, "history-search")
        app.popUpButtons.containing(NSPredicate(format: "value == 'Changed text'")).firstMatch.click()
        app.menuItems["Message"].click()
        filter.click()
        filter.typeKey("a", modifierFlags: .command)
        filter.typeText("\u{8}\r") // empty again for the pictures that follow

        // The side menu with the log panel open, over the History section.
        showSection("History", in: app)
        item(app, "log-button").click()
        Thread.sleep(forTimeInterval: 0.8)
        shot(app, "side-menu")
        item(app, "log-button").click()

        // The branch menu with search.
        app.buttons["branch-menu"].firstMatch.click()
        Thread.sleep(forTimeInterval: 1)
        shot(app, "branch-menu")
        app.typeKey(.escape, modifierFlags: [])

        // Settings: accent color.
        app.typeKey(",", modifierFlags: .command)
        let theme = app.buttons["Theme"].exists ? app.buttons["Theme"] : app.radioButtons["Theme"]
        XCTAssertTrue(theme.waitForExistence(timeout: 10))
        theme.click()
        XCTAssertTrue(item(app, "settings-accent-blue").waitForExistence(timeout: 5))
        item(app, "settings-accent-blue").click()
        Thread.sleep(forTimeInterval: 0.8)
        shot(app, "settings-accent", window: "Settings")
        item(app, "settings-accent-teal").click() // leave the default behind

        // Settings: the language choice, then commit signing and SSH keys.
        openTab("General", in: app)
        XCTAssertTrue(item(app, "settings-language-system").waitForExistence(timeout: 5))
        shot(app, "settings-language", window: "Settings")
        openTab("Account", in: app)
        Thread.sleep(forTimeInterval: 1.5)
        shot(app, "settings-account", window: "Settings")
    }

    func testTourInIndonesian() throws {
        try buildDemoProject()
        let app = launchDemo(arguments: ["-AppleLanguages", "(id)", "-AppleLocale", "id_ID"])
        let row = item(app, "change-unstaged-Sources/Greeter.swift")
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.click()
        XCTAssertTrue(item(app, "diff-view").waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        shot(app, "indonesian")
    }

    private func openTab(_ title: String, in app: XCUIApplication) {
        let tab = app.buttons[title].exists ? app.buttons[title] : app.radioButtons[title]
        XCTAssertTrue(tab.firstMatch.waitForExistence(timeout: 5))
        tab.firstMatch.click()
    }

    func testTourOfAConflict() throws {
        try commit("Base", files: ["Sources/App.swift": "import Foundation\n\nlet greeting = \"hello\"\n"])
        try git("checkout", "-q", "-b", "feature")
        try commit("Feature", files: ["Sources/App.swift": "import Foundation\n\nlet greeting = \"hello from feature\"\nlet shout = true\n"])
        try git("checkout", "-q", "main")
        try commit("Main", files: ["Sources/App.swift": "import Foundation\n\nlet greeting = \"hello from main\"\nlet count = 1\n"])
        try git("merge", "feature", allowFailure: true)

        let app = launchDemo()
        XCTAssertTrue(app.buttons["accept-current-0"].waitForExistence(timeout: 15))
        shot(app, "conflict")

        item(app, "recorded-resolutions").click()
        XCTAssertTrue(item(app, "rerere-enabled").waitForExistence(timeout: 10))
        shot(app, "resolutions")
    }

    private func shot(_ app: XCUIApplication, _ name: String, window: String? = nil) {
        let target = window.flatMap { app.windows[$0].exists ? app.windows[$0] : nil } ?? app.windows.firstMatch
        let attachment = XCTAttachment(screenshot: target.screenshot())
        attachment.name = "shot-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
