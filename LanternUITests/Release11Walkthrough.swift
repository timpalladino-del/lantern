import XCTest

/// Walks the 1.1 additions on demo data and saves a screenshot of each, so a release can be looked
/// over without tapping through by hand. Screenshots land in the folder named by SHOTS_DIR
/// (pass it to xcodebuild as TEST_RUNNER_SHOTS_DIR).
final class Release11Walkthrough: XCTestCase {
    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "Home", "-plan", "family6", "-settings.hasSeenWelcome", "YES"]
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func text(_ fragment: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", fragment)).firstMatch
    }

    /// Swipes up until the element is on screen, a few times at most.
    @discardableResult
    private func reveal(_ element: XCUIElement, swipes: Int = 8) -> Bool {
        for _ in 0..<swipes {
            if element.exists, element.isHittable { return true }
            app.swipeUp(velocity: .slow)
            pause(0.4)
        }
        return element.exists
    }

    private func tab(_ name: String) {
        let button = app.tabBars.buttons[name].firstMatch
        if button.waitForExistence(timeout: 8) { button.tap() }
        pause(1.0)
    }

    func testWalkthrough() throws {
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 20))
        pause(1.5)

        // This week's step
        XCTAssertTrue(reveal(text("This week's step")), "The weekly step section is on Home")
        app.swipeUp(velocity: .slow)
        pause(0.6)
        shot("01-weekly-step")

        // Gear: price, warranty and the total
        tab("Gear")
        let firstGear = app.cells.firstMatch
        XCTAssertTrue(firstGear.waitForExistence(timeout: 8))
        firstGear.tap()
        pause(1.0)
        app.buttons["Edit"].firstMatch.tap()
        pause(1.0)
        // The warranty switch first: once the number pad is up it sits on top of the switch.
        let warranty = app.switches["Has a warranty"].firstMatch
        XCTAssertTrue(reveal(warranty), "The warranty switch is in the gear editor")
        warranty.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        pause(0.8)
        XCTAssertTrue(text("Warranty until").waitForExistence(timeout: 3), "Turning the warranty on shows its date")
        shot("02-gear-edit")
        let price = app.textFields["Optional"].firstMatch
        XCTAssertTrue(reveal(price), "The price field is in the gear editor")
        price.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        pause(1.0)
        if app.keyboards.count == 0 { price.tap(); pause(1.0) }
        // Demo data keeps what an earlier run saved, so empty the field before typing.
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 14))
        app.typeText("1299")
        pause(0.6)
        shot("02b-gear-price")
        app.buttons["Save"].firstMatch.tap()
        pause(1.2)
        XCTAssertTrue(text("Price paid").waitForExistence(timeout: 5), "The detail screen shows the price")
        XCTAssertTrue(text("$1,299").exists)
        shot("03-gear-detail")
        app.navigationBars.buttons.firstMatch.tap()
        pause(1.0)
        XCTAssertTrue(reveal(text("recorded")), "The gear list totals what is recorded")
        shot("04-gear-total")

        // Supplies: import a spreadsheet
        tab("Supplies")
        app.buttons["More options"].firstMatch.tap()
        pause(0.8)
        let importItem = app.buttons["Import a spreadsheet"].firstMatch
        XCTAssertTrue(importItem.waitForExistence(timeout: 5), "Import is in the Supplies menu")
        importItem.tap()
        pause(1.2)
        XCTAssertTrue(app.buttons["Choose a CSV file"].waitForExistence(timeout: 5))
        shot("05-import-start")
        app.buttons["Cancel"].firstMatch.tap()
        pause(0.8)

        // Settings: refill reminders
        tab("Home")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        app.buttons["Settings"].firstMatch.tap()
        pause(1.0)
        shot("06-settings-top")
        if reveal(text("Lock with")) { shot("07-settings-lock") }
        XCTAssertTrue(reveal(text("Import supplies (CSV)")), "Import is in Settings too")
        shot("08-settings-import")
        app.navigationBars.buttons.firstMatch.tap()
        pause(0.8)

        // Outage mode, then the Dynamic Island with the app in the background
        tab("Toolkit")
        // Demo data arrives with an outage already running, so the row reads either way.
        let running = text("Power is out")
        let outage = running.waitForExistence(timeout: 3) ? running : text("Outage mode")
        XCTAssertTrue(reveal(outage), "Outage mode is on the Toolkit tab")
        outage.tap()
        pause(1.0)
        let start = app.buttons["Power just went out"].firstMatch
        if start.waitForExistence(timeout: 2) { start.tap() }
        pause(1.5)
        XCTAssertTrue(app.buttons["Power is back"].waitForExistence(timeout: 5), "The outage is running")
        shot("09-outage")
        XCUIDevice.shared.press(.home)
        pause(3.0)
        shot("10-dynamic-island")

        // Expanded island: touch and hold the pill.
        let island = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03))
        island.press(forDuration: 1.2)
        pause(1.5)
        shot("11-island-expanded")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        pause(1.0)

        // Lock Screen: lock, wake, photograph, then swipe back in.
        let lock = NSSelectorFromString("pressLockButton")
        if XCUIDevice.shared.responds(to: lock) {
            XCUIDevice.shared.perform(lock)
            pause(2.0)
            XCUIDevice.shared.press(.home)
            pause(2.5)
            shot("12-lock-screen")
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
                .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
            pause(1.5)
        }

        // Back in the app, end the outage so the Lock Screen clears.
        app.activate()
        pause(1.5)
        let back = app.buttons["Power is back"].firstMatch
        if back.waitForExistence(timeout: 5) { back.tap() }
        pause(1.5)
        shot("13-outage-ended")
    }

    /// Adds the Days covered widget to the Home Screen and photographs it.
    func testWidgetOnHomeScreen() throws {
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 20))
        pause(2.0)
        XCUIDevice.shared.press(.home)
        pause(2.0)

        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 1.6)
        pause(1.0)
        let edit = springboard.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "The Home Screen is in edit mode")
        edit.tap()
        pause(0.8)
        let add = springboard.buttons["Add Widget"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        pause(1.5)
        let search = springboard.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Lantern")
        pause(1.5)
        shot("20-widget-search")
        let result = springboard.cells.matching(NSPredicate(format: "label CONTAINS[c] %@", "Lantern")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "Lantern is in the widget gallery")
        result.tap()
        pause(1.5)
        shot("21-widget-gallery-small")
        springboard.swipeLeft()
        pause(1.0)
        shot("22-widget-gallery-medium")
        let addButton = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Add Widget")).firstMatch
        if addButton.waitForExistence(timeout: 4) { addButton.tap() }
        pause(1.5)
        let done = springboard.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 4) { done.tap() }
        pause(1.5)
        shot("23-widget-on-home-screen")
    }

    /// Pastes a small sheet into the importer. Put it on the simulator's pasteboard first:
    /// printf 'Item,Qty,Unit,Category,Expires\n...' | xcrun simctl pbcopy <device>
    func testImportFromPaste() throws {
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 20))
        tab("Supplies")
        app.buttons["More options"].firstMatch.tap()
        pause(0.8)
        app.buttons["Import a spreadsheet"].firstMatch.tap()
        pause(1.2)
        let paste = app.buttons["Paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "The importer offers Paste")
        paste.tap()
        pause(1.5)
        XCTAssertTrue(text("Ready to add").waitForExistence(timeout: 5), "A pasted sheet reaches the review step")
        shot("30-import-review")
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Add ")).firstMatch
        XCTAssertTrue(reveal(add), "The review step offers to add the rows")
        shot("31-import-add")
        add.tap()
        pause(1.5)
        XCTAssertTrue(text("added").waitForExistence(timeout: 5), "The rows land in Supplies")
        shot("32-import-done")
    }

    /// Turns the lock on, leaves and returns, and turns it off again. Needs Face ID enrolled on the
    /// simulator and something answering the checks, for example a loop posting
    /// com.apple.BiometricKit_Sim.pearl.match while the test runs.
    func testLockWithFaceID() throws {
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 20))
        app.buttons["Settings"].firstMatch.tap()
        pause(1.0)
        let lock = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "Lock with")).firstMatch
        XCTAssertTrue(reveal(lock), "The lock is in Settings")
        lock.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let on = NSPredicate(format: "value == %@", "1")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: on, evaluatedWith: lock)], timeout: 15), .completed, "The lock turns on after a check")
        shot("40-lock-on")

        XCUIDevice.shared.press(.home)
        pause(2.0)
        app.activate()
        pause(0.4)
        shot("41-lock-cover")
        let cover = text("Lantern is locked")
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: gone, evaluatedWith: cover)], timeout: 20), .completed, "A passing check uncovers the app")
        pause(1.0)
        shot("42-unlocked")

        // Leave the simulator as it was found.
        XCTAssertTrue(reveal(lock))
        lock.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let off = NSPredicate(format: "value == %@", "0")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: off, evaluatedWith: lock)], timeout: 15), .completed, "The lock turns off after a check")
    }
}
