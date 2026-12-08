import XCTest
import SwiftData
@testable import Lantern

@MainActor
final class WeeklyStepTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        container = try AppSchema.container(inMemory: true)
        context = ModelContext(container)
    }

    private func items() -> [SupplyItem] { (try? context.fetch(FetchDescriptor<SupplyItem>())) ?? [] }

    @discardableResult
    private func add(_ name: String, _ category: SupplyCategory, qty: Double, unit: String, caloriesPerUnit: Double? = nil) -> SupplyItem {
        let i = SupplyItem(name: name, category: category, quantity: qty, unit: unit)
        i.caloriesPerUnit = caloriesPerUnit
        context.insert(i)
        return i
    }

    private func household(adults: Int = 2, target: Int = 14) -> Household {
        let h = Household(adults: adults, children: 0, pets: 0, targetDays: target)
        context.insert(h)
        return h
    }

    func testWaterFirstWhenItRunsOutSooner() {
        let h = household()                                           // 2 adults, 4000 kcal and 2 gal a day
        add("Rice", .food, qty: 10, unit: "bag", caloriesPerUnit: 4000)   // 10 days
        add("Water", .water, qty: 8, unit: "gal")                      // 4 days
        let r = ReadinessCalculator.compute(items: items(), tasks: [], household: h)
        let step = WeeklyStep.pick(report: r)
        XCTAssertEqual(step?.id, "water")
        XCTAssertEqual(step?.title, "Add 2 gallons of water")          // one more day for two people
        XCTAssertEqual(step?.shoppingQuantity, 2)
        XCTAssertEqual(step?.shoppingUnit, "gal")
        XCTAssertEqual(step?.detail, "That takes water from 4.0 days to 5.0 days. Your goal is 14.")
        XCTAssertEqual(step?.digestLine, "This week: Add 2 gallons of water.")
    }

    func testFoodStepIsOneMoreDayInCans() {
        let h = household()
        add("Rice", .food, qty: 2, unit: "bag", caloriesPerUnit: 4000)    // 2 days
        add("Water", .water, qty: 20, unit: "gal")                     // 10 days
        let r = ReadinessCalculator.compute(items: items(), tasks: [], household: h)
        let step = WeeklyStep.pick(report: r)
        XCTAssertEqual(step?.id, "food")
        XCTAssertEqual(step?.title, "Add 12 cans of food")             // 4000 / 350, rounded up
        XCTAssertEqual(step?.shoppingName, "Shelf-stable food")
    }

    func testStepNeverAsksForMoreThanTheShortfall() {
        let h = household(adults: 4, target: 3)                        // 4 gal a day, 12 for the goal
        add("Rice", .food, qty: 10, unit: "bag", caloriesPerUnit: 8000)
        add("Water", .water, qty: 11, unit: "gal")                     // 1 gallon short
        let r = ReadinessCalculator.compute(items: items(), tasks: [], household: h)
        XCTAssertEqual(WeeklyStep.pick(report: r)?.title, "Add 1 gallon of water")
    }

    func testCriticalMedicationComesBeforeWater() {
        let h = household(adults: 0, target: 14)
        let p = Person(name: "Sam", age: 40)
        p.household = h
        context.insert(p)
        let m = Medication(name: "Insulin", dosesPerDay: 1, unitsPerDose: 1, unitsOnHand: 4, isCritical: true)
        m.person = p
        context.insert(m)
        let r = ReadinessCalculator.compute(items: items(), tasks: [], household: h)
        let step = WeeklyStep.pick(report: r)
        XCTAssertEqual(step?.title, "Refill Insulin for Sam")
        XCTAssertNil(step?.shoppingName)
        XCTAssertTrue(step?.detail.hasPrefix("4.0 days left.") == true, step?.detail ?? "")
    }

    func testDatesThenChecksOnceFoodAndWaterAreCovered() {
        let h = household(adults: 1, target: 3)
        add("Rice", .food, qty: 10, unit: "bag", caloriesPerUnit: 4000)
        add("Water", .water, qty: 10, unit: "gal")
        add("Bills", .cash, qty: 1, unit: "each")
        add("First aid kit", .medicine, qty: 1, unit: "kit")
        let r = ReadinessCalculator.compute(items: items(), tasks: [], household: h)
        XCTAssertTrue(r.gaps.isEmpty, "\(r.gaps.map(\.id))")
        XCTAssertNil(WeeklyStep.pick(report: r))
        XCTAssertEqual(WeeklyStep.pick(report: r, expiringNames: ["Soup"])?.title, "Use Soup this week")
        XCTAssertEqual(WeeklyStep.pick(report: r, expiringNames: ["Soup", "Tuna", "Milk"])?.title, "Use Soup and 2 more this week")
        XCTAssertEqual(WeeklyStep.pick(report: r, dueTaskTitles: ["Run the generator"])?.title, "Run the generator")
        XCTAssertEqual(WeeklyStep.pick(report: r, expiringNames: ["Soup"], dueTaskTitles: ["Run the generator"])?.id, "use")
    }

    func testCashStepWhenEverythingElseIsCovered() {
        let h = household(adults: 1, target: 3)
        add("Rice", .food, qty: 10, unit: "bag", caloriesPerUnit: 4000)
        add("Water", .water, qty: 10, unit: "gal")
        add("First aid kit", .medicine, qty: 1, unit: "kit")
        let r = ReadinessCalculator.compute(items: items(), tasks: [], household: h)
        XCTAssertEqual(WeeklyStep.pick(report: r)?.id, "cash")
    }

    func testDigestLeadsWithTheStep() {
        XCTAssertEqual(NotificationScheduler.digestBody(itemCount: 2, taskCount: 1, firstItem: "Soup", weeklyStep: "This week: Add 2 gallons of water."),
                       "This week: Add 2 gallons of water. 2 items to use or check. 1 equipment task.")
        XCTAssertEqual(NotificationScheduler.digestBody(itemCount: 0, taskCount: 0, firstItem: nil), "Nothing expiring, nothing due. Enjoy the quiet.")
        XCTAssertEqual(NotificationScheduler.digestBody(itemCount: 1, taskCount: 0, firstItem: "Soup"), "Use Soup soon.")
    }

    func testOlderMedicationsStartCountingDownOnce() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let daily = Medication(name: "Metformin", dosesPerDay: 2, unitsPerDose: 1, unitsOnHand: 60)
        let asNeeded = Medication(name: "Ibuprofen", dosesPerDay: 0, unitsOnHand: 20)
        let empty = Medication(name: "Old script", dosesPerDay: 1, unitsOnHand: 0)
        let dated = Medication(name: "Lisinopril", dosesPerDay: 1, unitsOnHand: 30)
        dated.supplyCountedAt = start.addingTimeInterval(-86_400)
        for m in [daily, asNeeded, empty, dated] { context.insert(m) }

        Medication.startCountdowns(in: context, now: start)
        XCTAssertEqual(daily.supplyCountedAt, start)
        XCTAssertNil(asNeeded.supplyCountedAt)
        XCTAssertNil(empty.supplyCountedAt)
        XCTAssertEqual(dated.supplyCountedAt, start.addingTimeInterval(-86_400))

        // A second run leaves the first date alone.
        Medication.startCountdowns(in: context, now: start.addingTimeInterval(5 * 86_400))
        XCTAssertEqual(daily.supplyCountedAt, start)
        XCTAssertEqual(daily.runsOutOn, start.addingTimeInterval(30 * 86_400))
    }

    func testStepCopyHasNoDashesOrAlarm() {
        let h = household()
        add("Water", .water, qty: 1, unit: "gal")
        let r = ReadinessCalculator.compute(items: items(), tasks: [], household: h)
        let step = WeeklyStep.pick(report: r)
        let copy = (step?.title ?? "") + (step?.detail ?? "")
        XCTAssertFalse(copy.contains("\u{2014}"))
        for word in ["survival", "prepper", "doomsday", "tactical"] { XCTAssertFalse(copy.lowercased().contains(word)) }
    }
}
