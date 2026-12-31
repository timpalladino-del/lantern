import XCTest
@testable import Lantern

@MainActor
final class PlanTests: XCTestCase {
    func testOrderAndLimits() {
        XCTAssertTrue(Plan.free < Plan.duo)
        XCTAssertTrue(Plan.duo < Plan.family6)
        XCTAssertTrue(Plan.family6 < Plan.family10)
        XCTAssertTrue(Plan.family10 < Plan.group50)
        XCTAssertTrue(Plan.group50 < Plan.wholeHouse)
        XCTAssertEqual(Plan.free.maxPeople, 1)
        XCTAssertEqual(Plan.duo.maxPeople, 2)
        XCTAssertEqual(Plan.family6.maxPeople, 6)
        XCTAssertEqual(Plan.family10.maxPeople, 10)
        XCTAssertEqual(Plan.group50.maxPeople, 10)
        XCTAssertEqual(Plan.wholeHouse.maxPeople, .max)
    }

    /// One thing is on sale: Whole House, paid once.
    func testWholeHouseIsWhatIsSold() {
        XCTAssertEqual(Plan.sold, .wholeHouse)
        XCTAssertEqual(Plan.sold.productID, "io.kismetstudio.lantern.wholehouse")
        XCTAssertEqual(Plan.sold.title, "Whole House")
        XCTAssertEqual(Plan.sold.fallbackPrice, "$15.99")
        XCTAssertTrue(Plan.sold.isPaid)
        XCTAssertFalse(Plan.sold.isYearly)
    }

    /// The yearly plans sold before 1.1 are still recognized, so nobody who paid loses anything.
    func testYearlyPlansAreStillHonored() {
        for p in [Plan.duo, .family6, .family10, .group50] {
            XCTAssertTrue(p.isPaid)
            XCTAssertTrue(p.isYearly)
            XCTAssertTrue(p < Plan.sold)
        }
        XCTAssertFalse(Plan.free.isYearly)
        XCTAssertEqual(Plan(productID: "io.kismetstudio.lantern.duo"), .duo)
        XCTAssertEqual(Plan(productID: "io.kismetstudio.lantern.family6"), .family6)
        XCTAssertEqual(Plan(productID: "io.kismetstudio.lantern.family10"), .family10)
    }

    func testProductIDsRoundTrip() {
        for p in Plan.allCases where p != .free {
            XCTAssertEqual(Plan(productID: p.productID!), p)
        }
        XCTAssertNil(Plan(productID: "io.kismetstudio.lantern.nope"))
        XCTAssertEqual(Plan.allCases.compactMap(\.productID).count, 5)
        XCTAssertEqual(Set(Plan.allCases.compactMap(\.productID)).count, 5)
    }

    func testFreeGates() {
        let store = PlanStore.shared   // fresh process: no entitlements, so Free
        XCTAssertEqual(store.plan, .free)
        XCTAssertFalse(store.hasYearlyPlan)
        XCTAssertTrue(store.canAddItem(currentCount: 49))
        XCTAssertFalse(store.canAddItem(currentCount: 50))
        XCTAssertTrue(store.canAddItems(10, currentCount: 40))
        XCTAssertFalse(store.canAddItems(11, currentCount: 40))
        XCTAssertTrue(store.covers(peopleCount: 1))
        XCTAssertFalse(store.covers(peopleCount: 2))
        XCTAssertTrue(store.coversPerson(at: 0))
        XCTAssertFalse(store.coversPerson(at: 1))
        XCTAssertNil(store.reasonForAdding(personNumber: 1))
        XCTAssertEqual(store.reasonForAdding(personNumber: 2), .secondPerson(coveredDays: nil))
    }
}
