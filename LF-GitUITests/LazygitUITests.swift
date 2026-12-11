import XCTest

/// The lazygit-style features: stash, palette, history rewriting, cancel, line staging, command log.
final class LazygitUITests: GitUITestCase {
    private func item(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id]
    }

    /// A folder row. The list folds the row's label and buttons into one element whose identifier lists them all.
    private func folderRow(_ app: XCUIApplication, _ side: String, _ folder: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "folder-\(side)-\(folder)")).firstMatch
    }

    private func commitHistory(_ subjects: String...) throws {
        for subject in subjects {
            try write("\(subject).txt", "\(subject)\n")
            try git("add", "-A")
            try git("commit", "-q", "-m", subject)
        }
    }

    func testStashFromTheSectionAndApplyFromTheContextMenu() throws {
        try commitHistory("base")
        try write("base.txt", "edited\n")
        let app = launch(appearance: "light")
        showSection("Stash", in: app)

        let menu = app.menuButtons["stash-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.click()
        app.menuItems["Stash All Changes…"].click()
        let field = app.sheets.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("my work")
        app.sheets.buttons["Stash"].click()

        XCTAssertTrue(waitUntil { (try? self.git("stash", "list")) ?? "" != "" })
        XCTAssertEqual(try git("status", "--porcelain"), "")
        let row = item(app, "stash-my work")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.rightClick()
        app.menuItems["Apply"].click()
        XCTAssertTrue(waitUntil { (try? self.git("status", "--porcelain")) == "M base.txt" })
        attachScreenshot(app, named: "stash")
    }

    func testCommandPaletteStagesEverything() throws {
        try commitHistory("base")
        try write("base.txt", "edited\n")
        try write("new.txt", "new\n")
        let app = launch(appearance: "dark")
        XCTAssertTrue(item(app, "change-unstaged-base.txt").waitForExistence(timeout: 10))

        app.buttons["palette-button"].click()
        let field = app.textFields["palette-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("stage all")
        attachScreenshot(app, named: "palette")
        field.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(waitUntil { (try? self.git("status", "--porcelain")) == "M  base.txt\nA  new.txt" })
    }

    func testDropACommitFromTheHistoryContextMenu() throws {
        try commitHistory("one", "two", "three")
        let app = launch(appearance: "light")
        showSection("History", in: app)

        let row = item(app, "commit-two")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.rightClick()
        app.menuItems["Drop…"].click()
        app.sheets.buttons["Drop Commit"].click()

        XCTAssertTrue(waitUntil(timeout: 12) { (try? self.git("log", "--format=%s")) == "three\none" })
        XCTAssertFalse(FileManager.default.fileExists(atPath: repository.appendingPathComponent("two.txt").path))
    }

    func testBranchContextMenuMergesIntoTheCurrentBranch() throws {
        try commitHistory("base")
        try git("checkout", "-q", "-b", "topic")
        try commitHistory("topic-work")
        try git("checkout", "-q", "main")
        let app = launch(appearance: "light")
        showSection("Branches", in: app)

        let row = item(app, "branch-topic")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.rightClick()
        app.menuItems["Merge into Current Branch…"].click()
        app.menuItems["Merge"].firstMatch.click()
        // It says what it is about to do and waits for a yes.
        XCTAssertTrue(app.sheets.staticTexts["Merge ‘topic’ into ‘main’?"].waitForExistence(timeout: 5))
        XCTAssertEqual(try git("log", "-1", "--format=%s"), "base", "nothing happened before the yes")
        app.sheets.buttons["Merge"].click()

        XCTAssertTrue(waitUntil { (try? self.git("log", "-1", "--format=%s")) == "topic-work" })
    }

    func testDoubleClickChecksOutABranch() throws {
        try commitHistory("base")
        try git("branch", "topic")
        let app = launch(appearance: "light")
        showSection("Branches", in: app)

        let row = item(app, "branch-topic")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.doubleClick()

        XCTAssertTrue(waitUntil { (try? self.git("branch", "--show-current")) == "topic" })
    }

    func testBranchSearchNarrowsTheList() throws {
        try commitHistory("base")
        try git("branch", "alpha")
        try git("branch", "beta")
        let app = launch(appearance: "light")
        showSection("Branches", in: app)
        XCTAssertTrue(item(app, "branch-alpha").waitForExistence(timeout: 10))

        let search = app.textFields["branch-search"]
        search.click()
        search.typeText("bet")

        XCTAssertTrue(item(app, "branch-beta").waitForExistence(timeout: 5))
        XCTAssertFalse(item(app, "branch-alpha").exists)
    }

    func testRemoteBranchesStartFoldedWithTheirOwnSearch() throws {
        try commitHistory("base")
        try git("branch", "alpha")
        try git("update-ref", "refs/remotes/origin/shared", "HEAD")
        let app = launch(appearance: "light")
        showSection("Branches", in: app)
        XCTAssertTrue(item(app, "branch-alpha").waitForExistence(timeout: 10))

        let toggle = item(app, "branches-remote-toggle")
        XCTAssertTrue(toggle.exists, "the remote panel has its own header")
        XCTAssertFalse(item(app, "branch-origin/shared").exists, "remote branches start folded")

        toggle.click()
        XCTAssertTrue(item(app, "branch-origin/shared").waitForExistence(timeout: 5), "the header opens the remote list")

        let remoteSearch = app.textFields["branch-remote-search"]
        remoteSearch.click()
        remoteSearch.typeText("alpha")
        XCTAssertFalse(item(app, "branch-origin/shared").exists, "the remote search filters only remote branches")
        XCTAssertTrue(item(app, "branch-alpha").exists, "the local list is untouched by the remote search")
    }

    func testSpaceStagesAndUnstagesTheSelectedFile() throws {
        try commitHistory("base")
        try write("base.txt", "edited\n")
        let app = launch(appearance: "light")
        let row = item(app, "change-unstaged-base.txt")
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        row.click()
        app.typeKey(" ", modifierFlags: [])
        XCTAssertTrue(item(app, "change-staged-base.txt").waitForExistence(timeout: 10), "space stages the file")

        app.typeKey(" ", modifierFlags: [])
        XCTAssertTrue(item(app, "change-unstaged-base.txt").waitForExistence(timeout: 10), "space unstages it again")
    }

    func testSpaceOnAFolderStagesEveryFileInIt() throws {
        try commitHistory("base")
        try write("src/a.txt", "a\n")
        try write("src/b.txt", "b\n")
        try git("add", "-A")
        try git("commit", "-q", "-m", "src")
        try write("src/a.txt", "a2\n")
        try write("src/b.txt", "b2\n")
        let app = launch(appearance: "light")
                let folder = folderRow(app, "unstaged", "src/")
        XCTAssertTrue(folder.waitForExistence(timeout: 10))

        folder.click()
        app.typeKey(" ", modifierFlags: [])
        XCTAssertTrue(waitUntil { (try? self.git("diff", "--cached", "--name-only")) == "src/a.txt\nsrc/b.txt" },
                      "space on a folder stages all of its files")
    }

    func testDiscardAFolderThrowsAwayEveryChangeInIt() throws {
        try commitHistory("base")
        try write("src/a.txt", "a\n")
        try write("src/b.txt", "b\n")
        try git("add", "-A")
        try git("commit", "-q", "-m", "src")
        try write("src/a.txt", "a2\n")
        try write("src/b.txt", "b2\n")
        let app = launch(appearance: "light")
        let folder = folderRow(app, "unstaged", "src/")
        XCTAssertTrue(folder.waitForExistence(timeout: 10))

        folder.rightClick()
        app.menuItems["Discard Changes in Folder…"].firstMatch.click()
        app.sheets.buttons["Discard Changes"].firstMatch.click()
        XCTAssertTrue(waitUntil { (try? self.git("status", "--porcelain")) == "" },
                      "the files are restored")
    }

    func testReturnConfirmsTheDiscardDialog() throws {
        try commitHistory("base")
        try write("src/a.txt", "a\n")
        try git("add", "-A")
        try git("commit", "-q", "-m", "src")
        try write("src/a.txt", "a2\n")
        let app = launch(appearance: "light")
        let folder = folderRow(app, "unstaged", "src/")
        XCTAssertTrue(folder.waitForExistence(timeout: 10))

        folder.rightClick()
        app.menuItems["Discard Changes in Folder…"].firstMatch.click()
        XCTAssertTrue(app.sheets.buttons["Discard Changes"].firstMatch.waitForExistence(timeout: 5))
        app.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(waitUntil { (try? self.git("status", "--porcelain")) == "" },
                      "Return confirmed the dialog and restored the files")
    }

    func testDeleteKeyDiscardsTheSelectedFileAfterConfirming() throws {
        try commitHistory("base")
        try write("base.txt", "edited\n")
        let app = launch(appearance: "light")
        let row = item(app, "change-unstaged-base.txt")
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        row.click()
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(app.sheets.buttons["Discard Changes"].firstMatch.waitForExistence(timeout: 5), "asks first")
        XCTAssertNotEqual(try git("status", "--porcelain"), "", "nothing is discarded before confirming")
        app.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(waitUntil { (try? self.git("status", "--porcelain")) == "" }, "the file is restored")
    }

    func testStageThenUnstageWithTheButtonsLeavesNoStaleRow() throws {
        try commitHistory("base")
        try write("base.txt", "edited\n")
        let app = launch(appearance: "light")
        let row = item(app, "change-unstaged-base.txt")
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        row.click()
        item(app, "stage-base.txt").click()
        XCTAssertTrue(item(app, "change-staged-base.txt").waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil { !self.item(app, "change-unstaged-base.txt").exists }, "the unstaged row is gone")

        item(app, "unstage-base.txt").click()
        XCTAssertTrue(item(app, "change-unstaged-base.txt").waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil { !self.item(app, "change-staged-base.txt").exists }, "the staged row is gone")
        XCTAssertTrue(item(app, "stage-base.txt").exists, "the button offers Stage again")
        XCTAssertFalse(item(app, "unstage-base.txt").exists, "no Unstage button is left")
        XCTAssertTrue(waitUntil { (try? self.git("diff", "--cached", "--name-only")) == "" })
    }

    func testSideMenuSwitchesEverySectionAndHidesConflictsWhenNone() throws {
        try commitHistory("base")
        let app = launch(appearance: "light")
        XCTAssertTrue(item(app, "section-Changes").waitForExistence(timeout: 10))
        XCTAssertFalse(item(app, "section-Conflicts").exists, "Conflicts only shows while files are conflicted")

        for (section, list) in [("Branches", "branches-list"), ("History", "history-list"), ("Tags", "tags-list")] {
            item(app, "section-\(section)").click()
            XCTAssertTrue(item(app, list).waitForExistence(timeout: 10), "\(section) opens from the side menu")
            XCTAssertTrue(item(app, "section-\(section)").isSelected, "\(section) is marked as selected")
        }

        item(app, "log-button").click()
        XCTAssertTrue(item(app, "command-log").waitForExistence(timeout: 5), "the side menu opens the log panel")
    }

    func testLogPanelSitsBelowTheContentWithoutCoveringIt() throws {
        try commitHistory("base")
        try write("base.txt", "edited\n")
        let app = launch(appearance: "light")
        XCTAssertTrue(item(app, "change-unstaged-base.txt").waitForExistence(timeout: 10))

        item(app, "log-button").click()
        let panel = item(app, "command-log")
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        attachScreenshot(app, named: "log-docked")

        for id in ["changes-list", "commit-button"] {
            let content = item(app, id).firstMatch
            XCTAssertLessThanOrEqual(content.frame.maxY, panel.frame.minY, "\(id) ends above the log panel")
        }
    }

    func testClickingABranchAtTheBottomKeepsTheScrollPosition() throws {
        try commitHistory("base")
        for number in 100..<150 { try git("branch", "feature/task-\(number)") }
        for number in 100..<150 { try git("branch", "topic-\(number)") }
        let app = launch(appearance: "light")
        showSection("Branches", in: app)
        XCTAssertTrue(item(app, "branch-feature/task-100").waitForExistence(timeout: 15))

        assertClickingKeepsPosition(app, list: "branches-list", rows: ["topic-145", "topic-147", "topic-143"])
    }

    func testClickingANestedBranchAtTheBottomKeepsTheScrollPosition() throws {
        try commitHistory("base")
        for folder in ["alpha", "beta", "gamma", "release"] {
            for number in 100..<125 { try git("branch", "\(folder)/team/task-\(number)") }
            try git("branch", "\(folder)/solo")
        }
        // Folders sort before branches, so `main` is the only row below the last folder.
        let app = launch(appearance: "light")
        showSection("Branches", in: app)
        XCTAssertTrue(item(app, "branch-alpha/team/task-100").waitForExistence(timeout: 15))

        assertClickingKeepsPosition(app, list: "branches-list",
                                    rows: ["release/team/task-120", "release/team/task-123", "release/team/task-118"])
    }

    func testClickingARemoteBranchAtTheBottomKeepsTheScrollPosition() throws {
        try commitHistory("base")
        try git("remote", "add", "origin", "/nonexistent.git")
        for number in 100..<160 { try git("update-ref", "refs/remotes/origin/feature/task-\(number)", "HEAD") }
        let app = launch(appearance: "light")
        showSection("Branches", in: app)
        let toggle = item(app, "branches-remote-toggle").firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        toggle.click()
        XCTAssertTrue(item(app, "branch-origin/feature/task-100").waitForExistence(timeout: 10))

        assertClickingKeepsPosition(app, list: "branches-remote-list",
                                    rows: ["origin/feature/task-155", "origin/feature/task-157", "origin/feature/task-153"])
    }

    /// Rows of two heights (with and without an upstream) and a different history behind every branch.
    private func makeMixedBranches() throws {
        try commitHistory("base")
        let tree = try git("rev-parse", "HEAD^{tree}")
        for number in 100..<180 {
            let commit = try git("commit-tree", tree, "-p", "HEAD", "-m", "work \(number)")
            try git("branch", "topic-\(number)", commit)
            if number % 3 == 0 { try git("branch", "--set-upstream-to=main", "topic-\(number)") }
        }
    }

    func testClickingKeepsPositionWithRowsOfDifferentHeights() throws {
        try makeMixedBranches()
        let app = launch(appearance: "light", arguments: ["-layout.lists", "classic"])
        showSection("Branches", in: app)
        XCTAssertTrue(item(app, "branch-main").waitForExistence(timeout: 15))

        assertClickingKeepsPosition(app, list: "branches-list", rows: ["topic-175", "topic-177", "topic-171"],
                                    accuracy: Self.lessThanOneRow)
    }

    func testClickingKeepsPositionInTheThreeColumnLayout() throws {
        try makeMixedBranches()
        let app = launch(appearance: "light", arguments: ["-layout.lists", "threeColumn"])
        showSection("Branches", in: app)
        XCTAssertTrue(item(app, "branch-main").waitForExistence(timeout: 15))

        assertClickingKeepsPosition(app, list: "branches-list", rows: ["topic-175", "topic-177", "topic-171"],
                                    accuracy: Self.lessThanOneRow)
    }

    /// With rows of two heights the list corrects its height estimate on the first click and settles by a few
    /// points. That is allowed; losing the place is not.
    private static let lessThanOneRow: CGFloat = 40

    func testBranchFoldersOpenAndClose() throws {
        try commitHistory("base")
        try git("branch", "feature/login")
        let app = launch(appearance: "light")
        showSection("Branches", in: app)
        let branch = item(app, "branch-feature/login")
        XCTAssertTrue(branch.waitForExistence(timeout: 15))
        let folder = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "branch-folder-local:feature/")).firstMatch

        folder.click()
        XCTAssertTrue(waitUntil { !branch.exists }, "clicking the folder closes it")
        folder.click()
        XCTAssertTrue(branch.waitForExistence(timeout: 5), "clicking it again opens it")

        item(app, "branches-collapse-all").firstMatch.click()
        XCTAssertTrue(waitUntil { !branch.exists }, "collapse all hides the branch")
        item(app, "branches-expand-all").firstMatch.click()
        XCTAssertTrue(branch.waitForExistence(timeout: 5), "expand all shows it again")
    }

    private func assertClickingKeepsPosition(_ app: XCUIApplication, list: String, rows: [String], accuracy: CGFloat = 2) {
        item(app, list).firstMatch.scroll(byDeltaX: 0, deltaY: -10_000)
        let first = item(app, "branch-\(rows[0])").firstMatch
        XCTAssertTrue(waitUntil { first.exists && first.isHittable }, "the bottom of the list is reached")
        Thread.sleep(forTimeInterval: 1) // the scroll settles

        for name in rows {
            let target = item(app, "branch-\(name)").firstMatch
            let before = target.frame.minY
            target.click()
            Thread.sleep(forTimeInterval: 1.5) // the branch's history loads, then the list would jump
            attachScreenshot(app, named: "branch-clicked-\(name)")
            XCTAssertTrue(target.exists && target.isHittable, "\(name) is still on screen")
            XCTAssertEqual(target.frame.minY, before, accuracy: accuracy, "the list did not move after clicking \(name)")
        }
    }

    func testChangesFoldersCollapseAndExpand() throws {
        try commitHistory("base")
        try FileManager.default.createDirectory(at: repository.appendingPathComponent("src"), withIntermediateDirectories: true)
        try write("src/a.txt", "a\n")
        try write("src/b.txt", "b\n")
        let app = launch(appearance: "light")
        XCTAssertTrue(item(app, "change-unstaged-src/a.txt").waitForExistence(timeout: 10))

        app.buttons["changes-collapse-all"].click()
        XCTAssertTrue(waitUntil { !self.item(app, "change-unstaged-src/a.txt").exists }, "collapse all hides the files")

        app.buttons["changes-expand-all"].click()
        XCTAssertTrue(item(app, "change-unstaged-src/a.txt").waitForExistence(timeout: 10), "expand all shows them again")
    }

    func testCollapsedChangesFoldersStayCollapsedAfterVisitingAnotherSection() throws {
        try commitHistory("base")
        try FileManager.default.createDirectory(at: repository.appendingPathComponent("src"), withIntermediateDirectories: true)
        try write("src/a.txt", "a\n")
        let app = launch(appearance: "light")
        XCTAssertTrue(item(app, "change-unstaged-src/a.txt").waitForExistence(timeout: 10))

        app.buttons["changes-collapse-all"].click()
        XCTAssertTrue(waitUntil { !self.item(app, "change-unstaged-src/a.txt").exists }, "collapse all hides the files")

        item(app, "section-History").click()
        XCTAssertTrue(item(app, "history-list").waitForExistence(timeout: 10))
        item(app, "section-Changes").click()
        XCTAssertTrue(item(app, "changes-list").waitForExistence(timeout: 10))

        XCTAssertFalse(item(app, "change-unstaged-src/a.txt").waitForExistence(timeout: 2), "the folder is still closed")
    }

    func testCancellingARunningFetch() throws {
        try commitHistory("base")
        try git("config", "core.sshCommand", "sleep 60 #")
        try git("remote", "add", "origin", "ssh://example.invalid/repo.git")
        let app = launch(appearance: "light")

        let fetch = app.buttons["fetch"]
        XCTAssertTrue(fetch.waitForExistence(timeout: 10))
        fetch.click()
        let cancel = app.buttons["cancel-operation"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "a running fetch can be cancelled")
        attachScreenshot(app, named: "fetching")
        cancel.click()

        XCTAssertTrue(waitUntil(timeout: 10) { !cancel.exists }, "the toolbar is idle again")
        XCTAssertFalse(app.textViews["error-text"].exists, "cancelling is not an error")
    }

    func testCommandLogShowsTheGitCommands() throws {
        try commitHistory("base")
        try write("base.txt", "edited\n")
        let app = launch(appearance: "light")
        let stage = app.buttons["stage-base.txt"]
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        stage.click()
        XCTAssertTrue(item(app, "change-staged-base.txt").waitForExistence(timeout: 10))

        app.typeKey("l", modifierFlags: [.command, .shift])

        let log = item(app, "command-log")
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["git add -- base.txt"].waitForExistence(timeout: 5))
        attachScreenshot(app, named: "command-log")

        item(app, "log-clear").click()
        XCTAssertTrue(waitUntil(timeout: 5) { !app.staticTexts["git add -- base.txt"].exists }, "Clear empties the panel")
        item(app, "log-close").click()
        XCTAssertTrue(waitUntil(timeout: 5) { !log.exists }, "the panel closes")
    }

    func testReflogUndoBringsTheCommitBack() throws {
        try commitHistory("one", "two")
        let app = launch(appearance: "light")
        showSection("Reflog", in: app)

        let undo = app.buttons["reflog-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        undo.click()

        XCTAssertTrue(waitUntil { (try? self.git("log", "--format=%s")) == "one" })
        undo.click() // the same call redoes it
        XCTAssertTrue(waitUntil { (try? self.git("log", "--format=%s")) == "two\none" })
    }

    func testStageTwoLinesOfAHunk() throws {
        let original = (1...12).map { "line \($0)" }.joined(separator: "\n") + "\n"
        try write("f.txt", original)
        try git("add", "-A")
        try git("commit", "-q", "-m", "base")
        try write("f.txt", original.replacingOccurrences(of: "line 3\n", with: "line 3 changed\n")
            .replacingOccurrences(of: "line 5\n", with: "line 5 changed\n"))
        let app = launch(appearance: "light")

        item(app, "change-unstaged-f.txt").click()
        let diff = app.tables["diff-view"]
        XCTAssertTrue(diff.waitForExistence(timeout: 10))
        // Rows: 4 header lines, the @@ line, then context. Pick the "-line 3" and "+line 3 changed" rows.
        let rows = diff.tableRows
        XCTAssertTrue(rows.element(boundBy: 8).waitForExistence(timeout: 5))
        let removed = diff.staticTexts.matching(NSPredicate(format: "value == %@", "-line 3")).firstMatch
        let added = diff.staticTexts.matching(NSPredicate(format: "value == %@", "+line 3 changed")).firstMatch
        XCTAssertTrue(removed.exists && added.exists, "the diff rows can be found")
        removed.click()
        app.typeKey(.downArrow, modifierFlags: .shift) // the "+" row follows the "-" row

        let stageLines = app.buttons["stage-lines"]
        XCTAssertTrue(stageLines.waitForExistence(timeout: 5))
        attachScreenshot(app, named: "line-selection")
        stageLines.click()

        XCTAssertTrue(waitUntil { (try? self.git("diff", "--cached", "-U0")) ?? "" != "" })
        let staged = try git("diff", "--cached", "-U0")
        XCTAssertTrue(staged.contains("+line 3 changed"))
        XCTAssertFalse(staged.contains("line 5"))
    }

    func testStageSingleLinesOfANewFile() throws {
        try commitHistory("base")
        try write("new.txt", "alpha\nbeta\ngamma\n")
        let app = launch(appearance: "light")

        item(app, "change-unstaged-new.txt").click()
        let diff = app.tables["diff-view"]
        XCTAssertTrue(diff.waitForExistence(timeout: 10))
        let beta = diff.staticTexts.matching(NSPredicate(format: "value == %@", "+beta")).firstMatch
        XCTAssertTrue(beta.waitForExistence(timeout: 5), "the diff rows can be found")
        beta.click()

        let stageLines = app.buttons["stage-lines"]
        XCTAssertTrue(stageLines.waitForExistence(timeout: 5), "a new file offers line staging")
        stageLines.click()

        XCTAssertTrue(waitUntil { (try? self.git("show", ":new.txt")) == "beta\n" || (try? self.git("show", ":new.txt")) == "beta" })
    }

    func testSettingsHasTabsForAccountNetworkEnvironmentAndTheme() throws {
        try commitHistory("base")
        let app = launch(appearance: "light")
        XCTAssertTrue(item(app, "palette-button").waitForExistence(timeout: 10))

        app.typeKey(",", modifierFlags: .command)

        let window = app.windows["Settings"].exists ? app.windows["Settings"] : app.windows.element(boundBy: 0)
        // macOS reopens Settings on the tab used last, so the tab is chosen here instead of assumed.
        // The sidebar rows are buttons identified by their tab name.
        func tab(_ name: String) -> XCUIElement {
            app.buttons["settings-tab-\(name)"]
        }
        for name in ["account", "network", "environment", "theme"] {
            XCTAssertTrue(tab(name).waitForExistence(timeout: 10), "\(name) sidebar row exists")
        }
        tab("account").click()
        XCTAssertTrue(app.textFields["settings-name"].waitForExistence(timeout: 10), "the Account tab edits the commit author")
        tab("network").click()
        XCTAssertTrue(item(app, "settings-ssl").waitForExistence(timeout: 5))
        tab("theme").click()
        XCTAssertTrue(item(app, "settings-dark").waitForExistence(timeout: 5))
        attachScreenshot(app, named: "settings-theme")
        _ = window
    }
}
