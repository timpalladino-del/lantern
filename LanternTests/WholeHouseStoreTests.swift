import XCTest
import StoreKit
import StoreKitTest
@testable import Lantern

/// The purchase itself, run against the local StoreKit configuration: the product loads at its price,
/// buying it covers everyone, and a yearly plan from before 1.1 still counts. Needs an iOS 27 simulator:
/// on the iOS 26.5 one the local store refuses the test session ("notEntitled").
@MainActor
final class WholeHouseStoreTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        let config = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Config/Lantern.storekit")
        session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        await PlanStore.shared.refresh()
    }

    override func tearDown() async throws {
        // Leave the process owning nothing, so the other tests still start free.
        session.clearTransactions()
        await PlanStore.shared.refresh()
    }

    func testBuyingWholeHouseCoversEveryone() async throws {
        let store = PlanStore.shared
        XCTAssertEqual(store.plan, .free)

        await store.loadProducts()
        XCTAssertEqual(store.products.map(\.id), ["io.kismetstudio.lantern.wholehouse"], "One thing is on sale")
        XCTAssertEqual(store.products.first?.type, .nonConsumable, "It is bought once, not subscribed to")
        XCTAssertEqual(store.price(for: .wholeHouse), "$15.99")

        let bought = await store.purchase(.wholeHouse)
        XCTAssertTrue(bought)
        XCTAssertNil(store.lastError)
        XCTAssertEqual(store.plan, .wholeHouse)
        XCTAssertFalse(store.hasYearlyPlan)
        XCTAssertTrue(store.covers(peopleCount: 12))
        XCTAssertTrue(store.coversPerson(at: 11))
        XCTAssertTrue(store.canAddItem(currentCount: 500))
        XCTAssertTrue(store.canAddKit(currentCount: 9))
        XCTAssertNil(store.reasonForAdding(personNumber: 12))
    }

    func testAYearlyPlanStillCountsAndCanSwitch() async throws {
        let store = PlanStore.shared
        // Subscribe to Duo the way a 1.0.1 phone did.
        let yearly = try await Product.products(for: ["io.kismetstudio.lantern.duo"])
        let duo = try XCTUnwrap(yearly.first)
        guard case .success(.verified(let subscribed)) = try await duo.purchase() else { return XCTFail("Duo did not go through") }
        await subscribed.finish()
        await store.refresh()
        XCTAssertEqual(store.plan, .duo, "A plan bought before 1.1 is still honored")
        XCTAssertTrue(store.hasYearlyPlan)
        XCTAssertTrue(store.covers(peopleCount: 2))
        XCTAssertFalse(store.covers(peopleCount: 3))
        XCTAssertEqual(store.reasonForAdding(personNumber: 3), .morePeople)
        XCTAssertTrue(store.canAddItem(currentCount: 500))

        await store.loadProducts()
        let bought = await store.purchase(.wholeHouse)
        XCTAssertTrue(bought)
        XCTAssertEqual(store.plan, .wholeHouse)
        XCTAssertTrue(store.hasYearlyPlan, "Still subscribed too, so Settings can say to cancel it")
        XCTAssertTrue(store.covers(peopleCount: 3))
    }
}
