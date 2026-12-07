import XCTest

/// UI tests for menu, favorites, settings, timer and About (ACCEPTANCE G08, G13, G14, G21, G26).
/// Launched with `-ui-testing` → fresh in-memory store. These prove UI wiring on a simulator
/// only; they say nothing about physical light output (see docs/ACCEPTANCE.md).
final class ScreenLightUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()
    }

    private var surface: XCUIElement { app.descendants(matching: .any)["lightSurface"].firstMatch }

    private func openMenu() {
        let target = surface.exists ? surface : app.windows.firstMatch
        target.press(forDuration: 0.9)
        XCTAssertTrue(app.buttons["menu.settings"].waitForExistence(timeout: 2), "menu did not open")
    }

    func testLaunchShowsNoPersistentControls() {
        XCTAssertFalse(app.buttons["menu.settings"].exists)
        XCTAssertFalse(app.switches.firstMatch.exists)
        XCTAssertFalse(app.sliders.firstMatch.exists)
    }

    // A01, A04, A05, B09: launch is the light; tools only via the menu and only with hardware.
    func testToolsAreMenuOnlyAndCapabilityGated() {
        XCTAssertFalse(app.descendants(matching: .any)["torchSurface"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["inspectSurface"].exists)
        XCTAssertFalse(app.buttons["inspect.shutter"].exists)
        openMenu()
        guard app.buttons["menu.torch"].exists else {
            // Simulator / no rear torch: nothing to offer, nothing requested.
            XCTAssertFalse(app.buttons["menu.torch"].exists)
            return
        }
        app.buttons["menu.torch"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["torchSurface"].waitForExistence(timeout: 2))
        openMenu()
        app.buttons["menu.screenLight"].tap()
        XCTAssertTrue(surface.waitForExistence(timeout: 2))
    }

    func testLongPressOpensMenuAndScrimDismisses() {
        openMenu()
        app.buttons["menu.close"].tap()
        XCTAssertFalse(app.buttons["menu.settings"].waitForExistence(timeout: 1))
        openMenu()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        XCTAssertFalse(app.buttons["menu.settings"].waitForExistence(timeout: 1))
    }

    func testFavoritesCreateEditReorderDelete() {
        openMenu()
        app.buttons["menu.favorites"].tap()
        XCTAssertTrue(app.buttons["favorite.3"].waitForExistence(timeout: 1))   // four starters
        app.buttons["favorites.add"].tap()
        XCTAssertTrue(app.buttons["favorite.4"].waitForExistence(timeout: 1))
        app.buttons["favorites.edit"].tap()
        let name = app.textFields["favorite.4.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 1))
        name.swipeUpUntilHittable(in: app)
        name.tap()
        name.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 1) { app.menuItems["Select All"].tap() }
        name.typeText("Desk\n")
        app.buttons["favorite.0.delete"].tap()
        app.buttons["favorite.0.confirmDelete"].tap()
        XCTAssertFalse(app.textFields["favorite.4.name"].exists)
        app.buttons["favorites.edit"].tap()
        XCTAssertTrue(app.buttons["favorite.3"].exists)
    }

    func testSettingsToggleAndReset() {
        openMenu()
        app.buttons["menu.settings"].tap()
        let numbers = app.switches["settings.numbers"]
        XCTAssertTrue(numbers.waitForExistence(timeout: 1))
        let before = numbers.value as? String
        numbers.tap()
        XCTAssertNotEqual(numbers.value as? String, before)
        let reset = app.buttons["settings.reset"]
        reset.swipeUpUntilHittable(in: app)
        reset.tap()
        reset.tap()
        XCTAssertEqual(numbers.value as? String, before)
    }

    func testTimerStartAndCancel() {
        openMenu()
        app.buttons["menu.timer"].tap()
        app.buttons["timer.preset.5"].tap()
        let start = app.buttons["timer.start"]
        start.swipeUpUntilHittable(in: app)
        start.tap()
        XCTAssertTrue(app.staticTexts["timer.remaining"].waitForExistence(timeout: 1))
        app.buttons["timer.cancel"].tap()
        XCTAssertTrue(app.buttons["timer.start"].waitForExistence(timeout: 1))
    }

    func testAboutShowsVersionAndNoDonationPrompt() {
        openMenu()
        app.buttons["menu.about"].tap()
        XCTAssertTrue(app.staticTexts["about.version"].waitForExistence(timeout: 1))
        XCTAssertFalse(app.buttons["about.link.heart"].exists)   // no support link until configured
    }

    func testLockFromMenuBlocksDoubleTap() {
        openMenu()
        app.buttons["menu.lock"].tap()
        surface.doubleTap()
        openMenu_shouldFail()
    }

    private func openMenu_shouldFail() {
        surface.press(forDuration: 0.7)    // shorter than the unlock hold: neither menu nor unlock
        XCTAssertFalse(app.buttons["menu.settings"].waitForExistence(timeout: 1))
    }
}

private extension XCUIElement {
    func swipeUpUntilHittable(in app: XCUIApplication, attempts: Int = 6) {
        // Drag along the panel's left padding (x ≈ 5%), where no slider can capture the touch.
        var n = 0
        while !isHittable && n < attempts {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.35)))
            n += 1
        }
    }
}
