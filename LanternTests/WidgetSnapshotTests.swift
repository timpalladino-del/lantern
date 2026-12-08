import XCTest
import SwiftData
@testable import Lantern

@MainActor
final class WidgetSnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(food: Double, water: Double, medicine: Double? = nil, runsOut: Date? = nil, people: Bool = true) -> WidgetSnapshot {
        WidgetSnapshot(targetDays: 14, hasPeople: people, foodDays: food, waterDays: water, medicineDays: medicine,
                       medicineRunsOut: runsOut, stepTitle: nil, stepSymbol: nil, updatedAt: now)
    }

    func testHeadlineNamesTheLineThatRunsOutFirst() {
        XCTAssertEqual(snapshot(food: 9.5, water: 4).headline(at: now), "Water runs out first, in 4.0 days")
        XCTAssertEqual(snapshot(food: 0.4, water: 4).headline(at: now), "Food runs out first, today")
        XCTAssertEqual(snapshot(food: 20, water: 14).headline(at: now), "Covered for 14 days")
        XCTAssertEqual(snapshot(food: 0, water: 0, people: false).headline(at: now), "Add yourself to start")
        XCTAssertTrue(snapshot(food: 20, water: 14).isCovered(at: now))
        XCTAssertFalse(snapshot(food: 20, water: 13.9).isCovered(at: now))
    }

    func testMedicationCountsDownBetweenVisits() {
        let s = snapshot(food: 20, water: 20, medicine: 10, runsOut: now.addingTimeInterval(10 * 86_400))
        XCTAssertEqual(s.medicineDays(at: now) ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(s.medicineDays(at: now.addingTimeInterval(3 * 86_400)) ?? 0, 7, accuracy: 0.001)
        XCTAssertEqual(s.medicineDays(at: now.addingTimeInterval(30 * 86_400)), 0)
        XCTAssertEqual(s.weakest(at: now.addingTimeInterval(3 * 86_400))?.title, "Medication")
        // No run-out date: the count as written stands.
        XCTAssertEqual(snapshot(food: 20, water: 20, medicine: 10).medicineDays(at: now.addingTimeInterval(3 * 86_400)), 10)
        XCTAssertEqual(snapshot(food: 20, water: 20).lines(at: now).map(\.title), ["Food", "Water"])
    }

    func testFractionsStayInRange() {
        let s = snapshot(food: 28, water: 7)
        let lines = s.lines(at: now)
        XCTAssertEqual(s.fraction(lines[0]), 1)
        XCTAssertEqual(s.fraction(lines[1]), 0.5, accuracy: 0.001)
    }

    func testDayText() {
        XCTAssertEqual(WidgetSnapshot.daysText(14.4), "14 days")
        XCTAssertEqual(WidgetSnapshot.daysText(4.5), "4.5 days")
        XCTAssertEqual(WidgetSnapshot.daysText(0.5), "under a day")
        XCTAssertEqual(WidgetSnapshot.daysText(0), "0 days")
        XCTAssertEqual(WidgetSnapshot.shortDays(14.4), "14d")
        XCTAssertEqual(WidgetSnapshot.shortDays(4.5), "4.5d")
        XCTAssertEqual(WidgetSnapshot.shortDays(0.5), "<1d")
        XCTAssertEqual(ReadinessCalculator.formatDays(4.5), "4.5 days")
    }

    func testSaveAndLoadRoundTripAndSkipUnchanged() throws {
        let suite = "lantern.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(WidgetSnapshot.load(from: defaults))
        let first = snapshot(food: 9.5, water: 4)
        XCTAssertTrue(first.save(to: defaults))
        XCTAssertEqual(WidgetSnapshot.load(from: defaults), first)
        var later = first
        later.updatedAt = now.addingTimeInterval(600)
        XCTAssertFalse(later.save(to: defaults), "Same numbers should not reload the widget")
        later.waterDays = 5
        XCTAssertTrue(later.save(to: defaults))
        XCTAssertEqual(WidgetSnapshot.load(from: defaults)?.waterDays, 5)
    }

    func testBridgeBuildsFromTheHousehold() throws {
        let container = try AppSchema.container(inMemory: true)
        let context = ModelContext(container)
        let h = Household(adults: 0, children: 0, pets: 0, targetDays: 14)
        context.insert(h)
        let p = Person(name: "Sam", age: 40)
        p.household = h
        context.insert(p)
        let m = Medication(name: "Insulin", dosesPerDay: 1, unitsPerDose: 1, unitsOnHand: 4, isCritical: true)
        m.supplyCountedAt = now
        m.person = p
        context.insert(m)
        let water = SupplyItem(name: "Water", category: .water, quantity: 7, unit: "gal")
        context.insert(water)

        let open = WidgetBridge.snapshot(items: [water], tasks: [], household: h, lockEnabled: false, now: now)
        XCTAssertTrue(open.hasPeople)
        XCTAssertEqual(open.waterDays, 7, accuracy: 0.01)
        XCTAssertEqual(open.medicineDays ?? 0, 4, accuracy: 0.01)
        XCTAssertEqual(open.medicineRunsOut, now.addingTimeInterval(4 * 86_400))
        XCTAssertEqual(open.stepTitle, "Refill Insulin for Sam")

        // With the lock on, a medication name does not reach the Home Screen.
        let locked = WidgetBridge.snapshot(items: [water], tasks: [], household: h, lockEnabled: true, now: now)
        XCTAssertEqual(locked.stepTitle, "Open Lantern for this week's step")
        XCTAssertEqual(locked.stepSymbol, "lock.fill")

        let none = WidgetBridge.snapshot(items: [], tasks: [], household: nil, lockEnabled: false, now: now)
        XCTAssertFalse(none.hasPeople)
    }
}
