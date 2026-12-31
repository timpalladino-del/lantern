import XCTest
import StoreKitTest

/// The one thing Lantern sells: Whole House, paid once. Buys it through the local StoreKit
/// configuration and checks what the paywall and Settings say before and after, and what someone
/// who still holds a yearly plan from before 1.1 sees. Needs an iOS 27 simulator: on the iOS 26.5
/// one the local store refuses the test session ("notEntitled").
/// Screenshots land in the folder named by SHOTS_DIR (pass it to xcodebuild as TEST_RUNNER_SHOTS_DIR).
final class WholeHousePurchase: XCTestCase {
    private var app: XCUIApplication!
    private var session: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = true
        session = try SKTestSession(configurationFileNamed: "Lantern")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-tab", "Home", "-settings.hasSeenWelcome", "YES"]
    }

    override func tearDownWithError() throws {
        // Leave the simulator owning nothing, so the next run starts free.
        session.clearTransactions()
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

    @discardableResult
    private func reveal(_ element: XCUIElement, swipes: Int = 10) -> Bool {
        for _ in 0..<swipes {
            if element.exists, element.isHittable { return true }
            app.swipeUp(velocity: .slow)
            pause(0.4)
        }
        return element.exists
    }

    private func openSettings() {
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 20))
        app.buttons["Settings"].firstMatch.tap()
        pause(1.0)
    }

    func testBuyWholeHouse() throws {
        app.launch()
        openSettings()

        // Before: the free version, and one button.
        let unlock = app.buttons["Unlock Whole House"].firstMatch
        XCTAssertTrue(reveal(unlock), "Settings offers Whole House")
        XCTAssertFalse(app.buttons["Manage subscription"].exists, "Nothing to manage without a yearly plan")
        shot("50-settings-free")

        unlock.tap()
        let buy = app.buttons["Unlock Whole House"].firstMatch
        XCTAssertTrue(text("Pay once. Cover the whole house.").waitForExistence(timeout: 8), "The paywall opens")
        XCTAssertTrue(text("$15.99 once").waitForExistence(timeout: 8), "The price is on the paywall, once")
        XCTAssertFalse(text("free trial").exists, "No trial")
        XCTAssertFalse(text("per year").exists, "No yearly price")
        XCTAssertFalse(text("Duo").exists, "No yearly plans on offer")
        pause(0.8)
        shot("51-paywall")
        app.swipeUp(velocity: .slow)
        pause(0.6)
        shot("52-paywall-bottom")

        // Buy it. The paywall closes itself once the purchase lands.
        XCTAssertTrue(reveal(buy))
        buy.tap()
        let paywallGone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: paywallGone, evaluatedWith: text("$15.99 once"))], timeout: 20), .completed,
                       "The paywall closes after the purchase")
        pause(1.0)

        // After: Settings names the plan, stops offering it, and has no subscription to manage.
        XCTAssertTrue(text("Paid once, yours to keep").waitForExistence(timeout: 8), "Settings says it is paid for")
        XCTAssertFalse(app.buttons["Unlock Whole House"].exists, "Nothing left to unlock")
        XCTAssertFalse(app.buttons["Manage subscription"].exists)
        shot("53-settings-owned")

        // Home no longer says anyone is left out.
        app.navigationBars.buttons.firstMatch.tap()
        pause(1.0)
        XCTAssertFalse(text("Your plan covers").exists, "Everyone is covered")
        shot("54-home-owned")
    }

    /// Someone who subscribed before 1.1: the plan still counts, and Settings shows the way over.
    @MainActor
    func testYearlyPlanIsHonoredAndCanSwitch() async throws {
        _ = try await session.buyProduct(identifier: "io.kismetstudio.lantern.duo")
        app.launch()
        openSettings()
        let switchOver = app.buttons["Switch to Whole House"].firstMatch
        XCTAssertTrue(reveal(switchOver), "A yearly subscriber is offered Whole House")
        XCTAssertTrue(text("Your yearly plan keeps working").exists, "And told the plan still works")
        XCTAssertTrue(text("Manage subscription").exists, "With the way to cancel in view")
        shot("55-settings-duo")

        switchOver.tap()
        XCTAssertTrue(text("cancel your yearly plan").waitForExistence(timeout: 8), "The paywall says to cancel the yearly plan afterwards")
        pause(0.8)
        shot("56-paywall-duo")
        let buy = app.buttons["Unlock Whole House"].firstMatch
        XCTAssertTrue(reveal(buy))
        buy.tap()
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: gone, evaluatedWith: text("$15.99 once"))], timeout: 20), .completed)
        pause(1.0)

        // Owns both now: Settings says the yearly plan is no longer needed.
        XCTAssertTrue(text("you no longer need it").waitForExistence(timeout: 8), "Settings says the yearly plan can go")
        XCTAssertTrue(text("Manage subscription").exists)
        shot("57-settings-both")
    }
}
