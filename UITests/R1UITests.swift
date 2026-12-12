import XCTest

final class R1UITests: XCTestCase {
    @MainActor
    private func waitUntilHidden(_ element: XCUIElement) {
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 4), .completed)
    }

    @MainActor
    func testClickInExternalFixtureDismissesPanel() throws {
        guard ProcessInfo.processInfo.environment["R1_SHORTCUT_HOST_PATH"] != nil else {
            throw XCTSkip("Requires the disposable ShortcutHost fixture registered with LaunchServices.")
        }
        let host = XCUIApplication(bundleIdentifier: "com.sleepworks.r1.shortcuthost")
        host.launch()
        defer { host.terminate() }
        let app = launchFixture()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let input = host.textViews["r1.fixtureText"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.click()
        waitUntilHidden(panel)
        XCTAssertEqual(input.value as? String, "R1 clipboard verification 2026-10-13")
    }

    @MainActor
    func testOverflowingHistoryNeverDisplaysScrollbars() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("r1-overflow-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixtures: [[String: Any]] = (0..<30).map { index in
            ["id": UUID().uuidString, "text": "Isolated scroll fixture \(index)", "kind": "text",
             "createdAt": Date().timeIntervalSinceReferenceDate, "capturedAt": Date().timeIntervalSinceReferenceDate, "isFavorite": false]
        }
        try JSONSerialization.data(withJSONObject: fixtures).write(to: directory.appendingPathComponent("history.json"))
        let app = XCUIApplication()
        app.launchArguments = ["--isolated-demo"]
        app.launchEnvironment["R1_TEST_DIRECTORY"] = directory.path
        app.launch()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertEqual(panel.scrollBars.count, 0)
    }
    @MainActor
    private func launchFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--isolated-demo"]
        app.launchEnvironment["R1_TEST_DIRECTORY"] = NSTemporaryDirectory() + "r1-panel-ui-" + UUID().uuidString
        app.launch()
        return app
    }

    @MainActor
    func testPanelIsOnlyWindowAndHeaderHasNoExtraExplanation() {
        let app = launchFixture()
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertFalse(app.windows["library"].exists)
        XCTAssertFalse(panel.buttons["quick.privacy"].exists)
        XCTAssertFalse(panel.buttons["quick.details"].exists)
        XCTAssertFalse(panel.descendants(matching: .any)["quick.ai"].exists)
        app.terminate()
    }

    @MainActor
    func testTabCyclesTypeFiltersWithoutFocusingSearch() {
        let app = launchFixture()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let search = panel.textFields["quick.search"]
        panel.typeKey(.tab, modifierFlags: [])
        XCTAssertTrue(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
        XCTAssertFalse(panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].exists)
        panel.typeKey(.tab, modifierFlags: [])
        XCTAssertTrue(panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].exists)
        XCTAssertFalse(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
        panel.typeKey(.tab, modifierFlags: .shift)
        XCTAssertTrue(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
        XCTAssertEqual(search.value as? String, "")
        panel.typeKey("f", modifierFlags: .command)
        panel.typeText("SwiftUI")
        XCTAssertEqual(search.value as? String, "SwiftUI")
        panel.typeKey(.downArrow, modifierFlags: [])
        panel.typeKey(.delete, modifierFlags: [])
        XCTAssertEqual(search.value as? String, "SwiftUI")
        XCTAssertFalse(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
    }

    @MainActor
    func testBlankCardAreaReturnsSearchFocusToCardsWithoutClearingQuery() {
        let app = launchFixture()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let search = panel.textFields["quick.search"]
        search.click(); search.typeText("SwiftUI")
        let strip = panel.descendants(matching: .any).matching(identifier: "quick.cardStrip").firstMatch
        XCTAssertTrue(strip.exists)
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).click()
        panel.typeKey(.delete, modifierFlags: [])
        XCTAssertEqual(search.value as? String, "SwiftUI")
        XCTAssertFalse(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
    }

    @MainActor
    func testApplicationAndTypeFiltersIntersectAndClearIndependently() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("r1-app-filter-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sources = ["com.apple.Safari", "com.apple.Safari", "com.google.Chrome"]
        let ids = (0..<3).map { _ in UUID().uuidString }
        var entries: [[String: Any]] = []
        for index in 0..<3 {
            let source: [String: String] = ["name": index == 2 ? "Google Chrome" : "Safari", "bundleIdentifier": sources[index]]
            var entry: [String: Any] = ["id": ids[index], "createdAt": 1, "capturedAt": 1, "isFavorite": false]
            entry["text"] = index == 0 ? "text" : "https://example.com/\(index)"
            entry["kind"] = index == 0 ? "text" : "link"
            entry["source"] = source
            entries.append(entry)
        }
        try JSONSerialization.data(withJSONObject: entries).write(to: directory.appendingPathComponent("history.json"))
        let app = XCUIApplication()
        app.launchArguments = ["--isolated-demo"]
        app.launchEnvironment["R1_TEST_DIRECTORY"] = directory.path
        app.launch()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        panel.buttons["quick.applications"].click()
        app.buttons["quick.application.bundle:com.apple.Safari"].click()
        panel.buttons["quick.type.link"].click()
        XCTAssertFalse(panel.buttons["quick.card-" + ids[0]].exists)
        XCTAssertTrue(panel.buttons["quick.card-" + ids[1]].exists)
        XCTAssertFalse(panel.buttons["quick.card-" + ids[2]].exists)
        panel.buttons["quick.applications"].click()
        app.buttons["quick.application.clear"].click()
        XCTAssertTrue(panel.buttons["quick.type.link"].isSelected)
        XCTAssertTrue(panel.buttons["quick.card-" + ids[1]].exists)
        XCTAssertTrue(panel.buttons["quick.card-" + ids[2]].exists)
    }

    @MainActor
    func testSourceShortcutWrapsAndTypeAndSourceShortcutsExitFavorites() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("r1-source-shortcut-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ids = (0..<4).map { _ in UUID().uuidString }
        let entries: [[String: Any]] = (0..<4).map { index in
            var value: [String: Any] = ["id": ids[index], "text": "fixture \(index)", "kind": "text",
                                      "createdAt": 1, "capturedAt": 1, "isFavorite": index == 0]
            if index < 3 { value["source"] = ["name": index < 2 ? "Alpha" : "Beta"] }
            return value
        }
        try JSONSerialization.data(withJSONObject: entries).write(to: directory.appendingPathComponent("history.json"))
        let app = XCUIApplication()
        app.launchArguments = ["--isolated-demo"]
        app.launchEnvironment["R1_TEST_DIRECTORY"] = directory.path
        app.launch()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let favorites = panel.buttons["quick.favorites"]
        let sources = panel.buttons["quick.applications"]
        panel.typeKey("d", modifierFlags: [.command, .shift])
        XCTAssertTrue(favorites.isSelected)
        panel.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertFalse(favorites.isSelected)
        XCTAssertEqual(sources.value as? String, "Alpha")
        XCTAssertTrue(panel.buttons["quick.card-" + ids[1]].exists)
        sources.click()
        app.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertEqual(sources.value as? String, "Beta")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertEqual(sources.value as? String, "未知来源")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertEqual(sources.value as? String, "全部应用")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        panel.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertEqual(sources.value as? String, "Beta")
        panel.typeKey("d", modifierFlags: [.command, .shift])
        XCTAssertTrue(favorites.isSelected)
        panel.typeKey(.tab, modifierFlags: [])
        XCTAssertFalse(favorites.isSelected)
        XCTAssertTrue(panel.buttons["quick.type.text"].isSelected)
        XCTAssertEqual(sources.value as? String, "全部应用")
        panel.typeKey("g", modifierFlags: [.command, .shift])
        panel.typeKey("g", modifierFlags: [.command, .shift])
        panel.typeKey("f", modifierFlags: .command)
        panel.typeText("fixture")
        panel.typeKey("d", modifierFlags: [.command, .shift])
        sources.click()
        app.typeKey("g", modifierFlags: [.option, .shift])
        XCTAssertFalse(app.textFields["quick.application.search"].exists)
        XCTAssertEqual(sources.value as? String, "全部应用")
        XCTAssertTrue(favorites.isSelected, "Clearing source alone must preserve favorites")
        XCTAssertTrue(panel.buttons["quick.type.text"].isSelected)
        XCTAssertEqual(panel.textFields["quick.search"].value as? String, "fixture")
        XCTAssertTrue(panel.buttons["quick.card-" + ids[0]].exists)
    }

    @MainActor
    func testSettingsCombinesPermissionGuideAndIsolatedLoginToggle() {
        let app = launchFixture()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        panel.typeKey(",", modifierFlags: .command)
        let settings = app.windows.matching(identifier: "r1.settings").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        let permission = settings.descendants(matching: .any).matching(identifier: "settings.permissionToggle").firstMatch
        XCTAssertTrue(permission.exists)
        XCTAssertFalse(permission.isEnabled)
        XCTAssertTrue(settings.buttons["settings.revealApplication"].exists)
        XCTAssertFalse(settings.buttons["settings.revealApplication"].isEnabled)
        let login = settings.descendants(matching: .any).matching(identifier: "settings.launchAtLogin").firstMatch
        XCTAssertTrue(login.exists)
        login.click()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 1 OR value == '1'"), object: login)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 3), .completed)
        login.click()
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 0 OR value == '0'"), object: login)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 3), .completed)
        settings.buttons["settings.done"].click()
        XCTAssertTrue(panel.waitForExistence(timeout: 3))
    }

    @MainActor
    func testRenameUsesSeparateWindowAndPreservesOriginalCardContent() {
        let app = launchFixture()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        panel.typeKey(.rightArrow, modifierFlags: [])
        panel.typeKey("r", modifierFlags: .command)
        let rename = app.windows.matching(identifier: "r1.rename").firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        let name = rename.textFields["rename.name"]
        XCTAssertTrue(name.exists)
        XCTAssertEqual(name.value as? String, "developer.apple.com")
        name.click(); name.typeKey("a", modifierFlags: .command); name.typeText("Renamed link card")
        rename.buttons["rename.save"].click()
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let card = panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"]
        XCTAssertTrue(card.label.contains("Renamed link card"))
        XCTAssertTrue(card.label.contains("https://developer.apple.com/swiftui/"))
        XCTAssertTrue(card.isSelected)
    }

    @MainActor
    func testCommandShiftDTogglesFavoritesAndKeepsPanelOpen() {
        let app = launchFixture()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        panel.typeKey("d", modifierFlags: .command)
        panel.typeKey("d", modifierFlags: [.command, .shift])
        XCTAssertTrue(panel.exists)
        XCTAssertTrue(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
        XCTAssertFalse(panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].exists)
        panel.typeKey("d", modifierFlags: [.command, .shift])
        XCTAssertTrue(panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].exists)
        XCTAssertTrue(panel.exists)
    }

    @MainActor
    func testVisibleTypeTabsFilterCards() {
        let app = launchFixture()
        defer { app.terminate() }
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        panel.buttons["quick.type.link"].click()
        XCTAssertTrue(panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].exists)
        XCTAssertFalse(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
        panel.buttons["quick.type.text"].click()
        XCTAssertFalse(panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].exists)
        XCTAssertTrue(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
    }

    @MainActor
    func testSingleClickReturnAndNumberAllDismissPanel() {
        for action in ["click", "return", "number"] {
            let app = launchFixture()
            let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
            XCTAssertTrue(panel.waitForExistence(timeout: 10))
            switch action {
            case "click": panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].click()
            case "return": panel.typeKey(.return, modifierFlags: [])
            default: panel.typeKey("1", modifierFlags: .command)
            }
            waitUntilHidden(panel)
            app.terminate()
        }
    }

    @MainActor
    func testBackspaceDeletesCardButOnlyEditsFocusedSearch() {
        let app = launchFixture()
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let search = panel.textFields["quick.search"]
        search.click()
        search.typeText("SwiftUIx")
        search.typeKey(.delete, modifierFlags: [])
        let first = panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"]
        XCTAssertTrue(first.exists)
        panel.typeKey(.downArrow, modifierFlags: [])
        panel.typeKey(.delete, modifierFlags: [])
        XCTAssertFalse(first.exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertFalse(first.exists)
        app.terminate()
    }

    @MainActor
    func testNumberShortcutUsesFilteredVisibleOrderAndReturnCopies() {
        let app = launchFixture()
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        panel.typeKey("2", modifierFlags: .command)
        waitUntilHidden(panel)
        app.typeKey("v", modifierFlags: [.command, .shift])
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let search = panel.textFields["quick.search"]
        search.click()
        search.typeText("https://")
        XCTAssertTrue(panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"].exists)
        XCTAssertFalse(panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"].exists)
        panel.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(panel.exists)
        panel.typeKey("1", modifierFlags: .command)
        waitUntilHidden(panel)
        app.typeKey("v", modifierFlags: [.command, .shift])
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        panel.textFields["quick.search"].click()
        panel.textFields["quick.search"].typeText("https://")
        panel.typeKey(.return, modifierFlags: [])
        waitUntilHidden(panel)
        app.terminate()
    }

    @MainActor
    func testEmptySearchArrowsAndRangeSelection() {
        let app = launchFixture()
        let panel = app.descendants(matching: .any).matching(identifier: "r1.quickPanel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        let first = panel.buttons["quick.card-11111111-1111-1111-1111-111111111111"]
        let second = panel.buttons["quick.card-22222222-2222-2222-2222-222222222222"]
        let third = panel.buttons["quick.card-33333333-3333-3333-3333-333333333333"]
        panel.textFields["quick.search"].click()
        panel.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertTrue(second.isSelected)
        panel.typeKey(.rightArrow, modifierFlags: .shift)
        XCTAssertTrue(second.isSelected)
        XCTAssertTrue(third.isSelected)
        panel.menuButtons["quick.actions"].click()
        XCTAssertTrue(app.menuItems["quick.copy"].exists)
        XCTAssertFalse(app.menuItems["quick.copy"].isEnabled)
        XCTAssertFalse(app.menuItems["quick.paste"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        panel.typeKey("d", modifierFlags: .command)
        panel.typeKey(.delete, modifierFlags: [])
        XCTAssertFalse(second.exists)
        XCTAssertFalse(third.exists)
        XCTAssertTrue(first.exists)
        app.terminate()
    }
}
